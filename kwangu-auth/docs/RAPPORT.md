# KWANGU V11C — rapport de livraison et limites

## Verdict

**V11C est une livraison de stabilisation du dépôt et de sa documentation. Elle n'est PAS prête pour une mise en production ni pour un pilote public.** Elle conserve les fonctionnalités existantes de V11B et clarifie les étapes de validation. Elle ne prétend pas avoir terminé les grands modules fonctionnels encore absents.

## Vérifications effectuées dans cet environnement

| Contrôle | Résultat | Portée |
|---|---|---|
| `npm test` | 44/44 réussis | Tests unitaires et statiques fournis dans le dépôt |
| `npm run check` | À exécuter à chaque modification | Vérification syntaxique du fichier principal |
| `npm run build` | Réussi | Construction locale du site dans `dist/` |
| `npm run test:e2e` | Non exécuté avec succès ici | Playwright et Chromium ne sont pas installés dans cet environnement |
| Tests RLS Supabase | Non exécutés | Aucun accès à une base PostgreSQL/Supabase de préproduction |
| Netlify / Gemini / e-mail SMTP / OAuth Apple-Facebook / paiements | Non vérifiés en réel | Nécessitent comptes, secrets, contrats et environnement externe |

Les 44 tests automatiques qui passent ne constituent pas une certification de sécurité et ne valident pas les intégrations externes.

## Corrections apportées à la livraison V11C

- Documentation du dépôt réécrite : suppression des références erronées à V9 et du nombre de tests obsolète.
- Version du paquet mise à jour en `11.0.0-beta.1`.
- Dépendance de développement Playwright déclarée pour préparer les tests navigateur.
- Commandes d'installation et de test navigateur documentées.
- Références de version V10 dans les commentaires de configuration IA mises à jour vers V11C.
- `dist/` reconstruit depuis les sources.

## Fonctionnalités héritées de V11B

Le rapport V11B documente le durcissement SQL des notifications, demandes, audit, rôles, messagerie, stockage privé et paiements manuels. Ces protections sont présentes dans les migrations, mais leur efficacité sur un vrai projet Supabase doit encore être confirmée en préproduction.

## Fonctionnalités qui restent à développer

1. Formulaire d'annonce complet : garantie, avance, période, frais de visite, commission, payeur et conditions.
2. Affichage complet des informations de transparence sur les fiches immobilières.
3. Modification des annonces, historique des changements, mandat d'agent, archivage et expiration.
4. Réservation des visites : calendrier, disponibilité, confirmation, annulation, statuts, notifications et prévention des doubles réservations.
5. Vérifications structurées des utilisateurs, propriétaires, mandats et biens, avec historique et accès privé aux justificatifs.
6. Gestion multi-agents des agences et permissions par membre.
7. Tableau de bord administratif complet et statistiques par commune/quartier.
8. Carte immobilière avec prix et filtres.
9. Assistants IA encore listés dans `docs/RESTE-A-FAIRE.md`.
10. Pages juridiques et accessibilité à finaliser et à faire valider.
11. Tests navigateur et tests d'intégration réels.

## Conditions avant pilote

- Installer Playwright et Chromium, puis obtenir un résultat E2E vert.
- Appliquer les migrations 001 à 004 en préproduction et exécuter `supabase/tests/rls_security.sql`.
- Tester les politiques RLS et les fonctions Netlify avec des comptes de test distincts.
- Vérifier les flux réels d'inscription, connexion, publication, consultation, signalement et administration.
- Configurer et tester les intégrations externes sans secrets dans le dépôt.
- Faire relire les mentions légales et les règles de traitement des données par un professionnel compétent en RDC.
- Effectuer une revue de sécurité indépendante avant d'exposer des données réelles.

**Ne pas appliquer de migration non vérifiée à la base de production. Ne pas annoncer les modules non terminés comme disponibles.**
