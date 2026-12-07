import { json, handle } from './_lib/http.mjs';
import { env, rest } from './_lib/supa.mjs';
import { requireUser } from './_lib/auth.mjs';
export const config = { path: '/api/health' };
// Public : indique seulement si les variables nécessaires existent (jamais leur valeur). Super Admin avec 2FA : détail des protections de la base.
export default handle(async (req) => {
  const need = ['SUPABASE_URL', 'SUPABASE_ANON_KEY', 'SUPABASE_SERVICE_ROLE_KEY'];
  const missing = need.filter((n) => !env(n, false));
  let db = null;
  if (!missing.length && (req.headers.get('authorization') || '')) {
    try { const u = await requireUser(req); if (u.role === 'super' && u.aal === 'aal2') db = await rest().rpc('kw_health', {}); } catch { /* détail réservé au Super Admin */ }
  }
  const ok = !missing.length && (!db || Object.values(db).every(Boolean));
  return json(ok ? 200 : 503, { ok, missing, db });
});
