# Outils et vérifications de la livraison V11C

| Outil / contrôle | Statut dans cette livraison | Limite |
|---|---|---|
| Node.js 22 / npm | Disponible | Environnement local uniquement |
| `npm test` | 44 tests réussis | Tests fournis, dont contrôles statiques ; ne remplacent pas les tests d'intégration |
| `npm run build` | Réussi | Génère `dist/` localement |
| `npm run check` | À exécuter après modification | Contrôle syntaxique limité au fichier indiqué dans package.json |
| Playwright | Déclaré comme dépendance de développement | Installer avec `npm install`, puis `npx playwright install chromium` |
| Test E2E | Non validé ici | Le paquet Playwright/Chromium était absent de l'environnement d'exécution |
| Supabase CLI / PostgreSQL | Non disponibles ici | Les migrations et tests RLS doivent être exécutés en préproduction |
| Netlify / Gemini / e-mail SMTP / OAuth Apple-Facebook / paiements | Non connectés ici | Exigent des comptes et secrets configurés hors du dépôt |

Aucune opération n'a été effectuée sur un compte externe ou une base de production.
