// Accès à Supabase depuis le serveur uniquement. La clé de service n'existe que dans les variables d'environnement Netlify.
export const env = (n, required = true) => { const v = process.env[n]; if (!v && required) { const e = new Error('ENV_MISSING'); e.code = 'ENV_MISSING:' + n; throw e; } return v || ''; };
export function claims(token) { try { return JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString()); } catch { return null; } }
export async function authUser(token, f = fetch) {
  const r = await f(env('SUPABASE_URL') + '/auth/v1/user', { headers: { authorization: 'Bearer ' + token, apikey: env('SUPABASE_ANON_KEY') } });
  if (!r.ok) return null; return r.json();
}
export function rest(f = fetch) {
  const base = () => env('SUPABASE_URL') + '/rest/v1', key = () => env('SUPABASE_SERVICE_ROLE_KEY');
  const h = (x = {}) => { const k = key(); const o = { apikey: k, 'content-type': 'application/json', ...x }; if (!k.startsWith('sb_')) o.authorization = 'Bearer ' + k; return o; }; // clés "sb_secret_…" : jamais en Bearer
  return {
    async select(table, query = '') { const r = await f(`${base()}/${table}?${query}`, { headers: h() }); if (!r.ok) throw Object.assign(new Error('DB'), { code: 'DB_' + r.status }); return r.json(); },
    async insert(table, row) { const r = await f(`${base()}/${table}`, { method: 'POST', headers: h({ prefer: 'return=minimal' }), body: JSON.stringify(row) }); if (!r.ok) throw Object.assign(new Error('DB'), { code: 'DB_' + r.status }); },
    async upsert(table, row) { const r = await f(`${base()}/${table}`, { method: 'POST', headers: h({ prefer: 'resolution=merge-duplicates,return=minimal' }), body: JSON.stringify(row) }); if (!r.ok) throw Object.assign(new Error('DB'), { code: 'DB_' + r.status }); },
    async rpc(name, args) { const r = await f(`${base()}/rpc/${name}`, { method: 'POST', headers: h(), body: JSON.stringify(args) }); if (!r.ok) throw Object.assign(new Error('DB'), { code: 'DB_' + r.status }); return r.json(); },
  };
}
