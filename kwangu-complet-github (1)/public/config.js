// Réglages publics du site (aucun secret ici : la clé "anon" est publique par conception ; la sécurité est dans la base).
window.KWANGU_CONFIG={
  url:"https://zsaqqlnjawalmsdrdzkc.supabase.co",
  key:"sb_publishable_QvjbeKTFUooyGemcT2abDg_420exCD9",
  debug:true,        // mettre true UNIQUEMENT pendant vos tests pour voir les messages d'erreur détaillés
  captcha:"",         // clé de site Cloudflare Turnstile (anti-robots), laissez vide tant qu'elle n'est pas créée
  analytics:{src:"",attrs:{}}  // mesure d'audience, chargée seulement si le visiteur accepte les cookies (voir GUIDE)
};
