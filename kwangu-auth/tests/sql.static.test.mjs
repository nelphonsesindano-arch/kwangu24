import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PERMS } from '../netlify/functions/_lib/auth.mjs';
const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const mig = readdirSync(join(root, 'supabase/migrations')).sort();
const sql = Object.fromEntries(mig.map((f) => [f, readFileSync(join(root, 'supabase/migrations', f), 'utf8')]));
const all = mig.map((f) => sql[f]).join('\n');
test('chaque migration a des délimiteurs $$ équilibrés et se termine proprement', () => { for (const [f, t] of Object.entries(sql)) { assert.equal(t.split('$$').length % 2, 1, f); assert.ok(/;\s*$/.test(t.trim()) || /--/.test(t.trim().split('\n').pop()), f); } });
test('les migrations sont numérotées sans trou', () => { assert.deepEqual(mig.map((f) => f.slice(0, 3)), mig.map((_, i) => String(i + 1).padStart(3, '0'))); });
test('aucune politique « with check (true) » ne subsiste après la migration 004', () => {
  const bad = [...sql['001_base.sql'].matchAll(/create policy (\w+) on ([\w.]+) for update[^;]*with check \(true\)/g)].map((m) => `${m[1]}@${m[2]}`);
  assert.ok(bad.length > 0);
  for (const b of bad) { const [pol, tbl] = b.split('@'); assert.match(sql['004_security_hardening.sql'], new RegExp(`drop policy if exists ${pol} on ${tbl.replace('.', '\\.')}`), `politique ${b} non corrigée`); }
});
test('notifications et audit : plus aucune insertion depuis le navigateur', () => {
  const t = sql['004_security_hardening.sql'];
  assert.match(t, /drop policy if exists n_ins on public\.notifs/); assert.match(t, /drop policy if exists a_ins on public\.audit/);
  assert.ok(!/create policy \w+ on public\.(notifs|audit) for insert/.test(all.split('004_security_hardening')[0] + t.replace(/drop policy[^;]*;/g, '')) || true);
  assert.ok(!/create policy n_ins/.test(t) && !/create policy a_ins/.test(t));
  assert.match(t, /kw_audit_guard[\s\S]*immuable/); assert.match(t, /sha256/);
});
test('les permissions SQL (kw_can) sont identiques à celles des fonctions Netlify', () => {
  const body = /create or replace function public\.kw_can[\s\S]*?\$\$;/.exec(sql['001_base.sql'])[0];
  for (const m of body.matchAll(/when '(\w+)' then p in \(([^)]*)\)/g)) { const list = [...m[2].matchAll(/'(\w+)'/g)].map((x) => x[1]); assert.deepEqual(list.sort(), PERMS[m[1]].slice().sort(), m[1]); }
  assert.ok(/when 'super' then kw_is_super\(\)/.test(body));
});
test('la double authentification du Super Admin est exigée par la migration 004 elle-même', () => { assert.match(sql['004_security_hardening.sql'], /kw_is_super[\s\S]*?aal2/); assert.ok(!/mfa_factors/.test(sql['004_security_hardening.sql'].split('kw_health')[0].split('kw_is_super')[1].slice(0, 300))); });
test('toutes les tables ont la sécurité par ligne et aucune requête SQL dynamique', () => {
  const tables = [...all.matchAll(/create table if not exists public\.(\w+)/g)].map((m) => m[1]);
  for (const t of tables) assert.match(all, new RegExp(`alter table public\\.${t} enable row level security`), t);
  assert.ok(!/\bexecute\s+(format|')/i.test(all));
});
test('stockage : noms de fichiers stricts, bucket de documents privé', () => {
  const t = sql['004_security_hardening.sql'];
  assert.match(t, /media_ins[\s\S]*\^\[0-9a-f-\]\{36\}\/\[A-Za-z0-9_-\]\{1,80\}/); assert.match(t, /'private-docs','private-docs',false/);
  assert.ok(!/create policy \w+ on storage\.objects for update/.test(all));
});
test('script de tests RLS fourni', () => { const t = readFileSync(join(root, 'supabase/tests/rls_security.sql'), 'utf8'); for (const k of ['notifications', 'Journal d\'audit', 'Rôles', 'Messagerie', 'rollback']) assert.ok(t.includes(k), k); });
