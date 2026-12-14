# KWANGU — état réel du projet

Rapport honnête : « testé » veut dire testé automatiquement sur un faux serveur Supabase (npm test). Rien n'a encore été exécuté sur un vrai PostgreSQL par l'équipe de développement : chaque migration SQL doit être essayée sur le vrai projet.

## Migrations à exécuter dans l'ordre (SQL Editor de Supabase, une seule fois chacune)
1. schema_complete.sql — installation de base (déjà faite)
2. 005_visits.sql — visites
3. 006_listing_transparency.sql — conditions des annonces, pause, archivage, historique, adresse privée
4. 007_market.sql — marché multisectoriel
5. 008_partners.sql — KWANGU Partners
6. 009_verification.sql — vérification avec documents privés (espace de stockage « kyc » privé)
7. 010_expiry_reminders.sql — expiration, renouvellement, rappels de visite, vues du marché, planification pg_cron
8. 011_quotes.sql — devis pour les services
9. 012_agencies.sql — agences multi-agents
10. 013_mandates.sql — mandats immobiliers
11. 014_mandate_signature.sql — signature électronique simple renforcée des mandats

## Fonctionnalités opérationnelles (codées et testées sur faux serveur)
- Annonces immobilières : publication, brouillon, modification avec historique, pause, réactivation, archivage, republication, expiration à 60 jours avec renouvellement ; conditions complètes ; adresse exacte privée.
- Visites : demande, confirmation, refus, report, annulation, historique, notifications, pas de double réservation, rappel 24 h avant (serveur).
- Vérification : documents envoyés dans un espace privé, examen par les vérificateurs, statuts demandée / en examen / vérifiée / refusée / expirée, badge « profil vérifié » et statut de l'annonce pilotés par le serveur.
- Marché : automobile, construction et matériaux, équipements et machines, services ; filtres, comparaison, contact, statuts, historique, expiration et renouvellement, compteur de vues, profil vendeur.
- Services : demandes de devis, devis du prestataire, acceptation ou refus par le client, notifications.
- KWANGU Partners : candidature, validation, annuaire, profil, collaboration par messagerie.
- Agences multi-agents : agence validée par l'administration, code d'invitation privé, agents avec accord explicite, permissions (publier, vitrine), affectation des annonces, performances par agent (annonces, vues, visites avec l'accord de l'agent), retrait ou départ d'un agent, historique des actions, annuaire public.
- Outils de calcul (matériaux, achat contre location, coût d'import, comparaison de devis) et intelligence de marché fondée sur les seules données KWANGU.
- Administration : statistiques (secteur, commune, visites, vérifications, vues, devis, partenaires), onglets Partenaires et Vérifications, bouton d'application des expirations et rappels.
- Mandats immobiliers : proposition par le propriétaire, signature électronique simple renforcée (code de confirmation, empreinte SHA-256 vérifiée par le serveur, preuves enregistrées, certificat de preuve imprimable ; voir docs/SIGNATURE-MANDATS.md), acceptation signée par l'agence, exclusivité, commission et conditions privées, affichage public limité, affectation du bien à l'agence, fin et expiration.
- Reçus de paiement : numéro, montant, référence, impression ou PDF, uniquement pour les paiements confirmés du demandeur.
- IA côté serveur : Gemini (recherche, description, photos, traduction, anti-fraude) et quatre assistants de secteur (voitures, construction, équipements, services) ; fournisseurs DeepSeek, Qwen, Kimi et GLM prévus mais désactivés (voir docs/IA-FOURNISSEURS.md). Nécessite les variables Netlify et le projet complet déployé.

## Nécessite une configuration externe
- Rappels et expirations automatiques : extension pg_cron de Supabase (Database > Extensions). Sans elle, le bouton de l'administration les déclenche à la demande.
- IA : GEMINI_API_KEY, GEMINI_MODEL, SUPABASE_SERVICE_ROLE_KEY, ZERO_COST_MODE=true.
- Paiements Mobile Money et bancaires : aucun fournisseur branché ; comptes marchands officiels, identifiants, vérification des retours et tests de transactions nécessaires.
- E-mails d'inscription : SMTP personnalisé dans Supabase.

## Pas encore développé
- Agences multi-agents (agents, permissions, mandats, affectation des annonces, performances).
- Vérification des conditions et activation réelle des fournisseurs d'IA autres que Gemini (à faire par vous, voir docs/IA-FOURNISSEURS.md) ; aucune IA réelle n'a été appelée pendant les tests.
- Paiements Mobile Money par API et remboursements automatiques (les remboursements restent manuels) ; signature électronique QUALIFIÉE des mandats (seule la signature simple renforcée existe) ; paiements Mobile Money : en attente de comptes et de documentation d'une passerelle.
- Rappels de visite et expirations en temps réel sans pg_cron.

## Points ouverts
- Message « Cannot read properties of undefined (reading 'u') » signalé une fois : cause non retrouvée malgré un test systématique de toutes les actions du site avec des données inattendues (aucun plantage de ce type). Le mode debug journalise le fichier et la ligne si elle revient.
- Tests sur le vrai Supabase (RLS, déclencheurs, stockage privé) : à faire après chaque migration.
- Mise en ligne : les adresses /marche, /partenaires, /visite, /modifier doivent être servies par le fichier _redirects fourni.
