# Rapport KWANGU V11C Beta 2

## Réalisé dans cette livraison
- Ajout des champs de transparence financière au formulaire d'annonce et à la fiche publique.
- Ajout d'une demande de visite connectée à la table Supabase `visits`.
- Ajout d'une migration sécurisée pour visites, demandes de vérification et mandats.
- Conservation du fichier CSS et des ressources visuelles d'origine.

## Validation locale
- `npm run check` : réussi.
- `npm test` : 44 tests réussis.
- `npm run build` : à exécuter après installation des dépendances dans l'environnement de livraison.

## Non vérifié
Aucune connexion au projet Supabase réel n'a été effectuée. La migration 005 doit être testée en préproduction. Aucun test navigateur Playwright réel n'est revendiqué.
