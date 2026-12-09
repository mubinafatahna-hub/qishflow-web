// assets/js/correction.js
window.QishCorrection = {
    async fetchAllTransactions(userId, filterType = 'all', filterWalletId = 'all') {
        let query = window.sb
            .from('transactions')
            .select('*, wallets!transactions_wallet_id_fkey(name, asset_unit), target_wallet:wallets!transactions_target_wallet_id_fkey(name)')
            .eq('user_id', userId)
            .order('transaction_date', { ascending: false })
            .order('created_at', { ascending: false });

        if (filterType !== 'all') {
            query = query.eq('type', filterType);
        }
        if (filterWalletId !== 'all') {
            query = query.eq('wallet_id', filterWalletId);
        }

        const { data, error } = await query;
        if (error) throw error;
        return data || [];
    },

    async editTransaction(txId, newAmount, newNote, newDate) {
        const { error } = await window.sb.rpc('edit_single_transaction', {
            p_tx_id: txId,
            p_new_amount: Number(newAmount),
            p_new_note: newNote,
            p_new_date: newDate
        });
        if (error) throw error;
    },

    async voidSingle(txId) {
        const { error } = await window.sb.rpc('void_transaction', {
            p_tx_id: txId
        });
        if (error) throw error;
    },

    async voidBatch(batchId) {
        const { error } = await window.sb.rpc('void_income_batch', {
            p_batch_id: batchId
        });
        if (error) throw error;
    }
};