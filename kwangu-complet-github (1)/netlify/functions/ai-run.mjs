import { json, handle, readJson, HttpError } from './_lib/http.mjs';
import { requireUser } from './_lib/auth.mjs';
import { rest, env as envOf } from './_lib/supa.mjs';
import { aiStore } from './_lib/ai/store.mjs';
import { runAi } from './_lib/ai/core.mjs';
import { TASK_IDS } from './_lib/ai/tasks.mjs';
export const config = { path: '/api/ai-run' };
// Images : seulement des photos du dossier de l'utilisateur dans NOTRE stockage (évite qu'on fasse appeler n'importe quelle adresse par le serveur).
export function checkImageUrls(urls, userId, base) {
  const prefix = `${base}/storage/v1/object/public/media/${userId}/`;
  const list = (Array.isArray(urls) ? urls : []).slice(0, 4);
  for (const u of list) if (typeof u !== 'string' || !u.startsWith(prefix) || !/^[A-Za-z0-9_\-./:]+$/.test(u) || u.includes('..')) throw new HttpError(400, 'BAD_IMAGE');
  return list;
}
async function loadImages(urls, f = fetch) {
  const out = [];
  for (const u of urls) { const r = await f(u); if (!r.ok) throw new HttpError(400, 'BAD_IMAGE'); const mime = (r.headers.get('content-type') || '').split(';')[0]; if (!/^image\/(jpeg|png|webp)$/.test(mime)) throw new HttpError(400, 'BAD_IMAGE'); const buf = Buffer.from(await r.arrayBuffer()); if (buf.length > 4e6) throw new HttpError(400, 'IMAGE_TOO_LARGE'); out.push({ mime, b64: buf.toString('base64') }); }
  return out;
}
export default handle(async (req) => {
  if (req.method !== 'POST') throw new HttpError(405, 'METHOD');
  const user = await requireUser(req); const body = await readJson(req);
  if (!TASK_IDS.includes(body.task)) throw new HttpError(400, 'UNKNOWN_TASK');
  const images = body.task === 'photo_scan' ? await loadImages(checkImageUrls(body.images, user.id, envOf('SUPABASE_URL'))) : [];
  const res = await runAi({ task: body.task, input: body.input || {}, user, images }, { db: aiStore(rest()), env: process.env });
  return json(res.ok ? 200 : res.code === 'FORBIDDEN' ? 403 : 200, res);
});
