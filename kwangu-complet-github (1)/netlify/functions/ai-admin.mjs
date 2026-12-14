import { json, handle, readJson, HttpError } from './_lib/http.mjs';
import { requireUser, requirePerm } from './_lib/auth.mjs';
import { rest } from './_lib/supa.mjs';
import { aiStore } from './_lib/ai/store.mjs';
import { runAi, DEFAULTS, isZeroCost, allowedProviders } from './_lib/ai/core.mjs';
import { TASK_IDS } from './_lib/ai/tasks.mjs';
import { PROVIDERS } from './_lib/ai/providers.mjs';
export const config = { path: '/api/ai-admin' };
const num = (v, min, max) => { const n = Math.floor(+v); if (!(n >= min && n <= max)) throw new HttpError(400, 'BAD_VALUE'); return n; };
export async function adminAction(body, user, deps) {
  const { db, env } = deps; const s = { ...DEFAULTS, ...(await db.getSettings()) };
  switch (body.action) {
    case 'status': {
      const day = new Date(Date.now() - 864e5).toISOString(), recent = await db.recent(200);
      return { zero_cost_mode: isZeroCost(env, s), ai_enabled: s.ai_enabled, providers: Object.fromEntries(Object.entries(PROVIDERS).map(([n, p]) => [n, { free: p.free, key_configured: !!env[p.envKey] && (!p.urlEnv || !!env[p.urlEnv]), allowed: allowedProviders(env, s).includes(n) }])), gemini_model: env.GEMINI_MODEL || null, limits: { user_rpd: s.user_rpd, global_rpm: s.global_rpm, global_rpd: s.global_rpd }, modules: Object.fromEntries(TASK_IDS.map((t) => [t, s.modules[t] !== false])), calls_24h: recent.filter((r) => r.created_at >= day).length, errors_24h: recent.filter((r) => r.created_at >= day && r.status !== 'OK').length };
    }
    case 'set': {
      if (body.ai_enabled !== undefined) await db.setSetting('ai_enabled', !!body.ai_enabled, user.id);
      for (const k of ['user_rpd', 'global_rpm', 'global_rpd']) if (body[k] !== undefined) await db.setSetting(k, num(body[k], 1, 100000), user.id);
      if (body.provider && PROVIDERS[body.provider.name]) await db.setSetting('providers', { ...(s.providers || {}), [body.provider.name]: !!body.provider.enabled }, user.id);
      if (body.module && TASK_IDS.includes(body.module.task)) await db.setSetting('modules', { ...s.modules, [body.module.task]: !!body.module.enabled }, user.id);
      return { ok: true };
    }
    case 'test': {
      const r = await runAi({ task: 'translate', input: { text: 'Bonjour', target: 'en' }, user }, deps);
      return { ok: r.ok, code: r.code || null, provider: r.provider || null, model: r.model || null };
    }
    case 'logs': return { rows: await db.recent(50) };
    default: throw new HttpError(400, 'UNKNOWN_ACTION');
  }
}
export default handle(async (req) => {
  if (req.method !== 'POST') throw new HttpError(405, 'METHOD');
  const user = await requireUser(req); requirePerm(user, 'ai');
  return json(200, await adminAction(await readJson(req), user, { db: aiStore(rest()), env: process.env }));
});
