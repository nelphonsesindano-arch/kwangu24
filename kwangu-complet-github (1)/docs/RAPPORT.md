# KWANGU V11 — rapport d'avancement (version « durcissement de la sécurité », PAS encore prête pour le pilote)

## Verdict honnête
Cette livraison corrige les failles de sécurité prioritaires (section 2 de votre demande) et nettoie le code. **La plus grande partie des améliorations fonctionnelles de la V11 n'est pas encore faite** (voir « Non fait »). Ne lancez pas le pilote avec cette version.

## Fait, avec preuve
44 tests automatiques réussis (`npm test`), build réussi. Les protections SQL sont vérifiées statiquement par les tests ; **leur exécution réelle dans Postgres n'a pas été possible ici** : lancez `supabase/tests/rls_security.sql` en préproduction (voir docs/SECURITE.md).
| Demande | Réalisé | Où |
|---|---|---|
| 2A Notifications | Plus aucune création ni transfert depuis le navigateur ; « lu » seulement ; notifications créées par des déclencheurs de la base (message reçu, annonce, signalement, contestation, paiement, correspondance de demande) | migration 004, `kw_notify`, `kw_notifs_guard` |
| 2B Demandes | Mise à jour limitée au propriétaire ou au personnel autorisé ; propriétaire immuable ; statuts contrôlés | `reqs_upd`, `kw_reqs_guard` |
| 2C Audit | Écriture serveur seulement, immuable, chaîne de hachage vérifiable ; journalisation automatique : rôles, statuts de comptes, identité, statuts d'annonces, signalements, paiements, réglages | `kw_audit_guard`, `kw_audit`, `kw_audit_verify` |
| 2D Rôles | Tous les « with check (true) » remplacés ; personnel protégé contre les autres membres du personnel ; 2FA Super Admin intégrée à 004 (plus d'oubli possible) ; contrôle de santé visible dans Super Admin | `kw_profiles_guard`, `kw_health`, `/api/health` |
| 2E Messagerie | Participants distincts, limite de 30 nouvelles conversations par jour, aucune suppression ni modification de contenu | `convs_ins`, `kw_convs_guard`, `kw_msgs_guard` |
| 2F Stockage | Noms de fichiers stricts (dossier personnel, extension), bucket privé `private-docs` pour les documents, aucune écrasement possible, URL d'images IA limitées au dossier de l'utilisateur | `media_ins`, `docs_*`, `ai-run.mjs` |
| 8 Paiement manuel | Confirmation impossible sans référence de preuve, montant et devise ; impossible de confirmer son propre paiement ; Premium activé par la base ; revenus encaissés réels affichés | `kw_pays_guard`, `kw_trg_pays_premium`, Super Admin |
| 12 Qualité | Fichier dupliqué supprimé (`30-security.js`), code mort retiré en V9, aucun lien cassé (test) | |

## Non fait (à reprendre, voir docs/RESTE-A-FAIRE.md)
Formulaire de publication complet et transparence financière (avance, frais de visite, commission, négociation) · modification d'annonce avec historique et mandat d'agent · réservation de visites · système de vérifications structuré (documents, statuts, historique) · agences multi-agents · tableau de bord administrateur complet · assistants IA restants (Investment Advisor, Negotiator, Fraud Shield, Market Intelligence, Floor Plan, Virtual Tour, Translator, Property Assistant, voix) · pages juridiques complémentaires · carte avec prix · tests d'interface mobile et d'intégration sur Supabase/Netlify réels.

## Dépendances externes
Compte GitHub et Netlify (fonctions) · clé Gemini · SMS (Vonage payant) · SMTP · agrégateur de paiement · avocat · informations légales de l'exploitant.
