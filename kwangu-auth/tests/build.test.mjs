import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build, ROUTES } from '../scripts/build.mjs';
const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const { out, html, csp, inline } = build({ out: join(root, 'dist') });
const walk = (d) => readdirSync(d).flatMap((f) => (statSync(join(d, f)).isDirectory() ? walk(join(d, f)) : [join(d, f)]));
test('la politique de sécurité contient l’empreinte de chaque script en ligne', () => {
  for (const m of html.matchAll(/<script>([\s\S]*?)<\/script>/g)) {
    const h = "'sha256-" + createHash('sha256').update(m[1]).digest('base64') + "'";
    assert.ok(csp.includes(h));
  }
  assert.equal(inline.length, 2);
});
test('aucun secret dans le code livré (dist et sources)', () => {
  const files = [...walk(out), ...walk(join(root, 'src')), ...walk(join(root, 'netlify')), ...walk(join(root, 'supabase'))].filter((f) => /\.(html|js|mjs|sql|toml|css|txt|xml)$/.test(f));
  const bad = { 'clé service_role': /service_role['"]?\s*[:=]\s*['"]eyJ/, 'clé privée': /-----BEGIN [A-Z ]*PRIVATE KEY/, 'clé sk-': /\bsk-[A-Za-z0-9_-]{20,}/, 'secret Vonage': /NXFPVaJ/ };
  for (const f of files) {
    const t = readFileSync(f, 'utf8');
    for (const [n, re] of Object.entries(bad)) assert.ok(!re.test(t), `${n} trouvé dans ${f}`);
    for (const m of t.matchAll(/eyJ[\w-]{10,}\.(eyJ[\w-]{10,})\.[\w-]+/g)) {
      const p = JSON.parse(Buffer.from(m[1], 'base64url').toString());
      assert.equal(p.role, 'anon', `jeton non public dans ${f}`);
    }
  }
});
test('les routes publiques sont toutes redirigées vers l’application, le reste vers la page 404', () => {
  const red = readFileSync(join(out, '_redirects'), 'utf8');
  for (const r of ROUTES) assert.ok(red.includes(r.padEnd(28)), r);
  assert.match(red, /\/\*\s+\/404\.html\s+404/);
});
test('SEO et accessibilité de base', () => {
  assert.match(html, /<meta name="viewport"/); assert.match(html, /og:image/); assert.match(html, /rel="canonical"/);
  assert.equal((html.match(/<img(?![^>]*alt=)/g) || []).length, 0);
  assert.ok(!/[\u{1F300}-\u{1FAFF}\u2600-\u27BF\uFE0F]/u.test(html), 'emoji présent');
  assert.ok(!html.includes('Sindano'));
});
