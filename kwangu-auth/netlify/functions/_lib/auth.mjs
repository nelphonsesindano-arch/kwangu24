import { HttpError } from './http.mjs';
import { authUser, claims, rest } from './supa.mjs';
// Permissions : identiques à la fonction SQL kw_can(). Le Super Admin exige en plus la double authentification (aal2).
export const PERMS = { super: '*', admin: ['stats', 'users', 'props', 'reqs', 'reports', 'content', 'pay', 'log'], moderateur: ['stats', 'props', 'reqs', 'reports'], verificateur: ['props'], support: ['users', 'reports'], finance: ['stats', 'pay'], marketing: ['content'] };
export const can = (role, perm) => { const p = PERMS[role]; return p === '*' || (Array.isArray(p) && p.includes(perm)); };
export async function requireUser(req, deps = {}) {
  const h = req.headers.get('authorization') || ''; const token = h.startsWith('Bearer ') ? h.slice(7) : '';
  if (!token) throw new HttpError(401, 'UNAUTHENTICATED');
  const u = await (deps.authUser || authUser)(token); if (!u || !u.id) throw new HttpError(401, 'UNAUTHENTICATED');
  const rows = await (deps.db || rest()).select('profiles', `id=eq.${u.id}&select=id,role,s`);
  const p = rows[0]; if (!p || p.s !== 'actif') throw new HttpError(403, 'ACCOUNT_INACTIVE');
  const aal = (claims(token) || {}).aal || 'aal1';
  return { id: u.id, role: p.role, aal };
}
export function requirePerm(user, perm) {
  if (!can(user.role, perm)) throw new HttpError(403, 'FORBIDDEN');
  if (user.role === 'super' && user.aal !== 'aal2') throw new HttpError(403, 'MFA_REQUIRED');
}
