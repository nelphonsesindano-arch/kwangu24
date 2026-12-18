# KWANGU — Passage à l'authentification par e-mail

## Parcours modifié
- Inscription : nom, adresse e-mail, mot de passe et type de compte ; aucun numéro de téléphone requis.
- Vérification de l'inscription : code OTP envoyé par e-mail.
- Connexion classique : adresse e-mail et mot de passe uniquement.
- Mot de passe oublié : code de récupération envoyé par e-mail uniquement.
- Connexion sociale : boutons Apple et Facebook. Leur fonctionnement dépend de la configuration OAuth dans Supabase.
- Les numéros restent utilisables comme coordonnées de contact dans les annonces/profils, mais ne servent plus à l'authentification.

## Configuration nécessaire dans Supabase
Consulter la section « Authentification KWANGU sans SMS » de `DEPLOIEMENT.md` : activer Email, configurer les modèles OTP avec `{{ .Token }}`, configurer SMTP, puis configurer Apple et Facebook et leurs URL de redirection.

## Attention aux anciens comptes
Les comptes existants créés uniquement avec un numéro de téléphone ne pourront plus utiliser la connexion par téléphone. Avant la mise en production, il faut leur faire ajouter et confirmer une adresse e-mail, sans supprimer leurs données ni leurs annonces. Ne désactivez pas le fournisseur Phone avant d'avoir préparé cette transition.

## Vérifications locales
- `npm run check` : syntaxe JavaScript.
- `npm run build` : construction du site.
- `npm test` : tests automatisés du dépôt.

Les tests locaux ne remplacent pas un test réel d'envoi SMTP ni les tests OAuth sur les comptes Apple et Meta configurés par le propriétaire.
