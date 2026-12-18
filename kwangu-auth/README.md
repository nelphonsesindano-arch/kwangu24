# KWANGU V11C — dépôt source

Plateforme immobilière numérique de Lubumbashi (RDC). Cette livraison est une **version de stabilisation en développement**, pas une autorisation de mise en production.

## Structure

- `src/` : code source du site et styles.
- `public/` : ressources statiques et configuration publique.
- `scripts/build.mjs` : génère le site compilé dans `dist/`.
- `netlify/functions/` : fonctions serveur Netlify.
- `supabase/migrations/` : migrations SQL à appliquer dans l'ordre.
- `supabase/tests/` : tests de sécurité RLS à exécuter sur une base de préproduction.
- `tests/` : tests unitaires, statiques et tests de parcours.
- `tests/e2e/` : tests navigateur Playwright (dépendance à installer séparément).
- `docs/` : rapport d'état, sécurité, déploiement et tâches restantes.

## Commandes

```bash
npm install
npm test
npm run check
npm run build
```

Pour les tests navigateur :

```bash
npm install
npx playwright install chromium
npm run test:e2e
```

## Sécurité et déploiement

1. Lire `docs/RAPPORT.md`, `docs/SECURITE.md` et `docs/DEPLOIEMENT.md`.
2. Appliquer les migrations uniquement dans l'ordre et d'abord sur une base Supabase de préproduction.
3. Exécuter `supabase/tests/rls_security.sql` sur cette préproduction.
4. Configurer les variables d'environnement Netlify à partir de `.env.example` sans jamais publier de secrets.
5. Vérifier les fonctions Netlify et les intégrations externes avant tout pilote.

**État important :** les tests locaux ne prouvent pas le fonctionnement d'un vrai projet Supabase, Netlify, Gemini, SMS ou paiement. Voir `docs/RAPPORT.md` pour les limites et les fonctionnalités non terminées.
