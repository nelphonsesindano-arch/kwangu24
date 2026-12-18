import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
const here = dirname(fileURLToPath(import.meta.url));
test('parcours du site (faux serveur Supabase, 54 contrôles)', () => {
  const r = spawnSync(process.execPath, [join(here, 'frontend.check.cjs')], { encoding: 'utf8' });
  const out = r.stdout + r.stderr;
  assert.ok(!/FAIL|ERR/.test(out), out);
  assert.match(out, /\d+ réussis, 0 échoués/);
});
