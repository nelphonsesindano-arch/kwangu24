// Petit serveur de test : sert dist/ comme Netlify (redirections _redirects, en-têtes _headers, y compris la politique de sécurité).
import { createServer } from 'node:http';
import { readFileSync, existsSync, statSync } from 'node:fs';
import { join, extname } from 'node:path';
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.webp': 'image/webp', '.jpg': 'image/jpeg', '.png': 'image/png', '.svg': 'image/svg+xml', '.ico': 'image/x-icon', '.xml': 'application/xml', '.txt': 'text/plain' };
export function serve(dist, port = 0) {
  const headers = readFileSync(join(dist, '_headers'), 'utf8'); const global = {};
  let cur = null; for (const l of headers.split('\n')) { if (/^\S/.test(l)) cur = l.trim(); else if (cur === '/*' && l.includes(':')) { const i = l.indexOf(':'); global[l.slice(0, i).trim()] = l.slice(i + 1).trim(); } }
  const routes = readFileSync(join(dist, '_redirects'), 'utf8').split('\n').filter(Boolean).map((l) => l.trim().split(/\s+/));
  const srv = createServer((req, res) => {
    const url = new URL(req.url, 'http://x'); let p = url.pathname; let file = join(dist, p), status = 200;
    if (!(existsSync(file) && statSync(file).isFile())) {
      const r = routes.find(([from]) => from === p || (from.endsWith('/*') && p.startsWith(from.slice(0, -1))) || from === '/*');
      file = join(dist, r ? r[1] : '404.html'); status = r ? +r[2] : 404;
    }
    res.writeHead(status, { 'content-type': MIME[extname(file)] || 'application/octet-stream', ...global }); res.end(readFileSync(file));
  });
  return new Promise((ok) => srv.listen(port, '127.0.0.1', () => ok({ srv, port: srv.address().port })));
}
