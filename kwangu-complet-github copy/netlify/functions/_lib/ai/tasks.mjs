// Tâches IA : consignes, validation stricte de la sortie. Le modèle ne reçoit que des données utiles (jamais de nom, téléphone ou e-mail).
const arr = (v, n = 12, len = 80) => (Array.isArray(v) ? v : []).filter((x) => typeof x === 'string').map((x) => x.trim().slice(0, len)).filter(Boolean).slice(0, n);
const str = (v, n) => (typeof v === 'string' ? v.trim().slice(0, n) : '');
const num = (v) => (Number.isFinite(+v) && v !== null && v !== '' ? +v : null);
const oneOf = (v, list, d) => (list.includes(v) ? v : d);
const JSON_ONLY = 'Réponds uniquement par un objet JSON valide, sans texte autour. Si une information est inconnue, mets null ou une liste vide : ne l’invente jamais.';
export const TASKS = {
  search_parse: {
    staffOnly: false, maxOutputTokens: 500,
    system: `Tu es le routeur de KWANGU, une marketplace de Lubumbashi (RDC). Analyse la demande d’un client et extrais ses critères. Secteurs possibles : immobilier, auto, construction, equipement, services, inconnu. ${JSON_ONLY} Format : {"sector":"","intent":"","transaction":"location|vente|null","type":null,"communes":[],"quartiers":[],"budget_max":null,"currency":"USD|CDF|null","bedrooms_min":null,"features":[],"brand":null,"model":null,"year_min":null,"missing":[],"confidence":0}. "missing" liste les questions utiles à poser au client.`,
    user: (i) => `Demande du client : ${str(i.text, 600)}`,
    validate: (o) => ({ sector: oneOf(o.sector, ['immobilier', 'auto', 'construction', 'equipement', 'services', 'inconnu'], 'inconnu'), intent: str(o.intent, 20), transaction: oneOf(o.transaction, ['location', 'vente'], null), type: str(o.type, 30) || null, communes: arr(o.communes, 6, 30), quartiers: arr(o.quartiers, 6, 40), budget_max: num(o.budget_max), currency: oneOf(o.currency, ['USD', 'CDF'], null), bedrooms_min: num(o.bedrooms_min), features: arr(o.features, 10, 30), brand: str(o.brand, 30) || null, model: str(o.model, 30) || null, year_min: num(o.year_min), missing: arr(o.missing, 5, 120), confidence: Math.max(0, Math.min(1, num(o.confidence) ?? 0)) }),
  },
  describe_listing: {
    staffOnly: false, maxOutputTokens: 500,
    system: `Tu rédiges des annonces immobilières professionnelles en français pour KWANGU. Utilise UNIQUEMENT les faits fournis. N’invente aucune caractéristique, aucun équipement, aucun titre foncier, aucune distance. Maximum 120 mots, ton sobre. ${JSON_ONLY} Format : {"title":"","description":"","warnings":[]}. "warnings" liste les informations manquantes que le propriétaire devrait ajouter.`,
    user: (i) => `Faits : ${JSON.stringify(i.facts || {}).slice(0, 1500)}`,
    validate: (o) => ({ title: str(o.title, 90), description: str(o.description, 1200), warnings: arr(o.warnings, 6, 140) }),
  },
  photo_scan: {
    staffOnly: false, maxOutputTokens: 700, needsImages: true,
    system: `Tu analyses des photos d’un bien immobilier pour préparer une annonce. Décris SEULEMENT ce qui est visible sur les photos. Tu ne peux ni certifier la structure, ni les installations cachées, ni la propriété, ni l’état des réseaux (eau, électricité, plomberie). Distingue toujours le visible de l’inconnu. ${JSON_ONLY} Format : {"rooms_visible":[],"features_visible":[],"quality_issues":[],"not_visible_or_unknown":[],"suggested_description":""}.`,
    user: () => 'Analyse ces photos.',
    validate: (o) => ({ rooms_visible: arr(o.rooms_visible, 12, 40), features_visible: arr(o.features_visible, 15, 60), quality_issues: arr(o.quality_issues, 8, 100), not_visible_or_unknown: arr(o.not_visible_or_unknown, 10, 100), suggested_description: str(o.suggested_description, 900) }),
  },
  translate: {
    staffOnly: false, maxOutputTokens: 600,
    system: `Tu traduis fidèlement, sans ajouter ni retirer d’information. ${JSON_ONLY} Format : {"translation":""}.`,
    user: (i) => `Traduis en ${oneOf(i.target, ['fr', 'en'], 'fr') === 'fr' ? 'français' : 'anglais'} : ${str(i.text, 1500)}`,
    validate: (o) => ({ translation: str(o.translation, 2000) }),
  },
  fraud_assist: {
    staffOnly: true, maxOutputTokens: 500,
    system: `Tu aides un modérateur à examiner une annonce signalée. Tu ne décides jamais : tu proposes des points à vérifier. Tu n’accuses personne. ${JSON_ONLY} Format : {"concerns":[],"questions_to_ask":[],"disclaimer":""}.`,
    user: (i) => `Annonce : ${JSON.stringify(i.listing || {}).slice(0, 1500)} Signaux automatiques : ${JSON.stringify(arr(i.reasons, 8, 160))}`,
    validate: (o) => ({ concerns: arr(o.concerns, 8, 160), questions_to_ask: arr(o.questions_to_ask, 8, 160), disclaimer: 'Analyse indicative : la décision appartient au modérateur.' }),
  },
};
export const TASK_IDS = Object.keys(TASKS);
