import { TASKS } from './tasks.mjs';
import { PROVIDERS, CALLERS, AiError } from './providers.mjs';
export const DEFAULTS = { ai_enabled: true, user_rpd: 20, global_rpm: 5, global_rpd: 200, modules: {}, gemini_models: [] };
/** Verrou triple : l'IA payante n'est possible que si l'environnement ET la base disent « pas de mode gratuit » ET ALLOW_PAID_AI=true. */
export const isZeroCost = (env, settings) => !(env.ZERO_COST_MODE === 'false' && settings.zero_cost === false && env.ALLOW_PAID_AI === 'true');
export function allowedProviders(env, settings) { return Object.entries(PROVIDERS).filter(([n, p]) => (p.free || (p.freeEnv && env[p.freeEnv] === 'true') || !isZeroCost(env, settings)) && (settings.providers?.[n] ?? (n === 'gemini'))).map(([n]) => n); }
const MIN = 60e3, DAY = 864e5;
/**
 * Exécute une tâche IA. Ne bascule JAMAIS vers un fournisseur payant. En cas d'indisponibilité, renvoie {ok:false, fallback:true} :
 * le site utilise alors une alternative sans IA.
 */
export async function runAi({ task, input, user, images = [] }, deps) {
  const { db, env, fetch: f = fetch, now = Date.now } = deps; const t = TASKS[task];
  const fail = async (code, extra = {}) => { await db.log({ user_id: user.id, task, provider: extra.provider || null, model: extra.model || null, status: 'ERROR', error_code: code, latency_ms: extra.ms || 0, input_tokens: 0, output_tokens: 0 }).catch(() => {}); return { ok: false, code, fallback: true }; };
  if (!t) return { ok: false, code: 'UNKNOWN_TASK', fallback: true };
  if (t.staffOnly && !['super', 'admin', 'moderateur', 'verificateur', 'support'].includes(user.role)) return { ok: false, code: 'FORBIDDEN', fallback: false };
  const s = { ...DEFAULTS, ...(await db.getSettings()) };
  if (!s.ai_enabled) return fail('AI_DISABLED');
  if (s.modules[task] === false) return fail('MODULE_DISABLED');
  const prov = allowedProviders(env, s)[0];
  if (!prov) return fail('NO_PROVIDER');
  const key = env[PROVIDERS[prov].envKey]; if (!key) return fail('NOT_CONFIGURED', { provider: prov });
  const model = prov === 'gemini' ? env.GEMINI_MODEL : env[prov.toUpperCase() + '_MODEL'];
  if (!model) return fail('MODEL_NOT_SET', { provider: prov });
  if (prov === 'gemini' && s.gemini_models.length && !s.gemini_models.includes(model)) return fail('MODEL_NOT_ALLOWED', { provider: prov, model });
  if (t.needsImages && !images.length) return fail('IMAGES_REQUIRED');
  if (t.needsImages && !PROVIDERS[prov].images) return fail('IMAGES_UNSUPPORTED', { provider: prov, model });
  const t0 = now();
  if ((await db.count({ user_id: user.id, since: new Date(t0 - DAY).toISOString() })) >= s.user_rpd) return fail('QUOTA_USER', { provider: prov, model });
  if ((await db.count({ provider: prov, since: new Date(t0 - MIN).toISOString() })) >= s.global_rpm) return fail('QUOTA_GLOBAL_MINUTE', { provider: prov, model });
  if ((await db.count({ provider: prov, since: new Date(t0 - DAY).toISOString() })) >= s.global_rpd) return fail('QUOTA_GLOBAL_DAY', { provider: prov, model });
  try {
    const r = await CALLERS[prov]({ key, model, system: t.system, user: t.user(input || {}), images, maxOutputTokens: t.maxOutputTokens, url: PROVIDERS[prov].urlEnv ? env[PROVIDERS[prov].urlEnv] : undefined }, f);
    let obj; try { obj = JSON.parse(r.text.replace(/^```(?:json)?|```$/g, '').trim()); } catch { throw new AiError('INVALID_OUTPUT'); }
    if (!obj || typeof obj !== 'object' || Array.isArray(obj)) throw new AiError('INVALID_OUTPUT');
    const data = t.validate(obj);
    await db.log({ user_id: user.id, task, provider: prov, model, status: 'OK', error_code: null, latency_ms: now() - t0, input_tokens: r.usage.input, output_tokens: r.usage.output });
    return { ok: true, data, provider: prov, model };
  } catch (e) { return fail(e instanceof AiError ? e.code : 'PROVIDER_ERROR', { provider: prov, model, ms: now() - t0 }); }
}
