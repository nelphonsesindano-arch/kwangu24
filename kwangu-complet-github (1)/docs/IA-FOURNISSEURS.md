# IA : fournisseurs et assistants

## Principe
- Les clés ne sont JAMAIS dans le site : uniquement dans les variables d'environnement Netlify (côté serveur).
- Gemini est le seul fournisseur utilisé par défaut (quota gratuit). Aucun repli payant silencieux.
- Si l'IA est indisponible, le site bascule sur le mode sans IA (calculs locaux) et le dit à l'utilisateur.

## Assistants des secteurs (déjà inclus)
auto_assist (voitures), construction_assist, equipment_assist, service_assist. Ils reçoivent le texte de l'utilisateur et un contexte fabriqué à partir des vrais prix des annonces KWANGU. Les consignes interdisent d'inventer prix et statistiques et rappellent leurs limites (pas de contrôle mécanique à distance, pas de remplacement d'un ingénieur).

## Ajouter un autre fournisseur (DeepSeek, Qwen, Kimi, GLM)
Ils sont prévus mais DÉSACTIVÉS. Avant de les activer, vérifiez vous-même sur le site du fournisseur : conditions d'utilisation, disponibilité dans votre pays, adresse de l'API, nom du modèle, quota gratuit éventuel.
Variables à créer dans Netlify (remplacez NOM par DEEPSEEK, QWEN, KIMI ou GLM) :
- NOM_API_KEY : la clé secrète
- NOM_MODEL : le nom exact du modèle
- AI_NOM_URL : l'adresse complète de l'API « chat completions » du fournisseur (https obligatoire)
- AI_NOM_FREE=true : seulement si vous avez vérifié que l'usage est gratuit ; sinon le mode zéro coût le bloque
Puis, dans l'administration IA, activez le fournisseur et désactivez Gemini si vous voulez l'utiliser à sa place. L'analyse de photos reste réservée à Gemini.
