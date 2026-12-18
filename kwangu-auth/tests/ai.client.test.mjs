import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
const src = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../src/js/20-ai.js'), 'utf8');
const props = [
  { id: 'a', t: 'Maison Golf', tr: 'location', type: 'Maison', c: 'Golf', q: 'Bel-Air', pr: 240, cur: 'USD', ch: '3', pk: true, mb: false, d: 'cour sécurisée', v: ['Téléphone'], st: 'publiée', ph: [], u: 'x' },
  { id: 'b', t: 'Maison Kenya', tr: 'location', type: 'Maison', c: 'Kenya', q: '', pr: 180, cur: 'USD', ch: '2', pk: false, mb: false, d: '', v: [], st: 'publiée', ph: [], u: 'x' },
  { id: 'c', t: 'Villa chère', tr: 'location', type: 'Maison', c: 'Golf', q: '', pr: 900, cur: 'USD', ch: '4', pk: true, mb: true, d: '', v: [], st: 'publiée', ph: [], u: 'x' },
  { id: 'd', t: 'Parcelle', tr: 'vente', type: 'Parcelle', c: 'Ruashi', q: '', pr: 30000, cur: 'USD', ch: '', pk: false, mb: false, d: '', v: [], st: 'publiée', ph: [], u: 'x' },
];
const ctx = { C: ['Lubumbashi', 'Kampemba', 'Kenya', 'Katuba', 'Ruashi', 'Annexe', 'Golf'], T: [], db: { props, reqs: [{ st: 'ouverte', qs: ['Golf'] }, { st: 'ouverte', qs: ['Golf, Kenya'] }, { st: 'fermée', qs: ['Golf'] }] }, R: [], F: {}, A: {}, P: (p) => `${p.pr} ${p.cur}`, E: (s) => String(s), console, fetch: async () => { throw new Error('réseau'); }, SB: null, Q: () => null, me: () => null };
ctx.pubs = () => ctx.db.props.filter((p) => p.st === 'publiée');
vm.createContext(ctx); vm.runInContext(src + '\nthis.__x={localParse,rankProps,yieldCalc,comparables,radar,tplDesc,callAi};', ctx);
const X = ctx.__x;
test('analyse locale : exemple du cahier des charges', () => {
  const f = X.localParse('Je cherche une maison de trois chambres à Golf, Lubumbashi, avec un budget maximum de 250 dollars par mois.');
  assert.equal(f.sector, 'immobilier'); assert.equal(f.transaction, 'location'); assert.equal(f.type, 'Maison'); assert.ok(f.communes.includes('Golf')); assert.equal(f.budget_max, 250); assert.equal(f.currency, 'USD'); assert.equal(f.bedrooms_min, 3);
});
test('analyse locale : secteurs et questions manquantes', () => {
  assert.equal(X.localParse('Je cherche une Toyota RAV4 automatique avec un budget de 8 000 dollars').sector, 'auto');
  assert.equal(X.localParse('Je cherche une excavatrice à louer pour un chantier').sector, 'equipement');
  assert.equal(X.localParse('Je veux construire une maison de trois chambres').sector, 'construction');
  assert.equal(X.localParse('plombier urgent').sector, 'services');
  const f = X.localParse('je veux une maison'); assert.ok(f.missing.length >= 2);
  assert.equal(X.localParse('budget 8 000 dollars').budget_max, 8000);
});
test('classement : explications, correspondances partielles, rien d’inventé', () => {
  const f = X.localParse('maison 3 chambres Golf 250 dollars location'); const r = X.rankProps(f);
  assert.equal(r[0].p.id, 'a'); assert.equal(r[0].no.length, 0); assert.ok(r[0].ok.some((x) => x.includes('dans le budget')));
  const b = r.find((x) => x.p.id === 'b'); assert.ok(b.no.some((x) => x.includes('commune')) && b.no.some((x) => x.includes('minimum demandé')));
  const c = r.find((x) => x.p.id === 'c'); assert.ok(c.no.some((x) => x.includes('au-dessus du budget')));
  assert.ok(!r.some((x) => x.p.id === 'd'), 'une parcelle à vendre ne correspond pas à une location');
});
test('rendement locatif : formules déterministes', () => {
  const r = X.yieldCalc({ price: 60000, rent: 500, vacancyPct: 10, annualCosts: 600 });
  assert.equal(r.gross, 10); assert.equal(r.netIncome, 4800); assert.equal(r.net, 8); assert.equal(r.payback, 12.5);
  assert.equal(X.yieldCalc({ price: 0, rent: 5 }), null); assert.equal(X.yieldCalc({ price: 1000, rent: 1, annualCosts: 100 }).payback, null);
});
test('prix affichés : fourchette, nombre de comparables, niveau de confiance', () => {
  const r = X.comparables({ tr: 'location', type: 'Maison', cur: 'USD' }); assert.equal(r.n, 3); assert.equal(r.min, 180); assert.equal(r.median, 240); assert.equal(r.max, 900); assert.equal(r.confidence, 'moyenne');
  assert.equal(X.comparables({ tr: 'vente', type: 'Maison', cur: 'USD' }).n, 0);
});
test('radar offre et demande : calculé sur les données visibles', () => {
  const r = X.radar(); const golf = r.find((x) => x.c === 'Golf'); assert.equal(golf.rq, 2); assert.equal(golf.ln, 2); assert.equal(golf.gap, 0);
  assert.equal(r.find((x) => x.c === 'Kenya').rq, 1);
});
test('description sans IA : uniquement les faits fournis', () => {
  const t = X.tplDesc({ type: 'Maison', tr: 'location', c: 'Golf', ch: '3', pr: '250', cur: 'USD' }); assert.match(t, /3 chambre/); assert.ok(!/piscine|jardin/.test(t));
});
test('IA indisponible : jamais d’erreur, alternative signalée', async () => { const r = await X.callAi('search_parse', { text: 'x' }); assert.equal(r.ok, false); assert.equal(r.fallback, true); });
