// assets/js/debt-sync.js
window.QishDebtSync = {
    // Simpan seluruh perubahan persentase kantong (validasi wajib 100%)
    async saveWalletAllocations(wallets) {
        const total = wallets.reduce((sum, w) => sum + Number(w.allocation_pct || 0), 0);
        if (Math.round(total * 100) / 100 !== 100) {
            throw new Error(`Total persentase wajib 100% (saat ini: ${total}%).`);
        }

        const updates = wallets.map(w =>
            window.sb.from('wallets')
                .update({
                    name: w.name,
                    platform_name: w.platform_name,
                    allocation_pct: Number(w.allocation_pct)
                })
                .eq('id', w.id)
        );

        const results = await Promise.all(updates);
        const errRes = results.find(r => r.error);
        if (errRes) throw errRes.error;
    },

    // Tambah kantong baru
    async createWallet(userId, payload) {
        const { error } = await window.sb.from('wallets').insert({
            user_id: userId,
            name: payload.name,
            platform_name: payload.platform_name || 'Tunai',
            category: payload.category,
            asset_unit: payload.asset_unit || 'IDR',
            allocation_pct: Number(payload.allocation_pct || 0),
            current_balance: Number(payload.current_balance || 0)
        });
        if (error) throw error;
    },

    // Tambah utang baru
    async addDebt(userId, payload) {
        const { error } = await window.sb.from('debts').insert({
            user_id: userId,
            wallet_id: payload.wallet_id,
            creditor_name: payload.creditor_name,
            total_amount: Number(payload.total_amount),
            remaining_amount: Number(payload.total_amount),
            priority_order: Number(payload.priority_order || 1),
            due_date: payload.due_date || null,
            status: 'active'
        });
        if (error) throw error;
    },

    // Bayar cicilan utang via RPC atomik (mengembalikan true jika semua utang di wallet lunas)
    async payInstallment(debtId, amount, note, date) {
        const { data, error } = await window.sb.rpc('pay_debt_installment', {
            p_debt_id: debtId,
            p_amount: Number(amount),
            p_note: note || 'Cicilan Utang',
            p_date: date
        });
        if (error) throw error;
        return Boolean(data);
    },

    // Transfer saldo antar-kantong
    async transferBetweenWallets(fromId, toId, amount, note, date) {
        const { data, error } = await window.sb.rpc('process_internal_transfer', {
            p_from_wallet_id: fromId,
            p_to_wallet_id: toId,
            p_amount: Number(amount),
            p_note: note || 'Transfer Antar-Kantong',
            p_date: date
        });
        if (error) throw error;
        return data;
    },

    // Buat target tabungan baru (Goals)
    async createGoal(userId, payload) {
        // Ambil saldo wallet saat ini sebagai progres awal
        const { data: wallet } = await window.sb.from('wallets').select('current_balance').eq('id', payload.wallet_id).single();
        const { error } = await window.sb.from('goals').insert({
            user_id: userId,
            wallet_id: payload.wallet_id,
            title: payload.title,
            target_amount: Number(payload.target_amount),
            current_amount: Number(wallet?.current_balance || 0),
            target_date: payload.target_date || null
        });
        if (error) throw error;
    }
};