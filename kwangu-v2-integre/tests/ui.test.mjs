import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { JSDOM } from 'jsdom';

const read = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const ACTIONS = ['dashboard', 'users.list', 'users.get', 'users.sanction', 'reports.list', 'cms.list', 'notif.list', 'trash.list', 'audit.list', 'export.csv'];
function boot(apiImpl) {
  const dom = new JSDOM(`<body><div id="app"></div></body>`, { runScripts: 'outside-only', url: 'https://k.app/control-center' });
  const w = dom.window; w.confirm = () => true;
  w.KWANGU_CONFIG = { url: 'https://x.supabase.co', key: 'k' };
  w.supabase = { createClient: () => ({ auth: { getSession: async () => ({ data: { session: { access_token: 't' } } }), signOut: async () => {} } }) };
  w.fetch = async (url, o) => { const a = url.replace('/api/kw2/', ''); const j = apiImpl(a, o && JSON.parse(o.body || '{}')); return { ok: j.ok !== false, status: 200, headers: { get: () => '' }, json: async () => j }; };
  w.eval(read('cms-render.js')); w.eval(read('cc.js')); return w;
}
const tick = () => new Promise((r) => setTimeout(r, 30));

test('UI : le tableau de bord s’affiche et les noms malveillants restent du texte (pas de HTML injecté)', async () => {
  const evil = '<img src=x onerror="window.__pwn=1">Eve';
  const w = boot((a) => ({ me: { ok: true, role: 'super', actions: ACTIONS }, dashboard: { ok: true, source: 'S', collecte: new Date().toISOString(), utilisateurs: { total: 5, non_actifs: 1, par_role: { [evil]: 5 } }, signalements: { ouverts: 2, nouveaux: 1, par_categorie: {} }, sanctions_7j: 0, pages_publiees: 1, notifications_envoyees: 0, non_disponible: ['x'] },
    'users.list': { ok: true, users: [{ id: 'u1', name: evil, role: 'locataire', s: 'actif', vf: false, signalements: 0, created_at: new Date().toISOString() }] } }[a] || { ok: true }));
  await tick(); assert.match(w.document.body.textContent, /Tableau de bord/); assert.match(w.document.body.textContent, /Utilisateurs/);
  [...w.document.querySelectorAll('nav button')].find((b) => b.textContent === 'Utilisateurs').click(); await tick();
  assert.ok(w.document.body.textContent.includes('<img src=x')); assert.equal(w.document.querySelectorAll('img').length, 0); assert.equal(w.__pwn, undefined);
});
test('UI : un modérateur ne voit que les modules autorisés', async () => {
  const w = boot((a) => ({ me: { ok: true, role: 'moderateur', actions: ['me', 'dashboard', 'reports.list', 'reports.get', 'reports.update'] }, dashboard: { ok: true, source: '', collecte: null, utilisateurs: { total: 0, non_actifs: 0, par_role: {} }, signalements: { ouverts: 0, nouveaux: 0 }, non_disponible: [] } }[a] || { ok: true, reports: [] }));
  await tick(); const labels = [...w.document.querySelectorAll('nav button')].map((b) => b.textContent); assert.ok(labels.includes('Signalements')); for (const x of ['Administrateurs', 'Copilote IA', 'Journal', 'Technique']) assert.ok(!labels.includes(x), x);
});
test('UI : accès refusé pour un non-administrateur', async () => {
  const w = boot(() => ({ ok: false, code: 'FORBIDDEN', error: 'Accès réservé' })); await tick(); assert.match(w.document.body.textContent, /Accès refusé/);
});
test('CMS rendu : aucun script/HTML exécuté, liens javascript: ignorés', () => {
  const dom = new JSDOM('<div id=r></div>', { runScripts: 'outside-only' }); dom.window.eval(read('cms-render.js')); const r = dom.window.document.getElementById('r');
  dom.window.KWCMS.render({ blocks: [{ type: 'text', text: '<script>window.x=1</script>' }, { type: 'button', label: 'a', href: 'javascript:window.x=2' }, { type: 'text', text: 'caché', hidden: true }, { type: 'image', src: 'https://evil.com/a.png', alt: '' }] }, r);
  assert.equal(r.querySelectorAll('script,a,img').length, 0); assert.ok(r.textContent.includes('<script>')); assert.ok(!r.textContent.includes('caché')); assert.equal(dom.window.x, undefined);
});
