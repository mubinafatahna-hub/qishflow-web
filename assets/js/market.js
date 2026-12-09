// assets/js/market.js
window.QishMarket = {
    async fetchRates() {
        const { data, error } = await window.sb
            .from('market_rates')
            .select('*');
        if (error) {
            console.error('Gagal mengambil market rates:', error);
            return {};
        }
        const ratesMap = {};
        (data || []).forEach(item => {
            ratesMap[item.asset_code] = Number(item.price_idr);
        });
        return ratesMap;
    }
};