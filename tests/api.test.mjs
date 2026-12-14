import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../netlify/functions/lib/kw2.mjs';

const SUP = '00000000-0000-4000-8000-000000000001', MOD = '00000000-0000-4000-8000-000000000002', USR = '00000000-0000-4000-8000-000000000003', OTHER = '00000000-0000-4000-8000-000000000009';
const ENV = { SUPABASE_URL: 'https://x.supabase.co', SUPABASE_SERVICE_ROLE_KEY: 'svc' };
const TOK = { tsup: SUP, tmod: MOD, tusr: USR };
const ADMINS = { [SUP]: { user_id: SUP, role: 'super', perms: [], active: true }, [MOD]: { user_id: MOD, role: 'moderateur', perms: ['reports', 'props', 'stats'], active: true } };
function mock(extra = {}) {
  const calls = [];
  const f = async (url, o = {}) => {
    const u = new URL(url); const p = u.pathname + u.search; calls.push({ method: o.method || 'GET', p, body: o.body && JSON.parse(o.body) });
    const R = (b, s = 200, h = {}) => new Response(b == null ? '' : JSON.stringify(b), { status: s, headers: h });
    if (u.pathname === '/auth/v1/user') { const t = (o.headers.authorization || '').slice(7); return TOK[t] ? R({ id: TOK[t] }) : R({}, 401); }
    if (extra.route) { const r = extra.route(u, o); if (r) return r; }
    if (u.pathname === '/rest/v1/kw2_admins') { const id = /user_id=eq\.([^&]+)/.exec(u.search)?.[1]; if (u.search.includes('role=eq.super')) return R(ADMINS[id]?.role === 'super' ? [ADMINS[id]] : []); return R(ADMINS[id] && ADMINS[id].active ? [ADMINS[id]] : []); }
    if (o.method === 'POST') return R([{ id: 'new', ...JSON.parse(o.body) }]);
    if (o.method === 'PATCH') return R([{}]);
    return R([]);
  };
  f.calls = calls; return f;
}
const call = (path, tok, body, f = mock(), env = ENV) => handle(new Request('https://k.app/api/kw2/' + path, { method: 'POST', headers: { authorization: tok ? 'Bearer ' + tok : '', 'content-type': 'application/json' }, body: JSON.stringify(body || {}) }), env, f);
const code = async (r) => (await r.json()).code;

test('sans jeton : 401', async () => { const r = await call('dashboard', null); assert.equal(r.status, 401); });
test('jeton invalide : 401', async () => { assert.equal((await call('dashboard', 'bad')).status, 401); });
test('utilisateur non administrateur : 403', async () => { const r = await call('dashboard', 'tusr'); assert.equal(r.status, 403); });
test('action inconnue : 404 ; méthode GET refusée', async () => { assert.equal((await call('rien', 'tsup')).status, 404); assert.equal((await handle(new Request('https://k.app/api/kw2/me'), ENV, mock())).status, 405); });
test('modérateur ne peut pas s’attribuer des droits (admins.set) : 403 et aucune écriture', async () => {
  const f = mock(); const r = await call('admins.set', 'tmod', { user_id: MOD, role: 'super' }, f); assert.equal(r.status, 403);
  assert.ok(!f.calls.some((c) => c.p.includes('kw2_admins') && c.method !== 'GET'));
});
test('modérateur ne peut pas sanctionner un utilisateur : 403', async () => { assert.equal((await call('users.sanction', 'tmod', { user_id: USR, kind: 'suspension', reason: 'fraude' })).status, 403); });
test('Super Admin : sanction sans motif refusée (REASON_REQUIRED)', async () => { const r = await call('users.sanction', 'tsup', { user_id: USR, kind: 'suspension', reason: 'x' }); assert.equal(r.status, 400); assert.equal(await code(r), 'REASON_REQUIRED'); });
test('Super Admin : ne peut pas se sanctionner ni sanctionner un autre Super Admin', async () => {
  assert.equal(await code(await call('users.sanction', 'tsup', { user_id: SUP, kind: 'suspension', reason: 'test motif' })), 'PROTECTED');
});
test('sanction valide : écrit la sanction, applique le statut et inscrit l’audit', async () => {
  const f = mock(); const r = await call('users.sanction', 'tsup', { user_id: USR, kind: 'suspension', reason: 'fraude confirmée' }, f); assert.equal(r.status, 200);
  assert.ok(f.calls.some((c) => c.method === 'POST' && c.p.includes('kw2_sanctions'))); assert.ok(f.calls.some((c) => c.method === 'PATCH' && c.p.includes('pub_profiles') && c.body.s === 'suspendu'));
  assert.ok(f.calls.some((c) => c.method === 'POST' && c.p.includes('kw2_audit') && c.body.action === 'user.suspension' && c.body.reason === 'fraude confirmée'));
});
test('rejet de signalement : justification obligatoire', async () => { assert.equal(await code(await call('reports.update', 'tmod', { id: '11111111-1111-4111-8111-111111111111', status: 'rejete' })), 'REASON_REQUIRED'); });
test('MFA exigée quand KW2_REQUIRE_AAL2=1 (jeton sans aal2)', async () => { const r = await call('dashboard', 'tsup', {}, mock(), { ...ENV, KW2_REQUIRE_AAL2: '1' }); assert.equal(r.status, 403); assert.equal(await code(r), 'MFA_REQUIRED'); });
test('IA : non configurée → 503 explicite, rien d’inventé', async () => { const r = await call('ai.ask', 'tsup', { prompt: 'comptes suspects ?' }); assert.equal(r.status, 503); assert.equal(await code(r), 'AI_NOT_CONFIGURED'); });
test('IA réservée au Super Admin', async () => { assert.equal((await call('ai.ask', 'tmod', { prompt: 'bonjour' })).status, 403); });
test('IA : propose sans exécuter (aucune sanction écrite avant confirmation)', async () => {
  const gem = { candidates: [{ content: { parts: [{ text: JSON.stringify({ answer: 'Un compte semble suspect.', proposals: [{ type: 'suspend_user', label: 'Suspendre', params: { user_id: USR, reason: 'numéros répétés' } }] }) }] } }], usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 } };
  const f = mock({ route: (u) => (u.hostname.includes('googleapis') ? new Response(JSON.stringify(gem), { status: 200 }) : null) });
  const r = await call('ai.ask', 'tsup', { prompt: 'analyse les signalements' }, f, { ...ENV, GEMINI_API_KEY: 'k', GEMINI_MODEL: 'm' }); const j = await r.json();
  assert.equal(r.status, 200); assert.equal(j.proposals.length, 1);
  assert.ok(!f.calls.some((c) => c.p.includes('kw2_sanctions'))); assert.ok(f.calls.some((c) => c.p.includes('kw2_ai_usage')));
});
test('notification : canal e-mail/SMS non configuré → 501 honnête', async () => { assert.equal(await code(await call('notif.send', 'tsup', { audience: { type: 'all' }, title: 'a', body: 'b', channel: 'sms' })), 'CHANNEL_NOT_CONFIGURED'); });
test('export CSV : protégé par permission', async () => { assert.equal((await call('export.csv', 'tmod', { kind: 'audit' })).status, 403); const r = await call('export.csv', 'tsup', { kind: 'users' }); assert.equal(r.status, 200); assert.match(r.headers.get('content-type'), /csv/); });
test('route publique CMS : ne renvoie que le contenu publié, nettoyé', async () => {
  const f = mock({ route: (u) => (u.pathname === '/rest/v1/kw2_cms_pages' ? new Response(JSON.stringify([{ title: 'FAQ', published: { blocks: [{ type: 'button', label: 'x', href: 'javascript:1' }] } }]), { status: 200 }) : null) });
  const r = await handle(new Request('https://k.app/api/kw2/public/cms/faq'), ENV, f); const j = await r.json(); assert.equal(r.status, 200); assert.equal(j.content.blocks[0].href, '');
  assert.ok(f.calls[0].p.includes('status=eq.publie'));
  assert.equal((await handle(new Request('https://k.app/api/kw2/public/cms/..%2Fx'), ENV, mock())).status, 404);
});
test('config serveur manquante → 503 sans fuite', async () => { const r = await call('me', 'tsup', {}, mock(), {}); assert.equal(r.status, 503); });

test('inventaire KWANGU : lecture réelle réservée au Super Admin', async () => {
  const f = mock({ route: (u) => u.pathname === '/rest/v1/props' ? new Response(JSON.stringify([{ id: 'p1', owner: USR, st: 'publiée', data: { t: 'Maison Golf' } }]), { status: 200 }) : null });
  const denied = await call('inventory.list', 'tmod', { module: 'annonces' }, f);
  assert.equal(denied.status, 403);
  const r = await call('inventory.list', 'tsup', { module: 'annonces', page: 0 }, f);
  const j = await r.json();
  assert.equal(r.status, 200);
  assert.equal(j.rows[0].data.t, 'Maison Golf');
  assert.ok(f.calls.some((x) => x.p.includes('/rest/v1/props?select=id,owner,st,data')));
  assert.ok(f.calls.some((x) => x.p.includes('kw2_audit') && x.body?.action === 'inventory.list'));
});

test('inventaire KWANGU : module inconnu refusé sans requête aux tables métier', async () => {
  const f = mock();
  const r = await call('inventory.list', 'tsup', { module: 'auth_users' }, f);
  assert.equal(r.status, 400);
  assert.ok(!f.calls.some((x) => /\/rest\/v1\/(props|pays|visits)/.test(x.p)));
});
