// Test dans un VRAI navigateur (Chromium via Playwright) : rendu, navigation, politique de sécurité, téléphone et ordinateur. Supabase est une doublure.
import { createRequire } from 'node:module';
import { readFileSync, mkdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from '../../scripts/build.mjs';
import { serve } from './server.mjs';
const here = dirname(fileURLToPath(import.meta.url));
const req = createRequire(import.meta.url);
let pw;
try {
  pw = req('playwright');
} catch {
  console.error('Playwright est absent. Exécutez : npm install puis npx playwright install chromium.');
  process.exit(2);
}
const OUT = process.env.SHOT_DIR || '/tmp/kwangu-shots'; mkdirSync(OUT, { recursive: true });
const { out } = build({ out: join(here, '../../dist') });
const { srv, port } = await serve(out);
const base = `http://127.0.0.1:${port}`, fake = readFileSync(join(here, 'fake-supabase.js'), 'utf8');
let browser;
try {
  browser = await pw.chromium.launch();
} catch (error) {
  console.error('Chromium Playwright est absent ou ne peut pas démarrer. Exécutez : npx playwright install chromium');
  console.error(error.message);
  process.exit(2);
}
let pass = 0, fail = 0; const ok = (n, c, d = '') => { console.log(c ? 'OK  ' : 'FAIL', n, d); c ? pass++ : fail++; };
async function open(device, path) {
  const ctx = await browser.newContext(device === 'mobile' ? { ...pw.devices['iPhone 13'] } : { viewport: { width: 1280, height: 800 } });
  const page = await ctx.newPage(); const problems = [];
  page.on('console', (m) => { if (m.type() === 'error' || /Content Security Policy/i.test(m.text())) problems.push(m.text()); });
  page.on('pageerror', (e) => problems.push('pageerror: ' + e.message));
  await page.route('**/*', (route) => { const u = route.request().url();
    if (u.startsWith(base)) return route.continue();
    if (u.includes('supabase.min.js')) return route.fulfill({ contentType: 'text/javascript', body: fake });
    return route.abort(); });
  await page.goto(base + path); await page.waitForSelector('#app *', { timeout: 8000 });
  return { ctx, page, problems };
}
for (const dev of ['desktop', 'mobile']) {
  const { ctx, page, problems } = await open(dev, '/');
  await page.waitForTimeout(4800); // fin de l'animation du logo
  ok(`[${dev}] accueil rendu`, (await page.textContent('h1')).includes('Votre logement'));
  ok(`[${dev}] animation du logo terminée`, (await page.locator('#splash').count()) === 0);
  ok(`[${dev}] annonces de test affichées`, (await page.locator('.card').count()) >= 3);
  ok(`[${dev}] aucune erreur JavaScript ni violation de la politique de sécurité`, problems.filter((p) => !/Failed to load resource|net::ERR/.test(p)).length === 0, JSON.stringify(problems.slice(0, 3)));
  ok(`[${dev}] pas de défilement horizontal`, await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1));
  await page.screenshot({ path: `${OUT}/accueil-${dev}.png` });
  if (dev === 'mobile') { await page.click('.burger'); ok('[mobile] menu ouvert', await page.locator('nav.open').count() === 1); await page.screenshot({ path: `${OUT}/menu-mobile.png` }); }
  await ctx.close();
}
{ const { ctx, page, problems } = await open('desktop', '/annonces'); await page.waitForTimeout(500);
  ok('route /annonces : liste', (await page.locator('.card').count()) >= 3); await page.selectOption('select[name="tr"]', 'vente'); await page.click('.filt .btn'); await page.waitForTimeout(300);
  ok('filtre « vente » : seulement la parcelle', (await page.locator('.card').count()) === 1 && (await page.url()).includes('tr=vente'));
  await page.goBack(); await ctx.close(); }
{ const { ctx, page } = await open('desktop', '/annonces/aaa111'); await page.waitForTimeout(400);
  ok('fiche d’une annonce', (await page.textContent('.det')).includes('Maison 3 chambres à Golf')); ok('rappel légal de la garantie locative visible', (await page.textContent('.det')).includes('3 mois'));
  await page.screenshot({ path: `${OUT}/fiche.png` }); await ctx.close(); }
{ const { ctx, page } = await open('mobile', '/ia'); await page.waitForTimeout(400);
  await page.fill('textarea[name="text"]', 'Je cherche une maison de trois chambres à Golf avec un budget maximum de 250 dollars par mois.'); await page.click('form[data-f="aifind"] .btn'); await page.waitForSelector('#air .card', { timeout: 5000 });
  const t = await page.textContent('#air'); ok('KWANGU AI sans serveur IA : analyse locale signalée', t.includes('Analyse locale (sans IA)')); ok('résultat expliqué (correspond / ne correspond pas)', t.includes('Correspond') && t.includes('dans le budget'));
  await page.screenshot({ path: `${OUT}/ia-mobile.png` }); await ctx.close(); }
{ const { ctx, page } = await open('mobile', '/connexion'); ok('page de connexion : pas de champ 2FA', (await page.locator('input[name="otp"]').count()) === 0);
  await page.fill('input[name="id"]', '0811111111'); await page.fill('input[name="pw"]', 'mauvais'); await page.click('form[data-f="login"] .btn'); await page.waitForTimeout(400);
  ok('mauvais identifiants : message générique', (await page.textContent('.toast')).includes('Identifiants incorrects')); await ctx.close(); }
{ const ctx = await browser.newContext(); const page = await ctx.newPage(); const r = await page.goto(base + '/page-qui-nexiste-pas'); ok('page inconnue : vraie réponse 404 et page personnalisée', r.status() === 404 && (await page.textContent('h1')) === '404'); await ctx.close(); }
{ const { ctx, page } = await open('desktop', '/droits'); ok('guide des droits (garantie locative)', (await page.textContent('#app')).includes('15/025')); await ctx.close(); }
await browser.close(); srv.close();
console.log(`\n${pass} réussis, ${fail} échoués. Captures : ${OUT}`); process.exit(fail ? 1 : 0);
