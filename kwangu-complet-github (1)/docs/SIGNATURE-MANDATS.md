# Signature électronique des mandats (simple renforcée)

## Ce que fait KWANGU
1. Le propriétaire relit le contrat généré, reçoit un code à usage unique (e-mail, ou SMS si le compte n'a pas d'e-mail) et le saisit : le serveur vérifie que cette confirmation est récente (moins de 5 minutes).
2. Le serveur calcule l'empreinte SHA-256 du contrat (identifiants, exclusivité, commission, fin, conditions). Après la proposition, ces termes ne peuvent plus changer.
3. L'agence relit le MÊME contrat, confirme avec un nouveau code, et le serveur vérifie que l'empreinte n'a pas changé.
4. Pour chaque signature, le serveur enregistre la date, l'empreinte, la confirmation par code, l'adresse réseau et l'appareil.
5. Les deux parties peuvent ouvrir et imprimer le « certificat de preuve » (enregistrer en PDF) et revérifier l'empreinte.

## Ce que cela n'est pas
Ce n'est pas une signature électronique qualifiée. Pour un mandat important, faites valider l'usage avec un avocat ou un notaire, ou utilisez un acte notarié.

## Si la confirmation par code posait problème
La vérification se fonde sur les informations d'authentification du jeton Supabase. Si, sur votre projet, la signature est refusée alors que le code est bon, désactivez temporairement l'exigence dans le SQL Editor (les preuves continuent d'être enregistrées) :
    insert into public.settings(key,data) values('sign','{"otp":"off"}') on conflict (key) do update set data='{"otp":"off"}';
Pour la réactiver : remplacez "off" par "on". Dites-moi alors ce qui s'est passé afin que je corrige.

## Prérequis
Le modèle d'e-mail « Magic link » de Supabase doit contenir le code ({{ .Token }}), comme configuré pour l'inscription.
