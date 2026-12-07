# Reprise du travail — ce qui reste pour la V11 pilote (ordre recommandé)
1. Exécuter et corriger les migrations 003 et 004 + `rls_security.sql` en préproduction.
2. Annonces : champs de transparence (période, garantie, avance, frais de visite, commission et qui la paie, conditions, négociation), état, équipements, avenue/repère, adresse masquée ; validation côté base ; affichage sur la fiche.
3. Modification d'annonce (page dédiée) + historique des changements importants + mandat d'agent (preuve) + archivage/expiration.
4. Visites : table `visits`, index unique contre les doubles réservations, transitions contrôlées, notifications, rappels planifiés, frais annoncés avant confirmation.
5. Vérifications : table `verifications` (6 types, 6 statuts), historique, documents dans `private-docs`, URL signées pour le personnel, badges déduits des vérifications validées.
6. Agences multi-agents (membres, permissions individuelles, mandats).
7. Tableau de bord administrateur complet (visites, vérifications, statistiques par commune et quartier, catégories, communes).
8. Assistants IA restants, pages juridiques complémentaires, carte avec prix, accessibilité, tests d'interface.
9. Tests d'intégration en préproduction (Supabase + Netlify + Gemini réels), rapport final.

## Nouveaux mandats reçus (non démarrés dans le code)
- **KWANGU PARTNERS** (ordre prévu : base de données et sécurité, inscription et validation, tableau de bord, parrainage et attribution, annonces et opportunités soumises, moteur de commissions versionné, Marketing Center, paiements manuels et litiges, Super Admin, tests). Aucun paiement automatique de commission ; validation humaine obligatoire.
- **Multi-AI Engine** : adaptateurs DeepSeek, Qwen, Kimi, Doubao, GLM, Kling à ajouter seulement après vérification de leurs conditions d'API ; statuts FREE_AVAILABLE, FREE_QUOTA_LOW, FREE_QUOTA_EXHAUSTED, PAID_DISABLED, API_NOT_CONFIGURED, API_UNAVAILABLE, MANUAL_APPROVAL_REQUIRED.
- **AI Vision & 3D** : visionneuse GLB (Three.js), panoramas 360° (Pannellum), Gaussian Splats : à étudier et tester.
- Divisions Auto, Construction, Equipment, Services : après la finalisation de l'immobilier (phase 2 du mandat).
