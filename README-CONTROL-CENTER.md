# KWANGU — Control Center (lot 1) : installation

## Ce qui est livré (réellement fonctionnel et testé)
| Module | État |
|---|---|
| Journal d'audit (append-only, chaîné SHA-256, vérifiable) | ✅ SQL + API + UI, testé sur vrai SQL |
| Rôles & permissions (création d'admins par Super Admin seul, anti-auto-élévation, dernier Super Admin protégé) | ✅ |
| Signalements & modération (12 catégories, examen, rejet/acceptation avec justification, historique) | ✅ (création côté utilisateur : RLS prête, formulaire public non branché) |
| Sanctions (motif obligatoire, suspension/blocage/réactivation, audit) | ✅ ; le statut est écrit dans `pub_profiles.s` — **à vérifier sur votre base** |
| Gestion des utilisateurs (liste, fiche, historique) | ✅ à partir de `pub_profiles` uniquement |
| CMS (blocs sécurisés, brouillon, aperçu, publication, programmation serveur, versions, restauration, corbeille) | ✅ pages publiées sur `/p/<id>` |
| Corbeille & restauration | ✅ pages CMS uniquement |
| Centre de notifications (tous / rôle / utilisateur, modèles, programmation) | ✅ canal **in-app** (`kw2_inbox`) |
| Copilote IA (Gemini, quota, données réelles, propositions confirmées avant exécution, traçabilité) | ✅ code + tests ; nécessite `GEMINI_API_KEY` + `GEMINI_MODEL` |
| Monitoring technique (Supabase, config sans secrets, IA 24 h, erreurs navigateur) | ✅ partiel |
| Exports CSV (utilisateurs, signalements, sanctions, audit) | ✅ |

## Ce qui N'EST PAS fait (honnêtement)
- Annonces, visites, agences, paiements, secteurs, vérifications, partenaires : leurs données vivent dans l'application actuelle dont le schéma SQL n'a pas été fourni → statistiques, rapports et corbeille correspondants **non reliés**.
- Rendu des pages internes de l'application (accueil, etc.) depuis le CMS : non relié (le CMS publie ses propres pages `/p/...`).
- E-mail/SMS, Mobile Money automatique, DeepSeek/Qwen/Kimi/GLM, export PDF, historique de déploiements Netlify, assistants IA métiers et intelligence de marché.
- Marketplace multisectoriel, expiration/rappels (existants via `kw_expire_now`, non retestés), photos/vidéos, anti-fraude.
- L'erreur « reading 'u' » (reproduction nécessaire).

## Installation
1. **Supabase → SQL Editor** : exécuter `supabase/migrations/010_kw2_control_center.sql` (additif, ne touche à aucune table existante). Puis, avec votre UUID (Authentication → Users) :
   `insert into public.kw2_admins(user_id, role) values ('<UUID>', 'super');`
2. **Netlify → Environment variables** : `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` (secret, jamais dans le navigateur) ; pour l'IA : `GEMINI_API_KEY`, `GEMINI_MODEL` (nom du modèle de votre compte), optionnel `KW2_AI_DAILY_MAX` (50) ; optionnel `KW2_REQUIRE_AAL2=1` pour exiger la double authentification.
3. **Déploiement** : les fonctions (`netlify/functions`) **ne sont pas déployées par un simple glisser-déposer du ZIP**. Utilisez Git (GitHub → Netlify) ou `netlify deploy --prod` (CLI).
4. Ouvrir `https://<votre-site>/control-center` avec le compte Super Admin.
5. Tests : `npm install && npm test` (39 tests : SQL/RLS sur PGlite, API, UI, CMS).

## Notes de sécurité
- `index.html` n'a pas été modifié : vos hashes CSP restent valides. Si vous modifiez un `<script>` inline : `npm run build:csp`.
- Mettre `debug:false` dans `config.js` une fois les tests terminés.
- Les tests SQL tournent sur PGlite (Postgres réel) avec un `auth.uid()` simulé : ils valident la logique RLS, pas votre projet Supabase en production — refaites un essai manuel après migration.

## Mise à jour — intégration des modules existants (14 décembre 2026)
- Nouvel onglet **Modules KWANGU** dans le Control Center, visible uniquement au Super Admin.
- Lecture paginée des tables métier déjà utilisées par l'application : `props`, `reqs`, `visits`, `market`, `partners`, `verifications`, `quotes`, `agencies`, `mandates`, `pays`.
- Le tableau de bord affiche maintenant les volumes de ces modules à partir des comptes Supabase (pas de statistiques fictives).
- Chaque consultation d'inventaire est ajoutée au journal d'audit.
- Le nouvel inventaire est en lecture seule. Les actions sensibles continuent d'utiliser les workflows existants dans `/super-admin` afin de ne pas contourner leurs validations métier.
- Aucun changement n'a été apporté à `index.html` ni aux scripts inline : les empreintes CSP existantes restent inchangées.

### Vérifications effectuées sur cette archive modifiée
- `node --check` sur les fichiers serveur et interface modifiés : réussi.
- Tests API + unitaires : 27/27 réussis, y compris les tests d'accès Super Admin et de refus des modules inconnus.
- La suite complète n'a pas pu être exécutée : les dépendances de test `@electric-sql/pglite` et `jsdom` ne sont pas installées dans l'environnement ; l'installation npm a expiré. Les tests SQL/RLS et UI restent donc à exécuter avec `npm install` avant le déploiement.

### Limites restant à lever avant la mise en production
- Les actions d'édition/suppression des annonces, paiements, agences et partenaires ne sont pas encore centralisées dans ce nouvel onglet ; elles restent accessibles dans le Super Admin historique.
- Les notifications e-mail/SMS, les paiements Mobile Money automatiques et les fournisseurs IA autres que Gemini nécessitent des comptes et secrets fournisseurs configurés.
- La validation réelle Supabase/Netlify et les tests des migrations doivent être faits dans le projet de production ou une préproduction.
