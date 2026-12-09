// assets/js/config.js
const SUPABASE_URL = 'https://ixyfzkgpxyeimmpmqsbm.supabase.co';
const SUPABASE_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Iml4eWZ6a2dweHllaW1tcG1xc2JtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY3ODQzMzEsImV4cCI6MjExMjM2MDMzMX0.4XswYhgKHDQpkygD0U9z_XDFRfIGf2eGvh-R_NBn59U';

if (window.supabase) {
    window.sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY);
} else {
    console.error('Library Supabase CDN gagal dimuat. Periksa koneksi internet.');
}

window.formatAsset = function(amount, unit = 'IDR') {
    const num = Number(amount) || 0;
    if (unit === 'GRAM') return `${num.toFixed(4)} gr`;
    if (unit === 'USD') return `$${num.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
    return `Rp${Math.round(num).toLocaleString('id-ID')}`;
};