// Réglages publics du site (aucun secret ici : la clé "anon" est publique par conception ; la sécurité est dans la base).
window.KWANGU_CONFIG={
  url:"https://vdnssuvttadibrumthjl.supabase.co",
  key:"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZkbnNzdXZ0dGFkaWJydW10aGpsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyNTk0NDUsImV4cCI6MjExMDgzNTQ0NX0.qo9hESxUG8fDhQ-jkLlL6lcL3BJv3DmrrR6MKQWdw00",
  debug:false,        // mettre true UNIQUEMENT pendant vos tests pour voir les messages d'erreur détaillés
  captcha:"",         // clé de site Cloudflare Turnstile (anti-robots), laissez vide tant qu'elle n'est pas créée
  analytics:{src:"",attrs:{}}  // mesure d'audience, chargée seulement si le visiteur accepte les cookies (voir GUIDE)
};
