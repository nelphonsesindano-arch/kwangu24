# KWANGU v9 — dépôt GitHub

Plateforme immobilière de Lubumbashi : site (une page, URLs propres), fonctions Netlify, migrations Supabase, tests.

```
src/            code source du site (src/js/*.js assemblés dans l'ordre des numéros)
public/         fichiers statiques (icônes, images, config.js, 404)
scripts/        build.mjs : construit dist/ (index.html, en-têtes de sécurité avec empreintes, redirections)
netlify/functions/   fonctions serveur (health + bibliothèques d'authentification) — base des phases suivantes
supabase/migrations/ 001 à 011 (dans l’ordre) : base, sécurité, IA, durcissement, visites, annonces transparentes, marché, partenaires, vérification, expiration, devis
tests/          35 tests automatiques : npm test
docs/           DEPLOIEMENT.md, RAPPORT.md
```
Commandes : `npm test` (tests), `npm run build` (génère dist/).
Important : lisez docs/RAPPORT.md pour l'état exact (ce qui est fait et ce qui reste).
