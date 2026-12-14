// KWANGU Control Center — logique serveur (aucune dépendance). Exécutée côté Netlify uniquement.
// Variables d'environnement : SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (jamais dans le navigateur),
// optionnelles : GEMINI_API_KEY, GEMINI_MODEL, KW2_AI_DAILY_MAX, KW2_REQUIRE_AAL2=1.

export const ALL_PERMS = ['stats','users','reports','props','verifs','agencies','partners','content','pay','log','notifs','tech','trash','purge'];
export const ROLE_DEFAULTS = {
  super: ALL_PERMS,
  admin: ['stats','users','reports','verifs','agencies','partners','content','pay','log','notifs'],
  moderateur: ['stats','props','reports'],
  verificateur: ['verifs','props'],
  support: ['users','reports'],
  finance: ['stats','pay'],
  marketing: ['content','notifs'],
  technique: ['tech','stats'],
};
// action -> permission requise ('super' = Super Admin uniquement ; null = tout administrateur actif)
export const ACTION_PERM = {
  'me': null, 'dashboard': 'stats',
  'users.list': 'users', 'users.get': 'users', 'users.sanction': 'users',
  'reports.list': 'reports', 'reports.get': 'reports', 'reports.update': 'reports',
  'cms.list': 'content', 'cms.get': 'content', 'cms.save': 'content', 'cms.publish': 'content', 'cms.schedule': 'content',
  'cms.versions': 'content', 'cms.restore': 'content', 'cms.delete': 'content',
  'trash.list': 'trash', 'trash.restore': 'trash', 'trash.purge': 'purge',
  'admins.list': 'super', 'admins.set': 'super', 'admins.remove': 'super',
  'notif.list': 'notifs', 'notif.send': 'notifs', 'notif.template': 'notifs',
  'audit.list': 'log', 'audit.verify': 'log',
  'monitor.status': 'tech',
  'ai.ask': 'super', 'ai.confirm': 'super', 'ai.cancel': 'super', 'ai.history': 'super',
  'export.csv': 'stats', 'inventory.list': 'super',
};
const EXPORT_PERM = { users: 'users', reports: 'reports', audit: 'log', sanctions: 'users' };

export class HttpError extends Error { constructor(status, code, msg) { super(msg || code); this.status = status; this.code = code; } }
const bad = (m, code = 'BAD_INPUT') => new HttpError(400, code, m);
const J = (status, obj, extra = {}) => new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...extra } });

// ---------- utilitaires purs (testés) ----------
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isUuid = (v) => typeof v === 'string' && UUID.test(v);
const str = (v, n) => String(v ?? '').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '').trim().slice(0, n);
export const safeHref = (h) => { h = str(h, 500); return (/^\/(?!\/)/.test(h) || /^https:\/\/[^\s]+$/i.test(h) || /^#[\w-]*$/.test(h) || /^tel:\+?[0-9]+$/.test(h)) ? h : ''; };
export const safeMedia = (h) => { h = str(h, 500); return (/^\/(?!\/)[^\s]*$/.test(h) || /^https:\/\/[a-z0-9-]+\.supabase\.co\/[^\s]*$/i.test(h)) ? h : ''; };

export function sanitizeBlocks(content) {
  const src = content && Array.isArray(content.blocks) ? content.blocks : [];
  if (src.length > 60) throw bad('60 sections maximum');
  const out = [];
  src.forEach((b, i) => {
    if (!b || typeof b !== 'object') return;
    const base = { id: str(b.id, 40) || 'b' + i, type: str(b.type, 20), hidden: !!b.hidden };
    switch (base.type) {
      case 'heading': out.push({ ...base, text: str(b.text, 200), level: [1, 2, 3].includes(b.level) ? b.level : 2 }); break;
      case 'text': out.push({ ...base, text: str(b.text, 5000) }); break;
      case 'button': out.push({ ...base, label: str(b.label, 80), href: safeHref(b.href) }); break;
      case 'image': out.push({ ...base, src: safeMedia(b.src), alt: str(b.alt, 200) }); break;
      case 'video': out.push({ ...base, src: safeMedia(b.src), alt: str(b.alt, 200) }); break;
      case 'banner': out.push({ ...base, title: str(b.title, 150), text: str(b.text, 500), image: safeMedia(b.image), href: safeHref(b.href), label: str(b.label, 60) }); break;
      case 'list': out.push({ ...base, items: (Array.isArray(b.items) ? b.items : []).slice(0, 50).map((x) => str(x, 300)).filter(Boolean) }); break;
      case 'faq': out.push({ ...base, items: (Array.isArray(b.items) ? b.items : []).slice(0, 50).map((x) => ({ q: str(x && x.q, 300), a: str(x && x.a, 2000) })).filter((x) => x.q) }); break;
      default: throw bad('Type de section inconnu : ' + base.type);
    }
  });
  return { blocks: out };
}

export function toCsv(rows, cols) {
  const esc = (v) => {
    let s = v == null ? '' : typeof v === 'object' ? JSON.stringify(v) : String(v);
    if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; // neutralise l'injection de formules (Excel/Sheets)
    return /[",\n\r;]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
  };
  return '\uFEFF' + [cols.join(','), ...rows.map((r) => cols.map((c) => esc(r[c])).join(','))].join('\r\n');
}

export function buildAudience(a) {
  if (!a || typeof a !== 'object') throw bad('Audience invalide');
  if (a.type === 'all') return { type: 'all' };
  if (a.type === 'role') { if (!/^[a-z_]{3,20}$/.test(a.role || '')) throw bad('Rôle invalide'); return { type: 'role', role: a.role }; }
  if (a.type === 'user') { if (!isUuid(a.id)) throw bad('Utilisateur invalide'); return { type: 'user', id: a.id }; }
  throw bad("Audience non prise en charge (all, role, user). Secteur/agence : nécessite le schéma de vos tables.", 'AUDIENCE_UNSUPPORTED');
}

export const AI_ACTION_TYPES = ['suspend_user', 'block_user', 'notify', 'reject_report'];
export function validateProposals(list) {
  if (!Array.isArray(list)) return [];
  const out = [];
  for (const p of list.slice(0, 5)) {
    if (!p || !AI_ACTION_TYPES.includes(p.type)) continue;
    const pr = p.params || {}; let params;
    if (p.type === 'suspend_user' || p.type === 'block_user') { if (!isUuid(pr.user_id) || str(pr.reason, 300).length < 5) continue; params = { user_id: pr.user_id, reason: str(pr.reason, 300) }; }
    else if (p.type === 'reject_report') { if (!isUuid(pr.report_id) || str(pr.reason, 300).length < 5) continue; params = { report_id: pr.report_id, reason: str(pr.reason, 300) }; }
    else { try { params = { audience: buildAudience(pr.audience), title: str(pr.title, 120), body: str(pr.body, 1000) }; } catch { continue; } if (!params.title || !params.body) continue; }
    out.push({ type: p.type, label: str(p.label, 200), params, done: false });
  }
  return out;
}

export const jwtClaims = (t) => { try { return JSON.parse(Buffer.from(t.split('.')[1], 'base64url').toString('utf8')); } catch { return {}; } };

// ---------- accès Supabase (REST) ----------
function makeSb(env, fetchFn) {
  const base = env.SUPABASE_URL, key = env.SUPABASE_SERVICE_ROLE_KEY;
  if (!base || !key) throw new HttpError(503, 'NOT_CONFIGURED', 'SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY manquants côté serveur');
  const h = (x = {}) => ({ apikey: key, authorization: 'Bearer ' + key, 'content-type': 'application/json', ...x });
  const call = async (method, path, body, prefer) => {
    const r = await fetchFn(base + '/rest/v1/' + path, { method, headers: h(prefer ? { prefer } : {}), body: body === undefined ? undefined : JSON.stringify(body) });
    if (!r.ok) { const t = await r.text().catch(() => ''); throw new HttpError(502, 'DB_ERROR', 'Base de données : ' + t.slice(0, 200)); }
    const t = await r.text(); return t ? JSON.parse(t) : null;
  };
  return {
    get: (path) => call('GET', path),
    insert: (table, row) => call('POST', table, row, 'return=representation'),
    patch: (path, row) => call('PATCH', path, row, 'return=representation'),
    del: (path) => call('DELETE', path, undefined, 'return=representation'),
    rpc: (fn, args) => call('POST', 'rpc/' + fn, args || {}),
    async count(path) {
      const r = await fetchFn(base + '/rest/v1/' + path + (path.includes('?') ? '&' : '?') + 'select=id', { method: 'HEAD', headers: h({ prefer: 'count=exact' }) });
      const m = /\/(\d+)$/.exec(r.headers.get('content-range') || ''); return r.ok && m ? +m[1] : null;
    },
    async user(token) {
      const r = await fetchFn(base + '/auth/v1/user', { headers: { apikey: key, authorization: 'Bearer ' + token } });
      return r.ok ? r.json() : null;
    },
  };
}

const buckets = new Map();
function rateLimit(id, max = 90) { const m = Math.floor(Date.now() / 60000), k = id + ':' + m; const n = (buckets.get(k) || 0) + 1; buckets.set(k, n); if (buckets.size > 5000) for (const x of buckets.keys()) if (!x.endsWith(':' + m)) buckets.delete(x); if (n > max) throw new HttpError(429, 'RATE_LIMIT', 'Trop de requêtes, réessayez dans une minute.'); }

async function audit(c, action, objType, objId, result = 'ok', reason = null, meta = {}) {
  await c.sb.insert('kw2_audit', { actor: c.actor, action, object_type: objType, object_id: objId == null ? null : String(objId), result, reason, meta });
}

// ---------- actions métier ----------
async function applySanction(c, { user_id, kind, reason, report_id }) {
  if (!isUuid(user_id)) throw bad('Utilisateur invalide');
  if (!['avertissement', 'suspension', 'blocage', 'desactivation', 'reactivation'].includes(kind)) throw bad('Sanction invalide');
  reason = str(reason, 500); if (reason.length < 5) throw bad('Un motif d’au moins 5 caractères est obligatoire.', 'REASON_REQUIRED');
  const tgt = await c.sb.get(`kw2_admins?user_id=eq.${user_id}&role=eq.super&select=user_id`);
  if (tgt.length) throw new HttpError(403, 'PROTECTED', 'Un Super Admin ne peut pas être sanctionné depuis cette interface.');
  if (user_id === c.actor) throw new HttpError(403, 'SELF', 'Vous ne pouvez pas vous sanctionner vous-même.');
  const row = await c.sb.insert('kw2_sanctions', { user_id, kind, reason, actor: c.actor, report_id: report_id || null });
  const status = { suspension: 'suspendu', blocage: 'bloqué', desactivation: 'bloqué', reactivation: 'actif' }[kind];
  let applied = null;
  if (status) { try { const r = await c.sb.patch(`pub_profiles?id=eq.${user_id}`, { s: status }); applied = Array.isArray(r) && r.length > 0; } catch { applied = false; } }
  await audit(c, 'user.' + kind, 'user', user_id, applied === false ? 'partiel' : 'ok', reason, { sanction: row[0].id, statut_applique: applied });
  return { sanction: row[0], statut_applique: applied };
}

async function sendNotification(c, { audience, title, body, channel = 'app', scheduled_at = null }) {
  audience = buildAudience(audience); title = str(title, 120); body = str(body, 1000);
  if (!title || !body) throw bad('Titre et message obligatoires');
  if (channel !== 'app') throw new HttpError(501, 'CHANNEL_NOT_CONFIGURED', `Le canal « ${channel} » nécessite un fournisseur configuré (non branché).`);
  const sched = scheduled_at ? new Date(scheduled_at) : null;
  if (sched && (isNaN(sched) || sched < new Date())) throw bad('Date de programmation invalide');
  const [o] = await c.sb.insert('kw2_notif_outbox', { audience, title, body, channel, status: sched ? 'programme' : 'brouillon', scheduled_at: sched && sched.toISOString(), created_by: c.actor });
  await audit(c, sched ? 'notif.schedule' : 'notif.send', 'notification', o.id, 'ok', null, { audience });
  if (sched) return o;
  return deliverOutbox(c, o);
}

export async function deliverOutbox(c, o) {
  try {
    let ids = [];
    const a = o.audience;
    if (a.type === 'user') ids = [a.id];
    else {
      const q = a.type === 'role' ? `pub_profiles?s=eq.actif&role=eq.${encodeURIComponent(a.role)}&select=id` : 'pub_profiles?s=eq.actif&select=id';
      ids = (await c.sb.get(q + '&limit=20000')).map((r) => r.id);
    }
    for (let i = 0; i < ids.length; i += 500) await c.sb.insert('kw2_inbox', ids.slice(i, i + 500).map((id) => ({ user_id: id, title: o.title, body: o.body, outbox_id: o.id })));
    const [r] = await c.sb.patch(`kw2_notif_outbox?id=eq.${o.id}`, { status: 'envoye', sent_at: new Date().toISOString(), recipients: ids.length });
    return r;
  } catch (e) {
    const [r] = await c.sb.patch(`kw2_notif_outbox?id=eq.${o.id}`, { status: 'erreur', error: String(e.message).slice(0, 300) });
    await audit(c, 'notif.error', 'notification', o.id, 'erreur', null, { error: r.error });
    return r;
  }
}

async function cmsSave(c, b) {
  const slug = str(b.slug, 61); if (!/^[a-z0-9][a-z0-9-]{0,60}$/.test(slug)) throw bad('Identifiant de page invalide (a-z, 0-9, tirets)');
  const content = sanitizeBlocks(b.content); const title = str(b.title, 150); if (!title) throw bad('Titre obligatoire');
  const ex = await c.sb.get(`kw2_cms_pages?slug=eq.${slug}&select=slug`);
  if (ex.length) await c.sb.patch(`kw2_cms_pages?slug=eq.${slug}`, { title, draft: content, updated_by: c.actor, updated_at: new Date().toISOString(), deleted_at: null });
  else await c.sb.insert('kw2_cms_pages', { slug, title, draft: content, updated_by: c.actor });
  await c.sb.insert('kw2_cms_versions', { slug, content, kind: 'brouillon', by_user: c.actor, note: str(b.note, 200) || null });
  await audit(c, 'cms.save', 'page', slug); return { slug, blocks: content.blocks.length };
}
async function cmsPublish(c, slug, auto = false) {
  const [p] = await c.sb.get(`kw2_cms_pages?slug=eq.${encodeURIComponent(slug)}&deleted_at=is.null&select=*`); if (!p) throw new HttpError(404, 'NOT_FOUND', 'Page introuvable');
  const content = sanitizeBlocks(p.draft);
  await c.sb.patch(`kw2_cms_pages?slug=eq.${slug}`, { published: content, status: 'publie', scheduled_at: null });
  await c.sb.insert('kw2_cms_versions', { slug, content, kind: 'publication', by_user: c.actor, note: auto ? 'publication programmée' : null });
  await audit(c, auto ? 'cms.publish_scheduled' : 'cms.publish', 'page', slug); return { slug, status: 'publie' };
}
export const cmsPublishDue = async (env, fetchFn) => {
  const sb = makeSb(env, fetchFn), c = { sb, actor: null }, now = new Date().toISOString(), done = [];
  for (const p of await sb.get(`kw2_cms_pages?scheduled_at=lte.${encodeURIComponent(now)}&deleted_at=is.null&select=slug`)) { await cmsPublish(c, p.slug, true); done.push(p.slug); }
  const sent = [];
  for (const o of await sb.get(`kw2_notif_outbox?status=eq.programme&scheduled_at=lte.${encodeURIComponent(now)}&select=*`)) { const r = await deliverOutbox(c, o); sent.push({ id: o.id, status: r.status }); await audit(c, 'notif.send_scheduled', 'notification', o.id, r.status); }
  return { pages: done, notifications: sent };
};

async function aiAsk(c, prompt) {
  prompt = str(prompt, 1500); if (prompt.length < 3) throw bad('Question trop courte');
  const key = c.env.GEMINI_API_KEY, model = c.env.GEMINI_MODEL;
  if (!key || !model) throw new HttpError(503, 'AI_NOT_CONFIGURED', 'IA non configurée : définissez GEMINI_API_KEY et GEMINI_MODEL côté serveur.');
  const max = +c.env.KW2_AI_DAILY_MAX || 50, since = new Date(); since.setUTCHours(0, 0, 0, 0);
  const used = await c.sb.count(`kw2_ai_usage?at=gte.${encodeURIComponent(since.toISOString())}`);
  if (used != null && used >= max) throw new HttpError(429, 'AI_QUOTA', `Quota IA quotidien atteint (${max}).`);
  const [open, ex, tot, susp, recent] = await Promise.all([
    c.sb.count('kw2_reports?status=in.(nouveau,examen,info_demandee)'), c.sb.count('kw2_reports?status=eq.nouveau'),
    c.sb.count('pub_profiles?id=not.is.null'), c.sb.count('pub_profiles?s=neq.actif'),
    c.sb.get('kw2_reports?select=id,category,status,target_user,target_listing,reason,created_at&order=created_at.desc&limit=25')]);
  const ctx = { date: new Date().toISOString(), utilisateurs_total: tot, utilisateurs_non_actifs: susp, signalements_ouverts: open, signalements_nouveaux: ex, derniers_signalements: recent };
  const sys = 'Tu es l’assistant privé du Super Admin de KWANGU (marketplace RDC). Réponds en français, uniquement à partir des DONNÉES fournies. Si une donnée manque, dis-le : n’invente jamais de chiffre ni de fait. Les rapprochements entre comptes sont des indices, pas des preuves. Réponds en JSON strict : {"answer":"texte","proposals":[{"type":"suspend_user|block_user|notify|reject_report","label":"…","params":{…}}]}. Propose une action seulement si les données la justifient ; params : suspend_user/block_user {user_id,reason} ; reject_report {report_id,reason} ; notify {audience:{type:"all"|"role"|"user",role|id},title,body}. Rien n’est exécuté sans confirmation humaine.';
  const r = await c.fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, { method: 'POST', headers: { 'content-type': 'application/json', 'x-goog-api-key': key },
    body: JSON.stringify({ systemInstruction: { parts: [{ text: sys }] }, contents: [{ role: 'user', parts: [{ text: 'DONNÉES:\n' + JSON.stringify(ctx) + '\n\nDEMANDE: ' + prompt }] }], generationConfig: { responseMimeType: 'application/json', temperature: 0.2 } }) });
  const j = await r.json().catch(() => ({}));
  await c.sb.insert('kw2_ai_usage', { actor: c.actor, provider: 'gemini', model, tokens_in: j.usageMetadata?.promptTokenCount ?? null, tokens_out: j.usageMetadata?.candidatesTokenCount ?? null, ok: r.ok });
  if (!r.ok) throw new HttpError(502, 'AI_PROVIDER_ERROR', 'Fournisseur IA : ' + (j.error?.message || r.status).toString().slice(0, 150));
  let p; try { p = JSON.parse(j.candidates[0].content.parts[0].text); } catch { p = { answer: String(j.candidates?.[0]?.content?.parts?.[0]?.text || '').slice(0, 3000), proposals: [] }; }
  const proposed = validateProposals(p.proposals);
  const [row] = await c.sb.insert('kw2_ai_actions', { requested_by: c.actor, prompt, answer: str(p.answer, 4000), proposed });
  await audit(c, 'ai.ask', 'ai_action', row.id, 'ok', null, { propositions: proposed.length });
  return { id: row.id, answer: row.answer, proposals: proposed, donnees_utilisees: ctx };
}

async function aiConfirm(c, id, index) {
  if (!isUuid(id)) throw bad('Identifiant invalide');
  const [a] = await c.sb.get(`kw2_ai_actions?id=eq.${id}&select=*`); if (!a) throw new HttpError(404, 'NOT_FOUND', 'Action introuvable');
  const p = a.proposed[index]; if (!p || p.done) throw bad('Proposition invalide ou déjà exécutée');
  let res;
  if (p.type === 'suspend_user') res = await applySanction(c, { user_id: p.params.user_id, kind: 'suspension', reason: '[IA confirmée] ' + p.params.reason });
  else if (p.type === 'block_user') res = await applySanction(c, { user_id: p.params.user_id, kind: 'blocage', reason: '[IA confirmée] ' + p.params.reason });
  else if (p.type === 'reject_report') res = await reportsUpdate(c, { id: p.params.report_id, status: 'rejete', decision_reason: p.params.reason });
  else res = await sendNotification(c, p.params);
  a.proposed[index] = { ...p, done: true };
  const all = a.proposed.every((x) => x.done);
  await c.sb.patch(`kw2_ai_actions?id=eq.${id}`, { proposed: a.proposed, confirmed_by: c.actor, status: all ? 'execute' : 'propose', executed_at: new Date().toISOString(), result: { dernier: p.type } });
  await audit(c, 'ai.execute', 'ai_action', id, 'ok', null, { type: p.type, index });
  return { ok: true, result: res };
}

async function reportsUpdate(c, b) {
  if (!isUuid(b.id)) throw bad('Signalement invalide');
  const status = b.status; if (!['examen', 'info_demandee', 'accepte', 'rejete', 'clos'].includes(status)) throw bad('Statut invalide');
  const reason = str(b.decision_reason, 500);
  if (['rejete', 'accepte'].includes(status) && reason.length < 5) throw bad('Une justification est obligatoire.', 'REASON_REQUIRED');
  const [r] = await c.sb.patch(`kw2_reports?id=eq.${b.id}`, { status, decision_reason: reason || null, assigned_to: c.actor, updated_at: new Date().toISOString() });
  if (!r) throw new HttpError(404, 'NOT_FOUND', 'Signalement introuvable');
  await c.sb.insert('kw2_report_events', { report_id: b.id, actor: c.actor, action: status, note: reason || str(b.note, 500) || null });
  await audit(c, 'report.' + status, 'report', b.id, 'ok', reason || null); return r;
}

const ACTIONS = {
  async me(c) { return { user: c.actor, role: c.admin.role, perms: c.admin.perms, actions: Object.keys(ACTION_PERM).filter((a) => canDo(c.admin, a)) }; },
  async dashboard(c) {
    const s = c.sb, N = (p) => s.count(p);
    const [users, nonactifs, repOpen, repNew, cmsPub, notifSent, san7, props, reqs, visits, market, partners, verifs, quotes, agencies, mandates, pays] = await Promise.all([
      N('pub_profiles?id=not.is.null'), N('pub_profiles?s=neq.actif'), N('kw2_reports?status=in.(nouveau,examen,info_demandee)'), N('kw2_reports?status=eq.nouveau'),
      N('kw2_cms_pages?status=eq.publie&deleted_at=is.null'), N('kw2_notif_outbox?status=eq.envoye'), N(`kw2_sanctions?created_at=gte.${encodeURIComponent(new Date(Date.now() - 7 * 864e5).toISOString())}`),
      N('props?id=not.is.null'), N('reqs?id=not.is.null'), N('visits?id=not.is.null'), N('market?id=not.is.null'), N('partners?id=not.is.null'), N('verifications?id=not.is.null'), N('quotes?id=not.is.null'), N('agencies?id=not.is.null'), N('mandates?id=not.is.null'), N('pays?id=not.is.null')]);
    const roles = await s.get('pub_profiles?select=role&limit=50000'); const byRole = {}; roles.forEach((r) => { byRole[r.role] = (byRole[r.role] || 0) + 1; });
    const byCat = await s.get('kw2_reports?select=category&status=in.(nouveau,examen,info_demandee)&limit=5000'); const cats = {}; byCat.forEach((r) => { cats[r.category] = (cats[r.category] || 0) + 1; });
    return { source: 'Tables pub_profiles, kw2_reports, kw2_sanctions, kw2_cms_pages, kw2_notif_outbox', collecte: new Date().toISOString(),
      utilisateurs: { total: users, non_actifs: nonactifs, par_role: byRole }, signalements: { ouverts: repOpen, nouveaux: repNew, par_categorie: cats },
      sanctions_7j: san7, pages_publiees: cmsPub, notifications_envoyees: notifSent,
      modules: { annonces: props, demandes: reqs, visites, marketplace: market, partenaires: partners, verifications: verifs, devis: quotes, agences, mandats: mandates, paiements: pays },
      non_disponible: ['Montants et rapprochement des paiements : nécessitent le format métier du champ data et la confirmation du prestataire de paiement.', 'Statistiques géographiques : nécessitent la normalisation des communes et quartiers dans les annonces.'] };
  },
  async 'users.list'(c, b) {
    const q = str(b.q, 60).replace(/[(),*%]/g, ''), page = Math.max(0, +b.page | 0), lim = 25;
    let path = `pub_profiles?select=id,name,role,s,vf,zone,created_at&order=created_at.desc&limit=${lim}&offset=${page * lim}`;
    if (q) path += `&name=ilike.*${encodeURIComponent(q)}*`; if (b.status) path += `&s=eq.${encodeURIComponent(str(b.status, 20))}`; if (b.role) path += `&role=eq.${encodeURIComponent(str(b.role, 20))}`;
    const rows = await c.sb.get(path); const ids = rows.map((r) => r.id).join(',');
    const reps = ids ? await c.sb.get(`kw2_reports?target_user=in.(${ids})&select=target_user`) : []; const cnt = {}; reps.forEach((r) => { cnt[r.target_user] = (cnt[r.target_user] || 0) + 1; });
    return { page, users: rows.map((r) => ({ ...r, signalements: cnt[r.id] || 0 })) };
  },
  async 'users.get'(c, b) {
    if (!isUuid(b.id)) throw bad('Utilisateur invalide');
    const [[u], sanctions, reports, log] = await Promise.all([c.sb.get(`pub_profiles?id=eq.${b.id}&select=*`), c.sb.get(`kw2_sanctions?user_id=eq.${b.id}&order=created_at.desc&limit=50`),
      c.sb.get(`kw2_reports?target_user=eq.${b.id}&order=created_at.desc&limit=50`), c.sb.get(`kw2_audit?object_type=eq.user&object_id=eq.${b.id}&order=id.desc&limit=50&select=at,actor,action,result,reason`)]);
    if (!u) throw new HttpError(404, 'NOT_FOUND', 'Utilisateur introuvable');
    await audit(c, 'user.view', 'user', b.id); return { user: u, sanctions, reports, historique: log };
  },
  async 'users.sanction'(c, b) { return applySanction(c, b); },
  async 'reports.list'(c, b) {
    let p = 'kw2_reports?select=*&order=created_at.desc&limit=100'; if (b.status) p += `&status=eq.${encodeURIComponent(str(b.status, 20))}`; if (b.category) p += `&category=eq.${encodeURIComponent(str(b.category, 30))}`;
    return { reports: await c.sb.get(p) };
  },
  async 'reports.get'(c, b) {
    if (!isUuid(b.id)) throw bad('Signalement invalide'); const [r] = await c.sb.get(`kw2_reports?id=eq.${b.id}&select=*`); if (!r) throw new HttpError(404, 'NOT_FOUND', 'Signalement introuvable');
    const sim = r.target_user ? await c.sb.count(`kw2_reports?target_user=eq.${r.target_user}`) : null;
    return { report: r, signalements_similaires: sim == null ? null : Math.max(0, sim - 1), events: await c.sb.get(`kw2_report_events?report_id=eq.${b.id}&order=at.asc`) };
  },
  async 'reports.update'(c, b) { return { report: await reportsUpdate(c, b) }; },
  async 'cms.list'(c) { return { pages: await c.sb.get('kw2_cms_pages?select=slug,title,status,scheduled_at,updated_at,deleted_at&deleted_at=is.null&order=slug') }; },
  async 'cms.get'(c, b) { const [p] = await c.sb.get(`kw2_cms_pages?slug=eq.${encodeURIComponent(str(b.slug, 61))}&select=*`); if (!p) throw new HttpError(404, 'NOT_FOUND', 'Page introuvable'); return { page: p }; },
  async 'cms.save'(c, b) { return cmsSave(c, b); },
  async 'cms.publish'(c, b) { return cmsPublish(c, str(b.slug, 61)); },
  async 'cms.schedule'(c, b) {
    const d = new Date(b.at); if (isNaN(d) || d < new Date()) throw bad('Date invalide'); const slug = str(b.slug, 61);
    const r = await c.sb.patch(`kw2_cms_pages?slug=eq.${encodeURIComponent(slug)}&deleted_at=is.null`, { scheduled_at: d.toISOString() }); if (!r.length) throw new HttpError(404, 'NOT_FOUND', 'Page introuvable');
    await audit(c, 'cms.schedule', 'page', slug, 'ok', null, { at: d.toISOString() }); return { slug, scheduled_at: d.toISOString() };
  },
  async 'cms.versions'(c, b) { return { versions: await c.sb.get(`kw2_cms_versions?slug=eq.${encodeURIComponent(str(b.slug, 61))}&order=id.desc&limit=50`) }; },
  async 'cms.restore'(c, b) {
    const [v] = await c.sb.get(`kw2_cms_versions?id=eq.${+b.version | 0}&select=*`); if (!v) throw new HttpError(404, 'NOT_FOUND', 'Version introuvable');
    const content = sanitizeBlocks(v.content); await c.sb.patch(`kw2_cms_pages?slug=eq.${encodeURIComponent(v.slug)}`, { draft: content, updated_by: c.actor, updated_at: new Date().toISOString() });
    await c.sb.insert('kw2_cms_versions', { slug: v.slug, content, kind: 'restauration', by_user: c.actor, note: 'depuis version ' + v.id });
    await audit(c, 'cms.restore', 'page', v.slug, 'ok', null, { version: v.id }); return { slug: v.slug };
  },
  async 'cms.delete'(c, b) {
    const slug = str(b.slug, 61), reason = str(b.reason, 300); if (reason.length < 5) throw bad('Motif obligatoire', 'REASON_REQUIRED');
    const [p] = await c.sb.get(`kw2_cms_pages?slug=eq.${encodeURIComponent(slug)}&deleted_at=is.null&select=*`); if (!p) throw new HttpError(404, 'NOT_FOUND', 'Page introuvable');
    await c.sb.insert('kw2_trash', { entity: 'cms_page', entity_id: slug, snapshot: p, deleted_by: c.actor, reason });
    await c.sb.patch(`kw2_cms_pages?slug=eq.${encodeURIComponent(slug)}`, { deleted_at: new Date().toISOString(), status: 'masque' });
    await audit(c, 'cms.delete', 'page', slug, 'ok', reason); return { slug, corbeille: true };
  },
  async 'trash.list'(c) { return { items: await c.sb.get('kw2_trash?purged_at=is.null&restored_at=is.null&order=deleted_at.desc&limit=200&select=id,entity,entity_id,deleted_by,reason,deleted_at') }; },
  async 'trash.restore'(c, b) {
    if (!isUuid(b.id)) throw bad('Élément invalide'); const [t] = await c.sb.get(`kw2_trash?id=eq.${b.id}&purged_at=is.null&restored_at=is.null&select=*`); if (!t) throw new HttpError(404, 'NOT_FOUND', 'Élément introuvable');
    if (t.entity !== 'cms_page') throw new HttpError(501, 'ENTITY_UNSUPPORTED', 'Seules les pages CMS sont gérées (les annonces dépendent du schéma de l’application).');
    await c.sb.patch(`kw2_cms_pages?slug=eq.${encodeURIComponent(t.entity_id)}`, { deleted_at: null, status: 'brouillon' });
    await c.sb.patch(`kw2_trash?id=eq.${b.id}`, { restored_at: new Date().toISOString() }); await audit(c, 'trash.restore', t.entity, t.entity_id); return { restored: t.entity_id };
  },
  async 'trash.purge'(c, b) {
    const reason = str(b.reason, 300); if (!isUuid(b.id) || reason.length < 5) throw bad('Élément et motif obligatoires', 'REASON_REQUIRED');
    const [t] = await c.sb.get(`kw2_trash?id=eq.${b.id}&purged_at=is.null&select=*`); if (!t) throw new HttpError(404, 'NOT_FOUND', 'Élément introuvable');
    if (t.entity === 'cms_page') await c.sb.del(`kw2_cms_pages?slug=eq.${encodeURIComponent(t.entity_id)}&deleted_at=not.is.null`);
    await c.sb.patch(`kw2_trash?id=eq.${b.id}`, { purged_at: new Date().toISOString(), snapshot: {} }); await audit(c, 'trash.purge', t.entity, t.entity_id, 'ok', reason); return { purged: t.entity_id };
  },
  async 'admins.list'(c) { return { admins: await c.sb.get('kw2_admins?select=*&order=created_at') }; },
  async 'admins.set'(c, b) {
    if (!isUuid(b.user_id)) throw bad('Utilisateur invalide'); if (!ROLE_DEFAULTS[b.role]) throw bad('Rôle invalide');
    if (b.user_id === c.actor) throw new HttpError(403, 'SELF', 'Vous ne pouvez pas modifier vos propres permissions.');
    const perms = [...new Set([...(ROLE_DEFAULTS[b.role]), ...((Array.isArray(b.perms) ? b.perms : []).filter((p) => ALL_PERMS.includes(p)))])];
    const ex = await c.sb.get(`kw2_admins?user_id=eq.${b.user_id}&select=user_id`);
    if (ex.length) await c.sb.patch(`kw2_admins?user_id=eq.${b.user_id}`, { role: b.role, perms, active: b.active !== false }); else await c.sb.insert('kw2_admins', { user_id: b.user_id, role: b.role, perms, created_by: c.actor });
    await audit(c, 'admin.set', 'admin', b.user_id, 'ok', str(b.reason, 300) || null, { role: b.role, perms }); return { user_id: b.user_id, role: b.role, perms };
  },
  async 'admins.remove'(c, b) {
    if (!isUuid(b.user_id)) throw bad('Utilisateur invalide'); if (b.user_id === c.actor) throw new HttpError(403, 'SELF', 'Vous ne pouvez pas vous retirer vous-même.');
    await c.sb.del(`kw2_admins?user_id=eq.${b.user_id}`); await audit(c, 'admin.remove', 'admin', b.user_id, 'ok', str(b.reason, 300) || null); return { removed: b.user_id };
  },
  async 'notif.list'(c) { const [o, t] = await Promise.all([c.sb.get('kw2_notif_outbox?select=*&order=created_at.desc&limit=100'), c.sb.get('kw2_notif_templates?select=*&order=name')]); return { envois: o, modeles: t }; },
  async 'notif.send'(c, b) { return { notification: await sendNotification(c, b) }; },
  async 'notif.template'(c, b) { const name = str(b.name, 60), title = str(b.title, 120), body = str(b.body, 1000); if (!name || !title || !body) throw bad('Nom, titre et message obligatoires'); const [t] = await c.sb.insert('kw2_notif_templates', { name, title, body, created_by: c.actor }); await audit(c, 'notif.template', 'template', t.id); return { template: t }; },
  async 'audit.list'(c, b) { let p = 'kw2_audit?select=*&order=id.desc&limit=200'; if (b.action) p += `&action=like.${encodeURIComponent(str(b.action, 40).replace(/[*%]/g, ''))}*`; return { events: await c.sb.get(p) }; },
  async 'audit.verify'(c) { return (await c.sb.rpc('kw2_audit_verify'))[0] || { ok: true }; },
  async 'monitor.status'(c) {
    const t0 = Date.now(), ping = async (path) => { const s = Date.now(); try { const r = await c.fetch(c.env.SUPABASE_URL + path, { headers: { apikey: c.env.SUPABASE_SERVICE_ROLE_KEY } }); return { ok: r.ok, ms: Date.now() - s, status: r.status }; } catch (e) { return { ok: false, ms: Date.now() - s, error: String(e.message).slice(0, 80) }; } };
    const [auth, rest] = await Promise.all([ping('/auth/v1/health'), ping('/rest/v1/')]);
    const failing = [['supabase_auth', auth], ['supabase_rest', rest]].filter(([, v]) => !v.ok);
    for (const [n, v] of failing) await c.sb.insert('kw2_events', { level: 'critical', source: n, message: 'Service indisponible', meta: v }).catch(() => {});
    const since = encodeURIComponent(new Date(Date.now() - 864e5).toISOString());
    const [events, usage] = await Promise.all([c.sb.get('kw2_events?select=*&order=id.desc&limit=50'), c.sb.get(`kw2_ai_usage?at=gte.${since}&select=provider,ok,tokens_in,tokens_out&limit=5000`)]);
    const prov = {}; usage.forEach((u) => { const p = (prov[u.provider] ||= { appels: 0, erreurs: 0, tokens: 0 }); p.appels++; if (!u.ok) p.erreurs++; p.tokens += (u.tokens_in || 0) + (u.tokens_out || 0); });
    const has = (k) => !!c.env[k]; // jamais la valeur, seulement la présence
    return { verifie_le: new Date().toISOString(), services: { supabase_auth: auth, supabase_rest: rest }, fonction_ms: Date.now() - t0,
      configuration: { SUPABASE_SERVICE_ROLE_KEY: has('SUPABASE_SERVICE_ROLE_KEY'), GEMINI_API_KEY: has('GEMINI_API_KEY'), GEMINI_MODEL: has('GEMINI_MODEL'), DEEPSEEK_API_KEY: has('DEEPSEEK_API_KEY'), QWEN_API_KEY: has('QWEN_API_KEY'), KIMI_API_KEY: has('KIMI_API_KEY'), GLM_API_KEY: has('GLM_API_KEY') },
      ia_24h: prov, evenements: events,
      non_disponible: ['historique des déploiements Netlify (nécessite un jeton API Netlify)', 'disponibilité du site depuis l’extérieur (nécessite un moniteur externe)'] };
  },
  async 'ai.ask'(c, b) { return aiAsk(c, b.prompt); },
  async 'ai.confirm'(c, b) { return aiConfirm(c, b.id, +b.index); },
  async 'ai.cancel'(c, b) { if (!isUuid(b.id)) throw bad('Identifiant invalide'); await c.sb.patch(`kw2_ai_actions?id=eq.${b.id}&status=eq.propose`, { status: 'annule' }); await audit(c, 'ai.cancel', 'ai_action', b.id); return { ok: true }; },
  async 'ai.history'(c) { return { actions: await c.sb.get('kw2_ai_actions?select=*&order=created_at.desc&limit=50') }; },
  async 'inventory.list'(c, b) {
    // Lecture réelle des modules historiques KWANGU. Accès Super Admin uniquement.
    // Colonnes explicites : aucun document privé ni contenu de messagerie n'est exposé ici.
    const modules = {
      annonces: ['props', 'id,owner,st,data'],
      demandes: ['reqs', 'id,owner,st,data'],
      visites: ['visits', 'id,owner,host,prop,slot,st,data'],
      marketplace: ['market', 'id,owner,sector,st,data'],
      partenaires: ['partners', 'id,owner,st,data'],
      verifications: ['verifications', 'id,owner,kind,prop,st,data,ts'],
      devis: ['quotes', 'id,owner,provider,item,st,data,ts'],
      agences: ['agencies', 'id,owner,st,data,ts'],
      mandats: ['mandates', 'id,owner,agency,prop,st,data,ts'],
      paiements: ['pays', 'id,owner,st,data']
    };
    const key = str(b.module, 30), cfg = modules[key];
    if (!cfg) throw bad('Module inconnu.');
    const page = Math.max(0, Math.min(500, Number(b.page) | 0)), limit = 50;
    const rows = await c.sb.get(`${cfg[0]}?select=${cfg[1]}&order=id.desc&limit=${limit}&offset=${page * limit}`);
    await audit(c, 'inventory.list', key, null, 'ok', null, { page, rows: rows.length });
    return { module: key, table: cfg[0], page, limit, rows, note: 'Données lues depuis la table existante de KWANGU. Les actions de modification restent dans le Super Admin historique jusqu’à validation des règles métier.' };
  },
  async 'export.csv'(c, b) {
    const kind = b.kind, need = EXPORT_PERM[kind]; if (!need) throw bad('Type d’export inconnu');
    if (!c.admin.perms.includes(need) && c.admin.role !== 'super') throw new HttpError(403, 'FORBIDDEN', 'Permission manquante');
    const cfg = { users: ['pub_profiles?select=id,name,role,s,vf,zone,created_at&order=created_at.desc&limit=20000', ['id', 'name', 'role', 's', 'vf', 'zone', 'created_at']],
      reports: ['kw2_reports?select=*&order=created_at.desc&limit=20000', ['id', 'category', 'status', 'target_user', 'target_listing', 'reason', 'decision_reason', 'created_at']],
      audit: ['kw2_audit?select=*&order=id.desc&limit=20000', ['id', 'at', 'actor', 'action', 'object_type', 'object_id', 'result', 'reason']],
      sanctions: ['kw2_sanctions?select=*&order=created_at.desc&limit=20000', ['id', 'user_id', 'kind', 'reason', 'actor', 'created_at']] }[kind];
    const rows = await c.sb.get(cfg[0]); await audit(c, 'export.csv', 'export', kind, 'ok', null, { lignes: rows.length });
    return { __csv: toCsv(rows, cfg[1]), name: `kwangu-${kind}-${new Date().toISOString().slice(0, 10)}.csv` };
  },
};

export function canDo(admin, action) {
  const need = ACTION_PERM[action]; if (need === undefined) return false;
  if (admin.role === 'super') return true;
  if (need === null) return true; if (need === 'super') return false;
  return (admin.perms || []).includes(need);
}

// ---------- routeur ----------
export async function handle(req, env = process.env, fetchFn = fetch) {
  try {
    const segs = new URL(req.url).pathname.split('/').filter(Boolean); const i = Math.max(segs.lastIndexOf('kw2'), segs.lastIndexOf('kw2-api'));
    const rest = segs.slice(i + 1);
    const ip = (req.headers.get('x-nf-client-connection-ip') || req.headers.get('x-forwarded-for') || 'ip').split(',')[0];
    if (rest[0] === 'public') return await publicRoute(req, rest.slice(1), env, fetchFn, ip);
    if (req.method !== 'POST') throw new HttpError(405, 'METHOD', 'POST requis');
    const action = rest.join('.') ; if (!(action in ACTION_PERM)) throw new HttpError(404, 'UNKNOWN_ACTION', 'Action inconnue');
    const auth = req.headers.get('authorization') || ''; const token = /^Bearer (.+)$/i.exec(auth)?.[1]; if (!token) throw new HttpError(401, 'LOGIN', 'Connexion requise');
    const sb = makeSb(env, fetchFn); const u = await sb.user(token); if (!u || !isUuid(u.id)) throw new HttpError(401, 'LOGIN', 'Session invalide');
    rateLimit(u.id);
    const [admin] = await sb.get(`kw2_admins?user_id=eq.${u.id}&active=eq.true&select=*`);
    if (!admin) throw new HttpError(403, 'FORBIDDEN', 'Accès réservé à l’administration.');
    if (env.KW2_REQUIRE_AAL2 === '1' && action !== 'me' && jwtClaims(token).aal !== 'aal2') throw new HttpError(403, 'MFA_REQUIRED', 'Double authentification requise.');
    if (!canDo(admin, action) && !(action === 'export.csv')) throw new HttpError(403, 'FORBIDDEN', 'Permission insuffisante pour cette action.');
    let body = {}; try { body = await req.json(); } catch { /* corps vide */ }
    const c = { sb, actor: u.id, admin, env, fetch: fetchFn };
    const out = await ACTIONS[action](c, body && typeof body === 'object' ? body : {});
    if (out && out.__csv) return new Response(out.__csv, { status: 200, headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': `attachment; filename="${out.name}"`, 'cache-control': 'no-store' } });
    return J(200, { ok: true, ...out });
  } catch (e) {
    if (e instanceof HttpError) return J(e.status, { ok: false, code: e.code, error: e.message });
    return J(500, { ok: false, code: 'SERVER', error: 'Erreur serveur.' });
  }
}

async function publicRoute(req, rest, env, fetchFn, ip) {
  const sb = makeSb(env, fetchFn);
  if (rest[0] === 'cms' && rest[1] && req.method === 'GET') {
    rateLimit('pub:' + ip, 120); const slug = rest[1];
    if (!/^[a-z0-9][a-z0-9-]{0,60}$/.test(slug)) throw new HttpError(404, 'NOT_FOUND', 'Page introuvable');
    const [p] = await sb.get(`kw2_cms_pages?slug=eq.${slug}&status=eq.publie&deleted_at=is.null&select=title,published`);
    if (!p || !p.published) throw new HttpError(404, 'NOT_FOUND', 'Page introuvable');
    return J(200, { ok: true, title: p.title, content: sanitizeBlocks(p.published) }, { 'cache-control': 'public, max-age=60' });
  }
  if (rest[0] === 'log' && req.method === 'POST') {
    rateLimit('log:' + ip, 20); let b = {}; try { b = await req.json(); } catch { /* ignore */ }
    await sb.insert('kw2_events', { level: 'error', source: 'navigateur', message: str(b.message, 300) || '(vide)', meta: { page: str(b.page, 200), ua: str(req.headers.get('user-agent'), 150) } }); return J(200, { ok: true });
  }
  throw new HttpError(404, 'NOT_FOUND', 'Route inconnue');
}
