# KWANGU — état réel du projet

Rapport honnête : « testé » veut dire testé automatiquement sur un faux serveur Supabase (npm test). Rien n'a encore été exécuté sur un vrai PostgreSQL par l'équipe de développement : chaque migration SQL doit être essayée sur le vrai projet.

## Migrations à exécuter dans l'ordre (SQL Editor de Supabase, une seule fois chacune)
1. schema_complete.sql (installation de base, si le projet est neuf)
2. 005_visits.sql — visites
3. 006_listing_transparency.sql — conditions des annonces, pause, archivage, historique, adresse privée
4. 007_market.sql — marché multisectoriel
5. 008_partners.sql — KWANGU Partners

## Fonctionnalités opérationnelles (codées et testées sur faux serveur)
- Annonces immobilières : publication, brouillon, modification avec historique, pause, réactivation, archivage, republication ; avance, caution, frais de visite, commission et payeur, négociation, état, disponibilité, repères, équipements, conditions ; adresse exacte privée.
- Demandes de logement ; messagerie ; favoris ; signalements.
- Visites : demande, confirmation, refus, report (3 maximum), annulation, historique, notifications, pas de double réservation.
- Marché : automobile, construction et matériaux, équipements et machines, services ; filtres, comparaison, contact, statuts, historique.
- KWANGU Partners : candidature, validation par l'administration, annuaire public avec filtres, profil avec annonces liées, demande de collaboration par messagerie.
- Outils de calcul (déterministes, hypothèses affichées) : matériaux, achat contre location, coût d'import (taux saisis par l'utilisateur), comparaison de devis.
- Intelligence de marché fondée uniquement sur les données KWANGU, avec source, période et niveau de confiance.
- Administration : statistiques par secteur et par commune, visites, partenaires.
- IA Gemini côté serveur (recherche, description, photos, traduction, anti-fraude) : nécessite les variables d'environnement Netlify.

## Nécessite une configuration externe
- IA : clé GEMINI_API_KEY et GEMINI_MODEL (Google AI Studio), SUPABASE_SERVICE_ROLE_KEY, ZERO_COST_MODE=true.
- Paiements Mobile Money et bancaires : aucun fournisseur n'est branché ; il faut des comptes marchands officiels, les identifiants, la vérification des retours (callbacks) et des tests de transactions.
- E-mails d'inscription : SMTP personnalisé dans Supabase.

## Pas encore développé
- Vérification complète des comptes et des biens avec documents privés.
- Agences multi-agents (agents, permissions, mandats, performances).
- Expiration automatique des annonces et rappels de visite (tâche planifiée).
- Statistiques de vues par annonce du marché ; profil prestataire et devis pour les services.
- Assistants IA serveur pour les secteurs (voitures, construction, équipements, services) et autres fournisseurs d'IA.
- Reçus, factures, remboursements.

## Points ouverts
- Message « Cannot read properties of undefined (reading 'u') » signalé une fois : cause non retrouvée ; le mode debug journalise désormais le fichier et la ligne.
- Tests sur le vrai Supabase (RLS, déclencheurs) : à faire après chaque migration.
