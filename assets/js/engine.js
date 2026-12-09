// assets/js/engine.js
window.QishEngine = {
    // Ambil seluruh data dashboard milik user aktif
    async loadDashboardData(userId) {
        const [profileRes, walletsRes, debtsRes, goalsRes, txRes] = await Promise.all([
            window.sb.from('profiles').select('*').eq('id', userId).single(),
            window.sb.from('wallets').select('*').eq('user_id', userId).eq('is_active', true).order('allocation_pct', { ascending: false }),
            window.sb.from('debts').select('*').eq('user_id', userId).eq('status', 'active'),
            window.sb.from('goals').select('*').eq('user_id', userId),
            window.sb.from('transactions').select('*, wallets!transactions_wallet_id_fkey(name, asset_unit)').eq('user_id', userId).order('transaction_date', { ascending: false }).order('created_at', { ascending: false }).limit(8)
        ]);

        return {
            profile: profileRes.data || {},
            wallets: walletsRes.data || [],
            debts: debtsRes.data || [],
            goals: goalsRes.data || [],
            recentTransactions: txRes.data || []
        };
    },

    // Hitung pecahan auto-allocation untuk Confirmation Preview
    calculatePreviewSplits(grossAmount, wallets) {
        const totalAmount = Number(grossAmount) || 0;
        if (totalAmount <= 0 || !wallets.length) return [];

        let allocatedSum = 0;
        const splits = wallets.map((w, idx) => {
            const pct = Number(w.allocation_pct) || 0;
            let share = Math.floor((totalAmount * pct) / 100);
            // Pastikan tidak ada selisih pembulatan Rp1 pada kantong aktif terakhir yang punya rasio > 0
            allocatedSum += share;
            return {
                wallet_id: w.id,
                name: w.name,
                platform_name: w.platform_name,
                category: w.category,
                asset_unit: w.asset_unit,
                allocation_pct: pct,
                amount: share
            };
        });

        // Koreksi sisa pembulatan (jika total persentase = 100%) ke item pertama dengan pct > 0
        const totalPct = wallets.reduce((acc, w) => acc + Number(w.allocation_pct || 0), 0);
        const remainder = totalAmount - allocatedSum;
        if (Math.round(totalPct) === 100 && remainder > 0) {
            const firstActive = splits.find(s => s.allocation_pct > 0);
            if (firstActive) firstActive.amount += remainder;
        }

        return splits;
    },

    // Eksekusi simpan pemasukan via PostgreSQL RPC atomik
    async submitIncomeAllocation(splits, note, date) {
        const payload = splits
            .filter(s => Number(s.amount) > 0)
            .map(s => ({
                wallet_id: s.wallet_id,
                amount: Number(s.amount)
            }));

        if (!payload.length) throw new Error('Minimal satu kantong harus menerima nominal lebih dari 0.');

        const { data, error } = await window.sb.rpc('process_income_allocation', {
            p_allocations: payload,
            p_note: note || 'Pemasukan Auto-Allocation',
            p_date: date
        });

        if (error) throw error;
        return data;
    },

    // Eksekusi pengeluaran normal atau penarikan darurat (emergency_withdrawal)
    async submitExpense(walletId, amount, isEmergency, note, date) {
        const { data, error } = await window.sb.rpc('process_expense_or_emergency', {
            p_wallet_id: walletId,
            p_amount: Number(amount),
            p_is_emergency: Boolean(isEmergency),
            p_note: note || (isEmergency ? 'Penarikan Darurat' : 'Pengeluaran'),
            p_date: date
        });

        if (error) throw error;
        return data;
    }
};