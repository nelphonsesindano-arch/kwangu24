# KWANGU — tâches restantes avant le pilote

Cette liste distingue les fonctions non développées des vérifications externes. La présence d'un écran ou d'un test statique ne signifie pas qu'un parcours complet est opérationnel.

## Priorité 1 — cœur immobilier
1. Formulaire d’annonce : période de paiement, garantie, avance, frais de visite, commission, payeur, conditions et négociation — ajoutés dans V11C.
2. Validation côté serveur des champs et affichage clair de tous les frais sur les fiches publiques.
3. Édition d'annonce, journal des changements, mandat d'agent, archivage et expiration.
4. Réservation des visites : demande de créneau, enregistrement sécurisé, statuts et prévention des doubles réservations — socle ajouté dans V11C. Notifications, rappels et interface de gestion propriétaire restent à terminer.
5. Vérifications : tables et statuts de demandes ajoutés dans V11C ; interface de soumission, stockage privé des justificatifs et workflow de validation restent à terminer.
6. Mandats : structure de données et permissions initiales ajoutées dans V11C ; interface d’administration des mandats et agences multi-agents reste à terminer.

## Priorité 2 — administration et expérience
7. Tableau de bord : annonces, visites, vérifications, signalements, revenus réellement encaissés et statistiques géographiques.
8. Carte immobilière avec prix, filtres et respect de la confidentialité de l'adresse.
9. Tests d'accessibilité, responsive et parcours utilisateur dans Chromium desktop/mobile.
10. Pages juridiques complémentaires et validation par un professionnel en RDC.

## Priorité 3 — IA et intégrations
11. Terminer les assistants : Investment Advisor, Negotiator, Fraud Shield, Market Intelligence, Floor Plan Assistant, Virtual Tour, Translator, Property Assistant et recherche vocale.
12. Tester Gemini réel, ses quotas, erreurs et mode sans IA. Aucun basculement automatique vers un fournisseur payant.
13. SMS, e-mail et paiements : uniquement après contrats, clés API et tests de webhooks. Les paiements manuels doivent rester clairement identifiés comme tels.

## Validation technique obligatoire
- `npm test`, `npm run check`, `npm run build`.
- `npm run test:e2e` après installation Playwright et Chromium.
- Appliquer les migrations 001–004 en préproduction et exécuter `supabase/tests/rls_security.sql`.
- Tester les fonctions Netlify et les intégrations sur des comptes de test.
- Revue de sécurité avant pilote.

## Hors périmètre immédiat
KWANGU doit d'abord terminer l'immobilier. KWANGU PARTNERS, les nouveaux fournisseurs Multi-AI, la vision 3D et les divisions Auto/Construction/Equipment/Services restent des phases distinctes et ne doivent pas retarder le MVP immobilier.
