-- ============================================================================
-- QISHFLOW DATABASE SCHEMA & ATOMIC RPC FUNCTIONS (SAD v2.1)
-- ============================================================================

-- 1. AKTIFKAN EKSTENSI UUID
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ============================================================================
-- 2. TABEL UTAMA
-- ============================================================================

-- A. Tabel Profiles (Terhubung otomatis ke auth.users)
CREATE TABLE public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name TEXT,
    base_currency VARCHAR(10) DEFAULT 'IDR',
    monthly_fixed_expense NUMERIC(18, 4) DEFAULT 0,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- B. Tabel Wallets (Kantong Multi-Platform & Multi-Aset)
CREATE TABLE public.wallets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    platform_name TEXT DEFAULT 'Tunai',
    category VARCHAR(20) NOT NULL CHECK (category IN ('debt', 'saving', 'invest', 'expense')),
    asset_unit VARCHAR(10) DEFAULT 'IDR' CHECK (asset_unit IN ('IDR', 'GRAM', 'USD')),
    allocation_pct NUMERIC(5, 2) DEFAULT 0 CHECK (allocation_pct >= 0 AND allocation_pct <= 100),
    current_balance NUMERIC(18, 4) DEFAULT 0 CHECK (current_balance >= 0),
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- C. Tabel Transactions (Mutasi Masuk, Pecahan Batch, Pengeluaran, Darurat & Koreksi)
CREATE TABLE public.transactions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    wallet_id UUID NOT NULL REFERENCES public.wallets(id) ON DELETE RESTRICT,
    target_wallet_id UUID REFERENCES public.wallets(id) ON DELETE RESTRICT,
    batch_id UUID DEFAULT uuid_generate_v4(),
    type VARCHAR(30) NOT NULL CHECK (
        type IN ('income', 'expense', 'emergency_withdrawal', 'internal_transfer', 'adjustment')
    ),
    amount NUMERIC(18, 4) NOT NULL CHECK (amount > 0),
    status VARCHAR(15) DEFAULT 'active' CHECK (status IN ('active', 'edited', 'voided')),
    note TEXT,
    transaction_date DATE DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- D. Tabel Debts (Pelacakan Multi-Utang & Urutan Prioritas)
CREATE TABLE public.debts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    wallet_id UUID NOT NULL REFERENCES public.wallets(id) ON DELETE CASCADE,
    creditor_name TEXT NOT NULL,
    total_amount NUMERIC(18, 4) NOT NULL CHECK (total_amount > 0),
    remaining_amount NUMERIC(18, 4) NOT NULL CHECK (remaining_amount >= 0),
    priority_order INT DEFAULT 1,
    due_date DATE,
    status VARCHAR(15) DEFAULT 'active' CHECK (status IN ('active', 'paid')),
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- E. Tabel Goals (Target Tabungan / Investasi)
CREATE TABLE public.goals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    wallet_id UUID NOT NULL REFERENCES public.wallets(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    target_amount NUMERIC(18, 4) NOT NULL CHECK (target_amount > 0),
    current_amount NUMERIC(18, 4) DEFAULT 0 CHECK (current_amount >= 0),
    target_date DATE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- F. Tabel Market Rates (Cache Global Kurs USD & Harga Emas)
CREATE TABLE public.market_rates (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    asset_code VARCHAR(20) UNIQUE NOT NULL,
    price_idr NUMERIC(18, 4) NOT NULL,
    source TEXT DEFAULT 'System Cache',
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Seed Data Awal Market Rates (Akan diperbarui berkala oleh Edge Function)
INSERT INTO public.market_rates (asset_code, price_idr, source) VALUES
('USD_IDR', 15850.0000, 'Initial Seed'),
('GOLD_IDR', 1420000.0000, 'Initial Seed')
ON CONFLICT (asset_code) DO NOTHING;

-- ============================================================================
-- 3. KEAMANAN: ROW LEVEL SECURITY (ISOLASI DATA USER 100%)
-- ============================================================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.debts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.goals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.market_rates ENABLE ROW LEVEL SECURITY;

-- Kebijakan Isolasi Privat (User hanya bisa akses baris miliknya sendiri)
CREATE POLICY "Users manage own profile" ON public.profiles
    FOR ALL USING (auth.uid() = id) WITH CHECK (auth.uid() = id);

CREATE POLICY "Users manage own wallets" ON public.wallets
    FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own transactions" ON public.transactions
    FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own debts" ON public.debts
    FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own goals" ON public.goals
    FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- Market Rates bersifat Read-Only untuk semua user terautentikasi
CREATE POLICY "Authenticated users read market rates" ON public.market_rates
    FOR SELECT TO authenticated USING (true);

-- ============================================================================
-- 4. TRIGGER OTOMATIS SAAT REGISTRASI USER BARU
-- ============================================================================

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    -- 1. Buat Profil User
    INSERT INTO public.profiles (id, full_name)
    VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'full_name', 'Pengguna QishFlow'));

    -- 2. Buat 3 Kantong Default (Total = 100%)
    INSERT INTO public.wallets (user_id, name, platform_name, category, allocation_pct) VALUES
    (NEW.id, 'Pos Pelunasan Utang', 'Rekening Khusus', 'debt', 50.00),
    (NEW.id, 'Tabungan & Target Masa Depan', 'Bibit / RDPU', 'saving', 35.00),
    (NEW.id, 'Kebutuhan Harian & Pribadi', 'E-Wallet / Tunai', 'expense', 15.00);

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ============================================================================
-- 5. FUNGSI TRANSAKSI ATOMIK (POSTGRESQL RPC)
-- ============================================================================

-- A. RPC Auto-Allocation Pemasukan (Menerima array pecahan hasil Confirmation Preview)
CREATE OR REPLACE FUNCTION public.process_income_allocation(
    p_allocations JSONB, -- Format: [{"wallet_id": "uuid", "amount": 50000}, ...]
    p_note TEXT,
    p_date DATE DEFAULT CURRENT_DATE
)
RETURNS UUID AS $$
DECLARE
    v_user_id UUID := auth.uid();
    v_batch_id UUID := uuid_generate_v4();
    v_item JSONB;
    v_wallet_id UUID;
    v_amount NUMERIC(18, 4);
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(p_allocations)
    LOOP
        v_wallet_id := (v_item->>'wallet_id')::UUID;
        v_amount := (v_item->>'amount')::NUMERIC(18, 4);

        IF v_amount > 0 THEN
            -- Catat mutasi masuk
            INSERT INTO public.transactions (user_id, wallet_id, batch_id, type, amount, note, transaction_date)
            VALUES (v_user_id, v_wallet_id, v_batch_id, 'income', v_amount, p_note, p_date);

            -- Tambah saldo wallet
            UPDATE public.wallets
            SET current_balance = current_balance + v_amount
            WHERE id = v_wallet_id AND user_id = v_user_id;

            -- Sinkronisasi otomatis ke Goals jika wallet terhubung ke target
            UPDATE public.goals
            SET current_amount = current_amount + v_amount
            WHERE wallet_id = v_wallet_id AND user_id = v_user_id;
        END IF;
    END LOOP;

    RETURN v_batch_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- B. RPC Pengeluaran & Penarikan Darurat (Sinkron Otomatis ke Goals)
CREATE OR REPLACE FUNCTION public.process_expense_or_emergency(
    p_wallet_id UUID,
    p_amount NUMERIC(18, 4),
    p_is_emergency BOOLEAN,
    p_note TEXT,
    p_date DATE DEFAULT CURRENT_DATE
)
RETURNS UUID AS $$
DECLARE
    v_user_id UUID := auth.uid();
    v_tx_id UUID;
    v_type VARCHAR(30);
    v_current_bal NUMERIC(18, 4);
BEGIN
    SELECT current_balance INTO v_current_bal
    FROM public.wallets WHERE id = p_wallet_id AND user_id = v_user_id;

    IF v_current_bal IS NULL OR v_current_bal < p_amount THEN
        RAISE EXCEPTION 'Saldo kantong tidak mencukupi.';
    END IF;

    v_type := CASE WHEN p_is_emergency THEN 'emergency_withdrawal' ELSE 'expense' END;

    INSERT INTO public.transactions (user_id, wallet_id, type, amount, note, transaction_date)
    VALUES (v_user_id, p_wallet_id, v_type, p_amount, p_note, p_date)
    RETURNING id INTO v_tx_id;

    UPDATE public.wallets
    SET current_balance = current_balance - p_amount
    WHERE id = p_wallet_id AND user_id = v_user_id;

    -- Kurangi progres target jika dana diambil dari kantong tabungan/investasi
    UPDATE public.goals
    SET current_amount = GREATEST(0, current_amount - p_amount)
    WHERE wallet_id = p_wallet_id AND user_id = v_user_id;

    RETURN v_tx_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- C. RPC Pembatalan Transaksi (Void / Undo) Anti-Selisih
CREATE OR REPLACE FUNCTION public.void_transaction(p_tx_id UUID)
RETURNS VOID AS $$
DECLARE
    v_user_id UUID := auth.uid();
    v_tx RECORD;
BEGIN
    SELECT * INTO v_tx FROM public.transactions
    WHERE id = p_tx_id AND user_id = v_user_id AND status = 'active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Transaksi tidak ditemukan atau sudah dibatalkan.';
    END IF;

    -- Kembalikan efek saldo sesuai jenis mutasi
    IF v_tx.type = 'income' THEN
        UPDATE public.wallets SET current_balance = current_balance - v_tx.amount WHERE id = v_tx.wallet_id;
        UPDATE public.goals SET current_amount = GREATEST(0, current_amount - v_tx.amount) WHERE wallet_id = v_tx.wallet_id;
    ELSIF v_tx.type IN ('expense', 'emergency_withdrawal') THEN
        UPDATE public.wallets SET current_balance = current_balance + v_tx.amount WHERE id = v_tx.wallet_id;
        UPDATE public.goals SET current_amount = current_amount + v_tx.amount WHERE wallet_id = v_tx.wallet_id;
    ELSIF v_tx.type = 'internal_transfer' AND v_tx.target_wallet_id IS NOT NULL THEN
        UPDATE public.wallets SET current_balance = current_balance + v_tx.amount WHERE id = v_tx.wallet_id;
        UPDATE public.wallets SET current_balance = current_balance - v_tx.amount WHERE id = v_tx.target_wallet_id;
    END IF;

    UPDATE public.transactions SET status = 'voided' WHERE id = p_tx_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;