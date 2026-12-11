// Where the public pages read their data: the Supabase project URL and its
// anon (publishable) key — never a service-role or secret key.
// tool/build_demo_web.sh overwrites this file in build/web/_worker.js/
// from apps/nysana/config/demo.json; the Pages project's environment
// variables NYSANA_API_URL / NYSANA_ANON_KEY win over it when set.
export default { apiUrl: '', anonKey: '' };
