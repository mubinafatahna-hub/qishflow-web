// assets/js/auth.js
window.QishAuth = {
    // Cek sesi login aktif (panggil di halaman dashboard/transactions/settings)
    async requireAuth() {
        const { data: { session } } = await window.sb.auth.getSession();
        if (!session) {
            window.location.href = 'index.html';
            return null;
        }
        return session.user;
    },

    // Redirect otomatis ke dashboard jika sudah login (panggil di index.html)
    async redirectIfLoggedIn() {
        const { data: { session } } = await window.sb.auth.getSession();
        if (session) {
            window.location.href = 'dashboard.html';
        }
    },

    // Registrasi pengguna baru
    async register(fullName, email, password) {
        const { data, error } = await window.sb.auth.signUp({
            email: email,
            password: password,
            options: {
                data: { full_name: fullName }
            }
        });
        if (error) throw error;
        return data;
    },

    // Login pengguna
    async login(email, password) {
        const { data, error } = await window.sb.auth.signInWithPassword({
            email: email,
            password: password
        });
        if (error) throw error;
        return data;
    },

    // Logout
    async logout() {
        await window.sb.auth.signOut();
        window.location.href = 'index.html';
    }
};