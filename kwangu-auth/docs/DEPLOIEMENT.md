# Déploiement (GitHub + Netlify + Supabase)

## 1. GitHub
1. Créez un dépôt privé sur github.com. 2. Décompressez ce zip, puis envoyez tout son contenu dans le dépôt (bouton « Add file > Upload files », ou git). Ne téléversez jamais de fichier .env.

## 2. Supabase (si ce n'est pas déjà fait)
SQL Editor : exécutez `supabase/migrations/001_base.sql` (déjà exécuté chez vous : ne le refaites pas), puis, **après avoir activé la double authentification** (voir section 5), `002_security_core.sql`.

## 2 bis. V11 : ordre obligatoire
1. **Avant tout** : connectez-vous avec le compte propriétaire et activez la double authentification sur `/securite-2fa` (la migration 004 l'exige côté serveur ; sans elle vous perdriez l'accès Super Admin, secours : Supabase > Authentication > Users > supprimer le facteur MFA).
2. Exécutez `003_ai_core.sql` puis `004_security_hardening.sql` (SQL Editor). Idéalement d'abord sur un projet de préproduction, avec `supabase/tests/rls_security.sql`.
3. Après déploiement, ouvrez Super Admin : la ligne « Contrôle de santé » doit indiquer que toutes les protections sont en place.

## 3. Netlify
1. Netlify > Add new site > Import from Git > choisissez le dépôt. Netlify lit `netlify.toml` (build `node scripts/build.mjs`, publication `dist`).
2. Site configuration > Environment variables : créez `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` (secrète), `SITE_URL` (voir `.env.example`). Cochez « secret » pour la clé de service.
3. Deploy. Ouvrez `https://VOTRE-SITE/api/health` : doit répondre `{"ok":true,...}`.
4. Authentication (Supabase) > URL Configuration : Site URL = l'adresse du site.

## 3 bis. KWANGU AI avec Gemini (gratuit)
1. Supabase > SQL Editor : exécutez `supabase/migrations/003_ai_core.sql`.
2. Ouvrez Google AI Studio (aistudio.google.com) avec un compte Google, créez une clé API dans un projet **sans facturation** (c'est la vraie garantie de gratuité : sans carte, Google ne peut rien vous débiter).
3. Dans AI Studio, regardez les modèles proposés gratuitement et les limites de votre projet. Netlify > Environment variables : `GEMINI_API_KEY` (secrète), `GEMINI_MODEL` (nom exact du modèle), `ZERO_COST_MODE=true`. Redéployez.
4. Connectez-vous en Super Admin (avec 2FA) > menu « KWANGU AI » (`/centre-ia`) : réglez les limites en dessous de celles d'AI Studio, puis « Tester la connexion Gemini ». **Tant que ce test n'a pas réussi, Gemini n'est pas connecté.**
5. Données : le palier gratuit de Gemini peut utiliser les contenus envoyés pour améliorer les produits de Google (à vérifier dans leurs conditions). KWANGU n'envoie jamais de nom, téléphone ou e-mail ; l'analyse de photos n'envoie que les photos choisies par le propriétaire. Informez-en les utilisateurs dans la politique IA.


## 3 ter. Authentification KWANGU sans SMS

KWANGU utilise désormais l’adresse e-mail pour l’inscription, la connexion, la vérification OTP et la récupération du mot de passe. Aucun numéro de téléphone n’est demandé pour créer un compte ou se connecter.

1. Supabase > Authentication > Sign In / Providers : activez **Email** et désactivez **Phone** pour les nouveaux parcours.
2. Supabase > Authentication > Email Templates > Confirm signup : configurez le modèle pour afficher le code `{{ .Token }}` (le formulaire KWANGU attend un code OTP, pas uniquement un lien de confirmation). Vérifiez également le modèle de récupération si vous utilisez un code.
3. Supabase > Authentication > SMTP Settings : configurez un fournisseur SMTP vérifié, avec domaine/adresse d’expédition authentifiés. Le service e-mail par défaut peut être limité ; testez l’envoi réel et les courriers indésirables.
4. Pour Apple et Facebook : activez chaque fournisseur dans Authentication > Sign In / Providers, ajoutez les identifiants OAuth obtenus auprès d’Apple Developer et Meta for Developers, puis inscrivez l’URL de redirection de votre site (`https://VOTRE-SITE/dashboard`) dans les URL autorisées Supabase et dans les réglages des fournisseurs.
5. Avant le déploiement, vérifiez que les comptes existants ont une adresse e-mail confirmée. Les anciens comptes créés uniquement avec un numéro ne pourront plus se connecter par téléphone après ce changement : faites ajouter et confirmer une adresse e-mail à ces utilisateurs avant de désactiver leur ancienne méthode. Ne supprimez pas les numéros des profils/annonces lorsqu’ils servent de coordonnées de contact.

Les boutons Apple/Facebook ne fonctionneront qu’après configuration des identifiants OAuth réels dans Supabase. L’application ne peut pas créer ces identifiants à votre place.

## 4. Sauvegardes
GitHub > Settings > Secrets > ajoutez `SUPABASE_DB_URL` : la sauvegarde hebdomadaire (`.github/workflows/backup.yml`) s'exécute. Conservez aussi une copie hors GitHub.

## 5. Double authentification obligatoire du Super Admin
Connectez-vous avec le compte propriétaire : le site vous envoie sur `/securite-2fa`. Activez-la (Google Authenticator ou Authy). Ensuite seulement, exécutez `002_security_core.sql`. Secours en cas de perte : Supabase > Authentication > Users > votre compte > supprimer le facteur MFA.

## 6. Sans GitHub (provisoire)
Le zip `kwangu-v9-site-dist.zip` contient le site déjà construit : glissez son contenu dans Netlify > Deploys. Les fonctions serveur n'y fonctionnent pas.
