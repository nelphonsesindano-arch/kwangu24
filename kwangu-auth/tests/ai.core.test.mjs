// Tests de KWANGU AI CORE. Les « faux » fournisseurs ci-dessous sont des doublures de test : aucune IA réelle n'est appelée.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { runAi, isZeroCost, allowedProviders } from '../netlify/functions/_lib/ai/core.mjs';
import { adminAction } from '../netlify/functions/ai-admin.mjs';
import { checkImageUrls } from '../netlify/functions/ai-run.mjs';
import { requirePerm } from '../netlify/functions/_lib/auth.mjs';
const mkDb = (settings = {}, calls = []) => ({ calls, getSettings: async () => settings, setSetting: async (k, v) => { settings[k] = v; }, log: async (r) => { calls.push({ ...r, created_at: new Date().toISOString() }); }, count: async ({ user_id, provider, since }) => calls.filter((c) => (!user_id || c.user_id === user_id) && (!provider || c.provider === provider) && c.created_at >= since).length, recent: async () => calls.slice().reverse() });
const gem = (obj, status = 200) => { const f = async (url, init) => { f.calls.push({ url: String(url), init }); return status === 200 ? new Response(JSON.stringify({ candidates: [{ content: { parts: [{ text: typeof obj === 'string' ? obj : JSON.stringify(obj) }] } }], usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 } }), { status: 200 }) : new Response('{}', { status }); }; f.calls = []; return f; };
const ENV = { GEMINI_API_KEY: 'test-key-123', GEMINI_MODEL: 'modele-test' };
const U = { id: 'u1', role: 'locataire' };
const parseOut = { sector: 'immobilier', intent: 'louer', transaction: 'location', type: 'Maison', communes: ['Golf'], quartiers: [], budget_max: 250, currency: 'USD', bedrooms_min: 3, features: [], missing: [], confidence: 0.9, extra: 'x' };
const run = (over = {}, o = {}) => runAi({ task: 'search_parse', input: { text: 'maison 3 chambres Golf 250 dollars' }, user: U, ...o }, { db: o.db || mkDb(), env: ENV, fetch: gem(parseOut), ...over });
test('succès : sortie validée, champs inconnus retirés, appel journalisé sans le contenu de la demande', async () => {
  const db = mkDb(); const f = gem(parseOut); const r = await run({ fetch: f, db });
  assert.ok(r.ok); assert.equal(r.provider, 'gemini'); assert.equal(r.data.budget_max, 250); assert.ok(!('extra' in r.data));
  assert.equal(db.calls.length, 1); assert.equal(db.calls[0].status, 'OK'); assert.ok(!JSON.stringify(db.calls).includes('maison 3 chambres'));
  assert.equal(f.calls[0].init.headers['x-goog-api-key'], 'test-key-123'); assert.ok(!f.calls[0].url.includes('test-key-123'), 'la clé ne doit pas être dans l’adresse');
});
test('ZERO_COST : OpenAI et Anthropic ne sont jamais appelés, même avec des clés', async () => {
  const f = gem(parseOut); const env = { ...ENV, OPENAI_API_KEY: 'k', ANTHROPIC_API_KEY: 'k', OPENAI_MODEL: 'm', ANTHROPIC_MODEL: 'm' };
  assert.deepEqual(allowedProviders(env, { providers: { openai: true, anthropic: true } }), ['gemini']);
  await run({ fetch: f, env }); assert.ok(f.calls.every((c) => c.url.includes('generativelanguage.googleapis.com')));
});
test('verrou triple : le payant exige l’environnement, la base ET ALLOW_PAID_AI', () => {
  assert.ok(isZeroCost({}, {})); assert.ok(isZeroCost({ ZERO_COST_MODE: 'false' }, {})); assert.ok(isZeroCost({ ZERO_COST_MODE: 'false' }, { zero_cost: false }));
  assert.ok(!isZeroCost({ ZERO_COST_MODE: 'false', ALLOW_PAID_AI: 'true' }, { zero_cost: false }));
});
test('sans clé Gemini : NOT_CONFIGURED, aucun appel réseau, alternative sans IA', async () => {
  const f = gem(parseOut); const r = await run({ fetch: f, env: {} }); assert.equal(r.ok, false); assert.equal(r.code, 'NOT_CONFIGURED'); assert.equal(r.fallback, true); assert.equal(f.calls.length, 0);
});
test('modèle non renseigné ou non autorisé : refusé', async () => {
  assert.equal((await run({ env: { GEMINI_API_KEY: 'k' } })).code, 'MODEL_NOT_SET');
  assert.equal((await run({ db: mkDb({ gemini_models: ['autre'] }) })).code, 'MODEL_NOT_ALLOWED');
});
test('quotas : utilisateur par jour, global par minute et par jour', async () => {
  const old = () => new Date().toISOString();
  const mk = (n, over) => mkDb({}, Array.from({ length: n }, () => ({ user_id: 'u1', provider: 'gemini', created_at: old(), ...over })));
  assert.equal((await run({ db: mk(20) })).code, 'QUOTA_USER');
  assert.equal((await run({ db: mkDb({}, Array.from({ length: 5 }, (_, i) => ({ user_id: 'x' + i, provider: 'gemini', created_at: old() }))) })).code, 'QUOTA_GLOBAL_MINUTE');
  assert.equal((await run({ db: mkDb({ global_rpm: 999, global_rpd: 3 }, Array.from({ length: 3 }, (_, i) => ({ user_id: 'y' + i, provider: 'gemini', created_at: old() }))) })).code, 'QUOTA_GLOBAL_DAY');
});
test('quota Google (429) : échec journalisé, pas de bascule vers un fournisseur payant', async () => {
  const f = gem({}, 429); const db = mkDb(); const r = await run({ fetch: f, db, env: { ...ENV, OPENAI_API_KEY: 'k', OPENAI_MODEL: 'm' } });
  assert.equal(r.code, 'PROVIDER_QUOTA'); assert.equal(r.fallback, true); assert.equal(f.calls.length, 1); assert.equal(db.calls[0].status, 'ERROR');
});
test('réponse invalide du modèle : refusée', async () => { assert.equal((await run({ fetch: gem('pas du json') })).code, 'INVALID_OUTPUT'); assert.equal((await run({ fetch: gem('[1,2]') })).code, 'INVALID_OUTPUT'); });
test('valeurs hors liste ramenées à des valeurs sûres', async () => { const r = await run({ fetch: gem({ ...parseOut, sector: 'piratage', currency: 'EUR', transaction: 'x' }) }); assert.equal(r.data.sector, 'inconnu'); assert.equal(r.data.currency, null); assert.equal(r.data.transaction, null); });
test('IA désactivée ou module coupé par le Super Admin', async () => {
  assert.equal((await run({ db: mkDb({ ai_enabled: false }) })).code, 'AI_DISABLED'); assert.equal((await run({ db: mkDb({ modules: { search_parse: false } }) })).code, 'MODULE_DISABLED');
});
test('tâche réservée au personnel : refusée aux autres', async () => {
  const r = await runAi({ task: 'fraud_assist', input: {}, user: U }, { db: mkDb(), env: ENV, fetch: gem({}) }); assert.equal(r.code, 'FORBIDDEN');
  const ok = await runAi({ task: 'fraud_assist', input: { listing: { t: 'x' } }, user: { id: 'm', role: 'moderateur' } }, { db: mkDb(), env: ENV, fetch: gem({ concerns: ['a'], questions_to_ask: [] }) }); assert.ok(ok.ok); assert.match(ok.data.disclaimer, /modérateur/);
});
test('analyse de photos : images obligatoires ; seules les photos de l’utilisateur sont acceptées', async () => {
  assert.equal((await runAi({ task: 'photo_scan', input: {}, user: U }, { db: mkDb(), env: ENV, fetch: gem({}) })).code, 'IMAGES_REQUIRED');
  const base = 'https://p.supabase.co'; const mine = `${base}/storage/v1/object/public/media/u1/a.jpg`;
  assert.deepEqual(checkImageUrls([mine], 'u1', base), [mine]);
  for (const bad of ['https://evil.com/a.jpg', `${base}/storage/v1/object/public/media/u2/a.jpg`, `${base}/storage/v1/object/public/media/u1/../u2/a.jpg`, 'http://169.254.169.254/x']) assert.throws(() => checkImageUrls([bad], 'u1', base), (e) => e.code === 'BAD_IMAGE');
});
test('Control Center : état sans exposer de clé, réservé au Super Admin avec 2FA', async () => {
  const st = await adminAction({ action: 'status' }, { id: 's' }, { db: mkDb(), env: { ...ENV, OPENAI_API_KEY: 'secret-openai' } });
  assert.equal(st.zero_cost_mode, true); assert.equal(st.providers.gemini.key_configured, true); assert.equal(st.providers.openai.allowed, false); assert.ok(!JSON.stringify(st).includes('test-key-123') && !JSON.stringify(st).includes('secret-openai'));
  assert.throws(() => requirePerm({ role: 'admin', aal: 'aal2' }, 'ai'), (e) => e.status === 403);
  assert.throws(() => requirePerm({ role: 'super', aal: 'aal1' }, 'ai'), (e) => e.code === 'MFA_REQUIRED');
  requirePerm({ role: 'super', aal: 'aal2' }, 'ai');
});
test('Control Center : limites bornées, modules, test de connexion réel journalisé', async () => {
  const db = mkDb(); await adminAction({ action: 'set', user_rpd: 5, module: { task: 'translate', enabled: false } }, { id: 's' }, { db, env: ENV });
  assert.equal((await db.getSettings()).user_rpd, 5); await assert.rejects(() => adminAction({ action: 'set', global_rpm: -3 }, { id: 's' }, { db, env: ENV }));
  const t = await adminAction({ action: 'test' }, { id: 's', role: 'super' }, { db: mkDb(), env: ENV, fetch: gem({ translation: 'Hello' }) });
  assert.equal(t.ok, true);
});
