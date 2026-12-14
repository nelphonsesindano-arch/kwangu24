// Tâches IA : consignes, validation stricte de la sortie. Le modèle ne reçoit que des données utiles (jamais de nom, téléphone ou e-mail).
const arr = (v, n = 12, len = 80) => (Array.isArray(v) ? v : []).filter((x) => typeof x === 'string').map((x) => x.trim().slice(0, len)).filter(Boolean).slice(0, n);
const str = (v, n) => (typeof v === 'string' ? v.trim().slice(0, n) : '');
const num = (v) => (Number.isFinite(+v) && v !== null && v !== '' ? +v : null);
const oneOf = (v, list, d) => (list.includes(v) ? v : d);
const JSON_ONLY = 'Réponds uniquement par un objet JSON valide, sans texte autour. Si une information est inconnue, mets null ou une liste vide : ne l’invente jamais.';
const clamp01 = (v) => Math.max(0, Math.min(1, num(v) ?? 0));
const sectorTask = (domaine, role) => ({
  staffOnly: false, maxOutputTokens: 700,
  system: `Tu es l’assistant ${domaine} de KWANGU, une marketplace de Lubumbashi (RDC). ${role} Règles : n’invente jamais un prix, une statistique ou une caractéristique ; distingue ce qui vient des données KWANGU fournies dans « contexte », de tes connaissances générales et de tes hypothèses ; si des informations manquent, pose des questions dans "questions" et mets "estimate" à null ; réponds en français simple. ${JSON_ONLY} Format : {"summary":"","questions":[],"recommendations":[],"risks":[],"estimate":null,"next_steps":[],"confidence":0}. "estimate" vaut {"low":0,"high":0,"currency":"USD|CDF","basis":"d’où vient la fourchette"} uniquement si le contexte fournit de vrais prix ; sinon null.`,
  user: (i) => `Demande : ${str(i.text, 800)}\nContexte (données KWANGU) : ${str(i.context, 900) || 'aucun'}`,
  validate: (o) => ({ summary: str(o.summary, 600), questions: arr(o.questions, 6, 160), recommendations: arr(o.recommendations, 6, 220), risks: arr(o.risks, 6, 220), estimate: o.estimate && typeof o.estimate === 'object' ? { low: num(o.estimate.low), high: num(o.estimate.high), currency: oneOf(o.estimate.currency, ['USD', 'CDF'], null), basis: str(o.estimate.basis, 220) } : null, next_steps: arr(o.next_steps, 6, 180), confidence: clamp01(o.confidence) }),
});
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
  auto_assist: sectorTask('de l’automobile', 'Tu aides un acheteur ou un vendeur de véhicule : cerner le besoin, comparer des véhicules, estimer les coûts d’achat et d’importation uniquement avec les chiffres fournis, repérer les risques d’une annonce, préparer la négociation. Tu ne peux pas vérifier l’état mécanique d’un véhicule à partir d’un texte ou de photos : dis-le et recommande un contrôle par un mécanicien indépendant ainsi que la vérification des documents (carte grise, assurance, contrôle technique, preuve de dédouanement).'),
  construction_assist: sectorTask('de la construction', 'Tu aides à préparer un projet de construction : liste des matériaux et des étapes, budget indicatif uniquement avec les prix fournis, comparaison de devis, questions à poser à l’entrepreneur ou au fournisseur. Tu ne remplaces ni un ingénieur ni un architecte : recommande de faire valider les plans, les dosages et la structure par un professionnel qualifié.'),
  equipment_assist: sectorTask('des équipements et machines', 'Tu aides à choisir, comparer, acheter ou louer des machines et équipements : caractéristiques techniques à vérifier, coût d’achat contre location avec les chiffres fournis, entretien et maintenance, documents et garanties à demander. Tu ne peux pas contrôler une machine à distance : recommande une inspection avant paiement.'),
  service_assist: sectorTask('des services professionnels', 'Tu aides les clients à préparer une demande de devis claire, comparer des prestataires et des devis, et les prestataires à présenter leur offre et organiser leur activité. Tu ne garantis jamais la qualité d’un prestataire : recommande de vérifier références, assurance et ce qui est inclus dans le devis.'),
};
export const TASK_IDS = Object.keys(TASKS);
