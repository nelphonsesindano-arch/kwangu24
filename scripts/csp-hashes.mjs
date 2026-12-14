// Recalcule les empreintes SHA-256 des scripts inline d'index.html et met à jour _headers.
// À lancer après toute modification d'un <script> inline : npm run build:csp
import { readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
const html = readFileSync('index.html', 'utf8'), hs = readFileSync('_headers', 'utf8');
const hashes = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((m) => "'sha256-" + createHash('sha256').update(m[1]).digest('base64') + "'");
const out = hs.replace(/script-src 'self'( 'sha256-[^']+')+/, "script-src 'self' " + hashes.join(' '));
if (out === hs) console.log('Aucun changement (hashes déjà à jour).'); else { writeFileSync('_headers', out); console.log('_headers mis à jour :', hashes.length, 'hash(es)'); }
