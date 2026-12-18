# KWANGU V11C — journal des modifications

## Beta 2 — fonctionnalités immobilières
- Formulaire de publication enrichi : période de paiement, avance, frais de visite, payeur, commission, payeur, conditions et prix négociable.
- Fiche publique : affichage des conditions financières et des frais déclarés.
- Demande de visite : choix de date et heure, note, confirmation de prise de connaissance des frais et insertion dans Supabase.
- Migration 005 : tables `visits`, `verification_requests` et `property_mandates`, politiques RLS, index anti-doublon de créneau et garde de modification des visites.
- Le design, les couleurs, les polices et la structure générale CSS sont conservés.

## Limites à ne pas masquer
- Appliquer `supabase/migrations/005_real_estate_workflows.sql` sur une base de préproduction avant usage.
- La gestion des réponses aux visites dans un tableau de bord propriétaire reste à développer.
- Les interfaces de vérification et de gestion des mandats restent à développer.
- Les notifications et rappels de visite ne sont pas encore intégrés.
- Les tests SQL réels nécessitent un projet Supabase de préproduction.
