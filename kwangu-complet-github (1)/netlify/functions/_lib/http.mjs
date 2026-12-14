// Réponses HTTP communes. Les erreurs renvoyées au navigateur sont génériques : le détail reste dans les journaux du serveur (sans donnée personnelle).
export const json = (status, body, headers = {}) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...headers } });
export class HttpError extends Error { constructor(status, code, message) { super(message || code); this.status = status; this.code = code; } }
export async function readJson(req, max = 64 * 1024) {
  const text = await req.text();
  if (text.length > max) throw new HttpError(413, 'TOO_LARGE');
  try { return text ? JSON.parse(text) : {}; } catch { throw new HttpError(400, 'BAD_JSON'); }
}
export function handle(fn) {
  return async (req, ctx) => {
    try { return await fn(req, ctx); } catch (e) {
      if (e instanceof HttpError) return json(e.status, { error: e.code });
      console.error('function_error', e && e.code ? e.code : 'UNEXPECTED'); // volontairement sans message ni données
      return json(500, { error: 'SERVER_ERROR' });
    }
  };
}
