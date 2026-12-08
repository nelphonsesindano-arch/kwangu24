# Rapport de sécurité — KWANGU V11-alpha

## Failles corrigées
1. **Notifications** : n'importe quel compte actif pouvait en créer pour un autre (`n_ins`) et en modifier le contenu ou le destinataire (`n_upd`). → Insertion supprimée côté navigateur ; mise à jour limitée au champ « lu » ; création par fonctions serveur.
2. **Demandes de logement** : mise à jour sans re-vérification du propriétaire. → Re-vérification + déclencheur qui empêche tout changement de propriétaire.
3. **Journal d'audit** : insertion possible par le personnel depuis le navigateur (falsifiable). → Écriture réservée à la base, immuable, chaîne de hachage.
4. **Autres « with check (true) »** (profils, annonces, messages, signalements, paiements, réglages) → remplacés par des vérifications réelles.
5. **Personnel** : un administrateur pouvait suspendre ou modifier un autre membre du personnel. → Seul le Super Admin le peut.
6. **Paiements** : l'équipe finance pouvait déclarer un paiement confirmé sans preuve, et ne pouvait pas activer le Premium. → Preuve, montant, devise obligatoires ; Premium activé par la base.
7. **Stockage** : noms de fichiers non contraints. → Expression régulière stricte ; documents sensibles dans un bucket privé.
8. **Migration oubliable** : la 2FA du Super Admin dépendait de la 002. → Intégrée à la 004 + contrôle de santé qui alerte si une protection manque.

## Comment c'est vérifié
- 44 tests automatiques (`npm test`) dont des tests statiques des migrations (politiques, délimiteurs, cohérence des permissions SQL et Netlify, absence de SQL dynamique, RLS sur toutes les tables, absence de secrets).
- `supabase/tests/rls_security.sql` : 20 vérifications exécutables (A ne peut ni créer, ni modifier, ni lire les notifications de B ; propriétaire d'une demande immuable ; faux journaux refusés ; auto-promotion refusée ; Super Admin refusé sans 2FA ; compte suspendu bloqué ; conversation privée inaccessible). **Non exécuté ici.** Exécutez-le dans un projet Supabase de PRÉPRODUCTION (pas en production) : tout est annulé à la fin.

## Risques restants connus
- Les migrations SQL n'ont pas été exécutées dans un vrai Postgres par moi : une erreur de syntaxe est possible. Exécutez 004 en préproduction d'abord.
- Les fonctions Netlify et l'appel à Gemini n'ont pas été testés avec de vrais services.
- Écritures de journal pour l'export CSV du Super Admin : non journalisées (le navigateur ne peut plus écrire dans le journal).
- Pas de limitation de débit au niveau du réseau (seulement par table).
