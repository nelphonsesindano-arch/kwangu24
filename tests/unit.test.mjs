import test from 'node:test';
import assert from 'node:assert/strict';
import { sanitizeBlocks, toCsv, buildAudience, validateProposals, canDo, ROLE_DEFAULTS, ALL_PERMS, ACTION_PERM, safeHref, safeMedia } from '../netlify/functions/lib/kw2.mjs';

const ID = '11111111-1111-4111-8111-111111111111';
test('CMS : liens dangereux supprimés', () => { for (const h of ['javascript:alert(1)', 'data:text/html,x', '//evil.com', ' JaVaScRiPt:x', 'http://x.com']) assert.equal(safeHref(h), ''); for (const h of ['/annonces', 'https://kwangu.app/x', '#faq', 'tel:+243857498938']) assert.equal(safeHref(h), h); });
test('CMS : médias limités au site et à Supabase', () => { assert.equal(safeMedia('https://evil.com/a.png'), ''); assert.equal(safeMedia('https://zsaqqlnjawalmsdrdzkc.supabase.co/storage/v1/x.png'), 'https://zsaqqlnjawalmsdrdzkc.supabase.co/storage/v1/x.png'); assert.equal(safeMedia('/hero.webp'), '/hero.webp'); });
test('CMS : le HTML n’est jamais interprété (texte brut) et les types inconnus sont refusés', () => {
  const r = sanitizeBlocks({ blocks: [{ type: 'text', text: '<script>alert(1)</script>Bonjour' }, { type: 'button', label: 'Go', href: 'javascript:x' }] });
  assert.equal(r.blocks[0].text, '<script>alert(1)</script>Bonjour'); assert.equal(r.blocks[1].href, '');
  assert.throws(() => sanitizeBlocks({ blocks: [{ type: 'html', html: '<b>' }] })); assert.throws(() => sanitizeBlocks({ blocks: Array(61).fill({ type: 'text', text: 'x' }) }));
});
test('CSV : neutralise l’injection de formules et échappe correctement', () => {
  const c = toCsv([{ a: '=HYPERLINK("x")', b: 'a,b', c: 'ok' }], ['a', 'b', 'c']); assert.match(c, /'=HYPERLINK/); assert.match(c, /"a,b"/);
});
test('audiences : seules all/role/user, valeurs validées', () => { assert.deepEqual(buildAudience({ type: 'all' }), { type: 'all' }); assert.throws(() => buildAudience({ type: 'user', id: 'x' })); assert.throws(() => buildAudience({ type: 'secteur', id: 'auto' })); assert.throws(() => buildAudience({ type: 'role', role: 'a;drop' })); });
test('IA : seules les propositions valides et whitelistées sont conservées, jamais exécutées', () => {
  const p = validateProposals([{ type: 'suspend_user', label: 'x', params: { user_id: ID, reason: 'fraude répétée' } }, { type: 'delete_all', params: {} }, { type: 'suspend_user', params: { user_id: 'bad', reason: 'xxxxx' } }, { type: 'suspend_user', params: { user_id: ID, reason: 'a' } }]);
  assert.equal(p.length, 1); assert.equal(p[0].done, false);
});
test('permissions : rôles par défaut cohérents, super seul pour admins/IA', () => {
  for (const [r, ps] of Object.entries(ROLE_DEFAULTS)) for (const p of ps) assert.ok(ALL_PERMS.includes(p), r + ':' + p);
  const mod = { role: 'moderateur', perms: ROLE_DEFAULTS.moderateur }, adm = { role: 'admin', perms: ROLE_DEFAULTS.admin }, sup = { role: 'super', perms: [] };
  for (const a of ['admins.set', 'admins.remove', 'ai.ask', 'ai.confirm', 'trash.purge']) { assert.equal(canDo(mod, a), false, a); assert.equal(canDo(adm, a), false, a); assert.equal(canDo(sup, a), true, a); }
  assert.equal(canDo(mod, 'reports.update'), true); assert.equal(canDo(mod, 'users.sanction'), false); assert.equal(canDo(mod, 'inconnue'), false);
  assert.ok(Object.keys(ACTION_PERM).length > 30);
});
