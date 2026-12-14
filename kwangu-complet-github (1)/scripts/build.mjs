// Construit dist/ : index.html (une seule page, scripts en ligne avec empreintes CSP), fichiers publics, _headers, _redirects.
import { readFileSync, writeFileSync, mkdirSync, readdirSync, cpSync, existsSync, rmSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const rd = (p) => readFileSync(join(ROOT, p), 'utf8');
export const SUPABASE_JS = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.106.1/dist/umd/supabase.min.js';
export const ROUTES = ['/', '/annonces', '/publier', '/recherche-logement', '/demandes', '/services', '/verification', '/verification-telephone', '/messages', '/connexion', '/inscription', '/compte', '/dashboard', '/admin', '/super-admin', '/reinitialisation', '/autour-de-moi', '/conditions', '/confidentialite', '/droits', '/mentions-legales', '/ia', '/credits', '/paiement', '/agence', '/aide', '/centre-ia', '/centre-paiements', '/securite-2fa', '/recu', '/visite', '/modifier', '/marche', '/marche/comparer', '/partenaires', '/partenaires/candidature', '/agences', '/agences/gestion', '/mandat', '/mandat/signer', '/mandat/preuve'];
export function bundleJs() {
  const dir = join(ROOT, 'src/js');
  return readdirSync(dir).filter((f) => f.endsWith('.js')).sort().map((f) => readFileSync(join(dir, f), 'utf8')).join('\n');
}
export function siteUrl() { return (process.env.SITE_URL || process.env.URL || 'https://kwanguapartnment.netlify.app').replace(/\/$/, ''); }
export function supabaseOrigin(cfgText) {
  const m = /url:\s*"(https:\/\/[^"]+)"/.exec(cfgText); return process.env.SUPABASE_URL || (m && m[1]) || '';
}
const sha = (t) => "'sha256-" + createHash('sha256').update(t).digest('base64') + "'";
export function build({ out = join(ROOT, 'dist') } = {}) {
  const SITE = siteUrl();
  rmSync(out, { recursive: true, force: true }); mkdirSync(out, { recursive: true });
  cpSync(join(ROOT, 'public'), out, { recursive: true });
  for (const f of ['robots.txt', 'sitemap.xml']) writeFileSync(join(out, f), rd('public/' + f).replaceAll('{{SITE}}', SITE));
  let cfg = rd('public/config.js');
  if (process.env.SUPABASE_URL && process.env.SUPABASE_ANON_KEY) {
    cfg = `window.KWANGU_CONFIG={url:${JSON.stringify(process.env.SUPABASE_URL)},key:${JSON.stringify(process.env.SUPABASE_ANON_KEY)},debug:${process.env.KWANGU_DEBUG === '1'},captcha:${JSON.stringify(process.env.TURNSTILE_SITE_KEY || '')},analytics:{src:"",attrs:{}}};\n`;
    writeFileSync(join(out, 'config.js'), cfg);
  }
  const js = bundleJs();
  const head = rd('src/head.html').replaceAll('{{SITE}}', SITE);
  const splash = rd('src/splash.html');
  const html = `<!DOCTYPE html>\n<html lang="fr"><head>${head}\n<style>${rd('src/styles.css')}</style></head>\n<body>\n${splash}\n<header id="nav"></header><main id="app"></main><footer id="ft"></footer>\n<script src="${SUPABASE_JS}"></script>\n<script src="/config.js"></script>\n<script>\n${js}\n</script></body></html>`;
  writeFileSync(join(out, 'index.html'), html);
  const inline = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((m) => sha(m[1]));
  const origin = supabaseOrigin(cfg);
  const ws = origin.replace('https://', 'wss://');
  const csp = [
    "default-src 'self'", `script-src 'self' ${inline.join(' ')} https://cdn.jsdelivr.net https://cdnjs.cloudflare.com https://challenges.cloudflare.com`,
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://cdnjs.cloudflare.com", 'font-src https://fonts.gstatic.com',
    "img-src 'self' data: blob: https://*.supabase.co https://tile.openstreetmap.org https://cdnjs.cloudflare.com", "media-src 'self' blob: https://*.supabase.co",
    `connect-src 'self' ${origin} ${ws} https://cdn.jsdelivr.net`.trim(), 'frame-src https://challenges.cloudflare.com', "object-src 'none'", "base-uri 'self'", "form-action 'self'", "frame-ancestors 'none'",
  ].join('; ');
  const noindex = ['/admin', '/super-admin', '/dashboard', '/compte', '/messages', '/credits', '/paiement', '/agence', '/centre-ia', '/centre-paiements', '/securite-2fa', '/recu'];
  let hd = `/*\n  Strict-Transport-Security: max-age=31536000; includeSubDomains\n  X-Content-Type-Options: nosniff\n  X-Frame-Options: DENY\n  Referrer-Policy: strict-origin-when-cross-origin\n  Permissions-Policy: camera=(self), microphone=(self), geolocation=(self), payment=()\n  Content-Security-Policy: ${csp}\n/*.webp\n  Cache-Control: public, max-age=31536000, immutable\n/*.jpg\n  Cache-Control: public, max-age=604800\n`;
  for (const p of noindex) hd += `${p}\n  X-Robots-Tag: noindex, nofollow\n`;
  writeFileSync(join(out, '_headers'), hd);
  const red = ROUTES.map((r) => `${r.padEnd(28)}/index.html   200`).join('\n') + `\n${'/annonces/*'.padEnd(28)}/index.html   200\n${'/marche/*'.padEnd(28)}/index.html   200\n${'/partenaires/*'.padEnd(28)}/index.html   200\n${'/agences/*'.padEnd(28)}/index.html   200\n${'/legal/*'.padEnd(28)}/index.html   200\n${'/*'.padEnd(28)}/404.html     404\n`;
  writeFileSync(join(out, '_redirects'), red);
  return { out, html, csp, inline };
}
if (process.argv[1] === fileURLToPath(import.meta.url)) { const r = build(); console.log(`dist/ construit : index.html ${(r.html.length / 1024).toFixed(0)} Ko, ${r.inline.length} scripts en ligne`); }
