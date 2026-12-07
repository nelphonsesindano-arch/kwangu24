# Outils de développement : ce qui a été réellement vérifié (session du développement)

| Outil | Statut | Preuve |
|---|---|---|
| Playwright + Chromium | FONCTIONNE | `npm run test:e2e` : 21 contrôles dans un vrai Chromium (ordinateur et iPhone 13), politique de sécurité réelle appliquée, aucune erreur JavaScript, captures d'écran. Supabase y est une doublure. |
| Node 22, npm, git, Python | FONCTIONNENT | tests unitaires `npm test` (44) |
| GitHub (outil ou `gh`) | NON DISPONIBLE dans cette session | aucun outil GitHub trouvé, `gh` absent : le dépôt est livré en ZIP, à envoyer vous-même sur GitHub |
| Supabase CLI, Netlify CLI | ABSENTS du bac à sable (et réseau coupé) | `supabase` et `netlify` introuvables ; installation impossible sans internet |
| Connecteurs Supabase, Netlify, Context7 | PRÉSENTS dans la liste des outils, PAS ENCORE UTILISÉS | à vérifier par un appel en lecture seule avant tout usage ; aucune opération sur la production sans votre autorisation |
| Chrome DevTools, Security Guidance, Feature Dev | NON TROUVÉS comme outils ; le test navigateur Playwright capte les erreurs de console et de CSP | |

Limite essentielle : aucun test n'a pu joindre le vrai Supabase ni le vrai Netlify.
