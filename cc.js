/* KWANGU Control Center — interface. Aucune clé secrète ; chaque action passe par /api/kw2/* (permissions vérifiées côté serveur). */
(function () {
  'use strict';
  var CFG = window.KWANGU_CONFIG || {}, SB = window.supabase && CFG.url && CFG.key ? window.supabase.createClient(CFG.url, CFG.key) : null;
  var app = document.getElementById('app'), ME = null, TAB = 'dashboard', main;
  function h(tag, attrs, kids) {
    var e = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) { if (k === 'class') e.className = attrs[k]; else if (k.slice(0, 2) === 'on') e.addEventListener(k.slice(2), attrs[k]); else if (attrs[k] != null && attrs[k] !== false) e.setAttribute(k, attrs[k]); });
    [].concat(kids == null ? [] : kids).forEach(function (c) { e.appendChild(typeof c === 'string' || typeof c === 'number' ? document.createTextNode(String(c)) : c); });
    return e;
  }
  function toast(m, err) { var t = h('div', { class: 'toast' + (err ? ' err' : ''), role: 'status' }, m); document.body.appendChild(t); setTimeout(function () { t.remove(); }, 4200); }
  function token() { return SB.auth.getSession().then(function (r) { return r.data.session && r.data.session.access_token; }); }
  function api(action, body, raw) {
    return token().then(function (t) {
      return fetch('/api/kw2/' + action, { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + t }, body: JSON.stringify(body || {}) });
    }).then(function (r) {
      if (raw && r.ok) return r.blob().then(function (b) { return { blob: b, name: (/filename="([^"]+)"/.exec(r.headers.get('content-disposition') || '') || [])[1] || 'export.csv' }; });
      return r.json().catch(function () { return { ok: false, error: 'Fonctions serveur non déployées (HTTP ' + r.status + ')' }; }).then(function (j) { if (!j.ok) { var e = new Error(j.error || 'Erreur'); e.code = j.code; throw e; } return j; });
    });
  }
  function run(p, okMsg) { return p.then(function (x) { if (okMsg) toast(okMsg); return x; }, function (e) { toast(e.message, true); throw e; }); }
  function ask(label, min) { var v = window.prompt(label); if (v == null) return null; if (min && v.trim().length < min) { toast('Motif obligatoire (' + min + ' caractères minimum).', true); return null; } return v.trim(); }
  function fmt(d) { return d ? new Date(d).toLocaleString('fr-FR') : ''; }
  function table(cols, rows) {
    return h('div', { class: 'tw' }, h('table', {}, [h('thead', {}, h('tr', {}, cols.map(function (c) { return h('th', {}, c[0]); }))), h('tbody', {}, rows.map(function (r) { return h('tr', {}, cols.map(function (c) { var v = c[1](r); return h('td', {}, v == null ? '' : v); })); }))]));
  }

  var TABS = [['dashboard', 'Tableau de bord', null], ['inventory', 'Modules KWANGU', 'inventory.list'], ['users', 'Utilisateurs', 'users.list'], ['reports', 'Signalements', 'reports.list'], ['cms', 'Pages du site', 'cms.list'], ['notifs', 'Notifications', 'notif.list'], ['trash', 'Corbeille', 'trash.list'], ['admins', 'Administrateurs', 'admins.list'], ['audit', 'Journal', 'audit.list'], ['monitor', 'Technique', 'monitor.status'], ['ai', 'Copilote IA', 'ai.ask'], ['exports', 'Exports', 'export.csv']];
  var VIEWS = {};

  function shell() {
    app.textContent = '';
    app.appendChild(h('div', { class: 'top' }, [h('b', {}, 'KWANGU Control Center'), h('span', { class: 'meta', style: 'color:#cbd5e1' }, 'Rôle : ' + ME.role), h('span', { class: 'sp' }), h('a', { href: '/super-admin', style: 'color:#fff' }, '← Super Admin actuel'), h('button', { class: 'bt alt', onclick: function () { SB.auth.signOut().then(function () { location.reload(); }); } }, 'Déconnexion')]));
    var tabs = h('nav', { class: 'tabs', 'aria-label': 'Modules' });
    TABS.forEach(function (t) { if (t[0] !== 'dashboard' && ME.actions.indexOf(t[2]) < 0) return; tabs.appendChild(h('button', { 'aria-current': String(t[0] === TAB), onclick: function () { TAB = t[0]; shell(); show(); } }, t[1])); });
    app.appendChild(tabs); main = h('main'); app.appendChild(main);
  }
  function show() { main.textContent = ''; var v = VIEWS[TAB]; if (!ME.actions.includes('dashboard') && TAB === 'dashboard') return main.appendChild(h('p', {}, 'Choisissez un module.')); v(main).catch(function () {}); }

  VIEWS.dashboard = function (m) {
    return run(api('dashboard')).then(function (d) {
      var k = function (n, l) { return h('div', { class: 'card kpi' }, [h('b', {}, n == null ? '—' : n), h('span', {}, l)]); };
      m.appendChild(h('h1', {}, 'Tableau de bord'));
      m.appendChild(h('div', { class: 'grid' }, [k(d.utilisateurs.total, 'Utilisateurs'), k(d.utilisateurs.non_actifs, 'Comptes suspendus/bloqués'), k(d.signalements.ouverts, 'Signalements ouverts'), k(d.signalements.nouveaux, 'Nouveaux signalements'), k(d.sanctions_7j, 'Sanctions (7 jours)'), k(d.pages_publiees, 'Pages publiées'), k(d.notifications_envoyees, 'Notifications envoyées')]));
      m.appendChild(h('h2', {}, 'Utilisateurs par rôle')); m.appendChild(table([['Rôle', function (r) { return r[0]; }], ['Nombre', function (r) { return r[1]; }]], Object.entries(d.utilisateurs.par_role)));
      m.appendChild(h('h2', {}, 'Activité des modules KWANGU')); m.appendChild(h('div',{class:'grid'},Object.entries(d.modules || {}).map(function(x){return k(x[1],x[0]);})));
      m.appendChild(h('p', { class: 'meta' }, 'Source : ' + d.source + ' + tables métier existantes — collecté le ' + fmt(d.collecte)));
      m.appendChild(h('div', { class: 'note' }, ['Limites des indicateurs : ', d.non_disponible.join(' ; ')]));
    });
  };

  VIEWS.inventory = function (m) {
    var choices = [['annonces','Annonces immobilières'],['demandes','Demandes de logement'],['visites','Visites'],['marketplace','Marketplace (auto, construction, équipements, services)'],['partenaires','KWANGU PARTNERS'],['verifications','Vérifications'],['devis','Demandes de devis'],['agences','Agences'],['mandats','Mandats'],['paiements','Paiements']];
    var sel = h('select', {}, choices.map(function (x) { return h('option', { value: x[0] }, x[1]); })), out = h('div'), info = h('p', { class: 'note' }, 'Chargement des données réelles…'), page = 0;
    function load() {
      out.textContent = ''; info.textContent = 'Chargement…';
      return run(api('inventory.list', { module: sel.value, page: page })).then(function (d) {
        info.textContent = d.note + ' · Table : ' + d.table + ' · Page ' + (page + 1) + ' · ' + d.rows.length + ' enregistrement(s).';
        var rows = d.rows.map(function (r) { var data = r.data && typeof r.data === 'object' ? r.data : {}; return { id:r.id, owner:r.owner || '—', status:r.st || '—', date:r.ts || r.slot || '—', title:data.t || data.title || data.name || data.label || data.item || r.item || r.prop || '—', sector:r.sector || data.sec || '—', raw:r }; });
        out.appendChild(table([['Identifiant',function(r){return String(r.id).slice(0,18)}],['Titre / objet',function(r){return r.title}],['Propriétaire',function(r){return r.owner}],['Statut',function(r){return r.status}],['Secteur',function(r){return r.sector}],['Date / créneau',function(r){return fmt(r.date==='—'?null:r.date)}],['Données',function(r){return h('details',{},[h('summary',{},'Voir'),h('pre',{style:'white-space:pre-wrap;max-width:460px;overflow:auto;font-size:11px'},JSON.stringify(r.raw.data || r.raw,null,2))])}]], rows));
      });
    }
    m.appendChild(h('h1', {}, 'Modules KWANGU — données réelles'));
    m.appendChild(h('div', { class: 'row' }, [sel, h('button',{class:'bt',onclick:function(){page=0;load();}},'Afficher'), h('button',{class:'bt alt',onclick:function(){if(page>0){page--;load();}}},'Précédent'), h('button',{class:'bt alt',onclick:function(){page++;load();}},'Suivant')]));
    m.appendChild(info); m.appendChild(out);
    m.appendChild(h('p',{class:'note'},'Ce premier raccordement est volontairement en lecture seule : les modifications de statut, suppressions et remboursements doivent respecter les règles déjà appliquées dans chaque module. Utilisez « Super Admin actuel » pour les actions métier existantes.'));
    return load();
  };

  VIEWS.users = function (m) {
    var q = h('input', { placeholder: 'Rechercher un nom', 'aria-label': 'Recherche' }), st = h('select', {}, [['', 'Tous statuts'], ['actif', 'actif'], ['suspendu', 'suspendu'], ['bloqué', 'bloqué']].map(function (o) { return h('option', { value: o[0] }, o[1]); })), out = h('div'), det = h('div');
    function load() {
      return run(api('users.list', { q: q.value, status: st.value })).then(function (d) {
        out.textContent = ''; out.appendChild(table([['Nom', function (u) { return u.name; }], ['Rôle', function (u) { return u.role; }], ['Statut', function (u) { return h('span', { class: 'tag ' + (u.s === 'actif' ? 'ok' : 'bad') }, u.s); }], ['Vérifié', function (u) { return u.vf ? 'oui' : 'non'; }], ['Signalements', function (u) { return u.signalements; }], ['Inscrit', function (u) { return fmt(u.created_at); }], ['', function (u) { return h('button', { class: 'bt alt', onclick: function () { open(u.id); } }, 'Fiche'); }]], d.users));
      });
    }
    function open(id) {
      run(api('users.get', { id: id })).then(function (d) {
        det.textContent = ''; var u = d.user; det.appendChild(h('div', { class: 'card' }, [h('h2', {}, u.name + ' — ' + u.s), h('p', { class: 'meta' }, 'ID ' + u.id + ' · rôle ' + u.role + ' · zone ' + (u.zone || '—')),
          h('div', { class: 'row' }, [['avertissement', 'Avertir'], ['suspension', 'Suspendre'], ['blocage', 'Bloquer'], ['reactivation', 'Réactiver']].map(function (k) { return h('button', { class: 'bt ' + (k[0] === 'reactivation' ? '' : 'red'), onclick: function () { var r = ask('Motif obligatoire pour « ' + k[1] + ' » :', 5); if (r && confirm(k[1] + ' ce compte ?')) run(api('users.sanction', { user_id: id, kind: k[0], reason: r }), 'Sanction enregistrée').then(function (x) { if (x.statut_applique === false) toast('Sanction enregistrée mais le statut du profil n’a pas pu être modifié : vérifiez la table pub_profiles.', true); open(id); load(); }); } }, k[1]); })),
          h('h2', {}, 'Sanctions'), table([['Date', function (s) { return fmt(s.created_at); }], ['Type', function (s) { return s.kind; }], ['Motif', function (s) { return s.reason; }]], d.sanctions),
          h('h2', {}, 'Signalements reçus'), table([['Date', function (s) { return fmt(s.created_at); }], ['Catégorie', function (s) { return s.category; }], ['Statut', function (s) { return s.status; }]], d.reports),
          h('h2', {}, 'Historique des actions'), table([['Date', function (s) { return fmt(s.at); }], ['Action', function (s) { return s.action; }], ['Motif', function (s) { return s.reason; }]], d.historique)])); det.scrollIntoView({ behavior: 'smooth' });
      });
    }
    m.appendChild(h('h1', {}, 'Utilisateurs')); m.appendChild(h('div', { class: 'row' }, [q, st, h('button', { class: 'bt', onclick: load }, 'Filtrer')])); m.appendChild(out); m.appendChild(det);
    m.appendChild(h('p', { class: 'note' }, 'Liste issue de la table pub_profiles. Colonnes téléphone/e-mail/documents/nombre d’annonces : non affichées tant que le schéma des profils privés n’est pas relié.'));
    return load();
  };

  var CATS = { faux_compte: 'Faux compte', faux_proprietaire: 'Faux propriétaire', faux_agent: 'Faux agent', fausse_agence: 'Fausse agence', fausse_annonce: 'Fausse annonce', fraude_financiere: 'Fraude financière', faux_documents: 'Faux documents', numero_suspect: 'Numéro suspect', annonce_dupliquee: 'Annonce dupliquée', harcelement: 'Harcèlement', usurpation: 'Usurpation d’identité', autre: 'Autre' };
  VIEWS.reports = function (m) {
    var st = h('select', {}, [['', 'Tous'], ['nouveau', 'nouveau'], ['examen', 'en examen'], ['info_demandee', 'info demandée'], ['accepte', 'accepté'], ['rejete', 'rejeté'], ['clos', 'clos']].map(function (o) { return h('option', { value: o[0] }, o[1]); })), out = h('div'), det = h('div');
    function act(id, status, label, needReason) { return h('button', { class: 'bt alt', onclick: function () { var r = needReason ? ask('Justification obligatoire (' + label + ') :', 5) : ask('Note (facultatif) :'); if (needReason && !r) return; run(api('reports.update', { id: id, status: status, decision_reason: r || '' }), 'Mis à jour').then(function () { load(); open(id); }); } }, label); }
    function open(id) { run(api('reports.get', { id: id })).then(function (d) { var r = d.report; det.textContent = ''; det.appendChild(h('div', { class: 'card' }, [h('h2', {}, (CATS[r.category] || r.category) + ' — ' + r.status), h('p', {}, r.reason), h('p', { class: 'meta' }, (r.description || '') + ' · Compte : ' + (r.target_user || '—') + ' · Annonce : ' + (r.target_listing || '—') + ' · Signalements similaires sur ce compte : ' + (d.signalements_similaires == null ? '—' : d.signalements_similaires)), h('div', { class: 'row' }, [act(id, 'examen', 'Examiner'), act(id, 'info_demandee', 'Demander des infos'), act(id, 'accepte', 'Accepter', 1), act(id, 'rejete', 'Rejeter', 1), act(id, 'clos', 'Clôturer')]), h('h2', {}, 'Historique'), table([['Date', function (e) { return fmt(e.at); }], ['Action', function (e) { return e.action; }], ['Note', function (e) { return e.note; }]], d.events)])); }); }
    function load() { return run(api('reports.list', { status: st.value })).then(function (d) { out.textContent = ''; out.appendChild(table([['Date', function (r) { return fmt(r.created_at); }], ['Catégorie', function (r) { return CATS[r.category] || r.category; }], ['Motif', function (r) { return r.reason; }], ['Statut', function (r) { return h('span', { class: 'tag' }, r.status); }], ['', function (r) { return h('button', { class: 'bt alt', onclick: function () { open(r.id); } }, 'Ouvrir'); }]], d.reports)); }); }
    m.appendChild(h('h1', {}, 'Signalements & modération')); m.appendChild(h('div', { class: 'row' }, [st, h('button', { class: 'bt', onclick: load }, 'Filtrer')])); m.appendChild(out); m.appendChild(det);
    m.appendChild(h('p', { class: 'note' }, 'Les rapprochements (numéros répétés, comptes multiples) sont des indices à examiner, jamais des preuves automatiques.'));
    return load();
  };

  var BT = { heading: ['text', 'level'], text: ['text'], button: ['label', 'href'], image: ['src', 'alt'], video: ['src'], banner: ['title', 'text', 'image', 'href', 'label'], list: ['items'], faq: ['items'] };
  VIEWS.cms = function (m) {
    var list = h('div'), ed = h('div');
    function blockUi(b, blocks, redraw) {
      var box = h('div', { class: 'blk' }, [h('div', { class: 'row' }, [h('b', {}, b.type), h('label', {}, [h('input', { type: 'checkbox', checked: b.hidden ? 'checked' : null, onchange: function (e) { b.hidden = e.target.checked; } }), ' masquée']), h('button', { class: 'bt alt', onclick: function () { var i = blocks.indexOf(b); if (i > 0) { blocks.splice(i, 1); blocks.splice(i - 1, 0, b); redraw(); } } }, '↑'), h('button', { class: 'bt alt', onclick: function () { var i = blocks.indexOf(b); if (i < blocks.length - 1) { blocks.splice(i, 1); blocks.splice(i + 1, 0, b); redraw(); } } }, '↓'), h('button', { class: 'bt alt', onclick: function () { blocks.splice(blocks.indexOf(b), 1); redraw(); } }, 'Supprimer')])]);
      BT[b.type].forEach(function (f) {
        var isArr = f === 'items', big = f === 'text' || isArr, v = isArr ? (b.items || []).map(function (i) { return typeof i === 'string' ? i : i.q + ' || ' + i.a; }).join('\n') : (b[f] == null ? '' : b[f]);
        var inp = big ? h('textarea', { 'aria-label': f }) : h('input', { 'aria-label': f, placeholder: f, style: 'width:100%' }); inp.value = v;
        inp.addEventListener('input', function () { if (isArr) b.items = inp.value.split('\n').filter(Boolean).map(function (l) { if (b.type === 'faq') { var p = l.split('||'); return { q: (p[0] || '').trim(), a: (p[1] || '').trim() }; } return l; }); else b[f] = f === 'level' ? +inp.value : inp.value; });
        box.appendChild(h('label', {}, [h('span', { class: 'meta' }, f + (isArr && b.type === 'faq' ? ' (une par ligne : question || réponse)' : isArr ? ' (un par ligne)' : '')), inp]));
      });
      return box;
    }
    function edit(slug) {
      (slug ? run(api('cms.get', { slug: slug })) : Promise.resolve({ page: { slug: '', title: '', draft: { blocks: [] }, status: 'brouillon' } })).then(function (d) {
        var p = d.page, blocks = (p.draft && p.draft.blocks) || [], sl = h('input', { value: p.slug, placeholder: 'identifiant (ex: faq)', disabled: p.slug ? 'disabled' : null }), ti = h('input', { value: p.title, placeholder: 'Titre', style: 'min-width:260px' }), bl = h('div'), pv = h('div', { class: 'card' });
        function redraw() { bl.textContent = ''; blocks.forEach(function (b) { bl.appendChild(blockUi(b, blocks, redraw)); }); pv.textContent = ''; window.KWCMS.render({ blocks: blocks }, pv); }
        function save(thenPublish) { return run(api('cms.save', { slug: sl.value, title: ti.value, content: { blocks: blocks } }), 'Brouillon enregistré').then(function () { return thenPublish ? run(api('cms.publish', { slug: sl.value }), 'Publié sur le site : /p/' + sl.value) : null; }).then(function () { loadList(); }); }
        var add = h('select', { 'aria-label': 'Ajouter une section' }, [h('option', { value: '' }, '+ Ajouter une section')].concat(Object.keys(BT).map(function (t) { return h('option', { value: t }, t); }))); add.addEventListener('change', function () { if (add.value) { blocks.push({ id: 'b' + Date.now(), type: add.value, hidden: false, level: 2, items: [] }); add.value = ''; redraw(); } });
        ed.textContent = ''; ed.appendChild(h('div', { class: 'card' }, [h('h2', {}, p.slug ? 'Modifier /p/' + p.slug : 'Nouvelle page'), h('div', { class: 'row' }, [sl, ti]), bl, h('div', { class: 'row' }, [add]),
          h('div', { class: 'row' }, [h('button', { class: 'bt alt', onclick: function () { save(false); } }, 'Enregistrer le brouillon'), h('button', { class: 'bt gold', onclick: function () { if (confirm('Publier cette page sur le site ?')) save(true); } }, 'Publier'),
            h('input', { type: 'datetime-local', id: 'sch', 'aria-label': 'Publication programmée' }), h('button', { class: 'bt alt', onclick: function () { var v = document.getElementById('sch').value; if (!v) return toast('Choisissez une date.', true); save(false).then(function () { return run(api('cms.schedule', { slug: sl.value, at: new Date(v).toISOString() }), 'Publication programmée'); }); } }, 'Programmer'),
            p.slug ? h('button', { class: 'bt alt', onclick: function () { versions(p.slug); } }, 'Versions') : null, p.slug ? h('button', { class: 'bt red', onclick: function () { var r = ask('Motif de mise à la corbeille :', 5); if (r) run(api('cms.delete', { slug: p.slug, reason: r }), 'Page mise à la corbeille').then(function () { ed.textContent = ''; loadList(); }); } }, 'Corbeille') : null]),
          h('h2', {}, 'Aperçu (brouillon)'), pv])); redraw();
      });
    }
    function versions(slug) { run(api('cms.versions', { slug: slug })).then(function (d) { var c = h('div', { class: 'card' }, [h('h2', {}, 'Historique des versions'), table([['#', function (v) { return v.id; }], ['Date', function (v) { return fmt(v.at); }], ['Type', function (v) { return v.kind; }], ['', function (v) { return h('button', { class: 'bt alt', onclick: function () { if (confirm('Restaurer cette version dans le brouillon ?')) run(api('cms.restore', { version: v.id }), 'Version restaurée (brouillon)').then(function () { edit(slug); }); } }, 'Restaurer'); }]], d.versions)]); ed.appendChild(c); c.scrollIntoView({ behavior: 'smooth' }); }); }
    function loadList() { return run(api('cms.list')).then(function (d) { list.textContent = ''; list.appendChild(table([['Page', function (p) { return p.slug; }], ['Titre', function (p) { return p.title; }], ['Statut', function (p) { return h('span', { class: 'tag ' + (p.status === 'publie' ? 'ok' : '') }, p.status + (p.scheduled_at ? ' · programmée ' + fmt(p.scheduled_at) : '')); }], ['', function (p) { return h('span', { class: 'row' }, [h('button', { class: 'bt alt', onclick: function () { edit(p.slug); } }, 'Modifier'), p.status === 'publie' ? h('a', { href: '/p/' + p.slug, target: '_blank', rel: 'noopener' }, 'Voir') : null]); }]], d.pages)); }); }
    m.appendChild(h('h1', {}, 'Pages du site (CMS)')); m.appendChild(h('div', { class: 'row' }, [h('button', { class: 'bt', onclick: function () { edit(null); } }, '+ Nouvelle page')])); m.appendChild(list); m.appendChild(ed);
    m.appendChild(h('p', { class: 'note' }, 'Contenu structuré sécurisé (sections typées, aucun HTML libre). Les pages publiées sont servies sur /p/<identifiant>. La modification des pages internes de l’application (accueil, annonces…) demande de relier le rendu de l’application à ce CMS : non fait à ce stade.'));
    return loadList();
  };

  VIEWS.notifs = function (m) {
    var aud = h('select', {}, [['all', 'Tous les utilisateurs actifs'], ['role', 'Un rôle'], ['user', 'Un utilisateur (ID)']].map(function (o) { return h('option', { value: o[0] }, o[1]); })), val = h('input', { placeholder: 'rôle ou ID utilisateur' }), ti = h('input', { placeholder: 'Titre', style: 'min-width:240px' }), bo = h('textarea', { placeholder: 'Message' }), sc = h('input', { type: 'datetime-local', 'aria-label': 'Programmer' }), out = h('div');
    function load() { return run(api('notif.list')).then(function (d) { out.textContent = ''; out.appendChild(h('h2', {}, 'Envois')); out.appendChild(table([['Date', function (o) { return fmt(o.created_at); }], ['Titre', function (o) { return o.title; }], ['Audience', function (o) { return JSON.stringify(o.audience); }], ['Statut', function (o) { return h('span', { class: 'tag ' + (o.status === 'erreur' ? 'bad' : o.status === 'envoye' ? 'ok' : '') }, o.status); }], ['Destinataires', function (o) { return o.recipients; }], ['Erreur', function (o) { return o.error; }]], d.envois)); out.appendChild(h('h2', {}, 'Modèles')); out.appendChild(table([['Nom', function (t) { return t.name; }], ['Titre', function (t) { return t.title; }], ['', function (t) { return h('button', { class: 'bt alt', onclick: function () { ti.value = t.title; bo.value = t.body; } }, 'Utiliser'); }]], d.modeles)); }); }
    m.appendChild(h('h1', {}, 'Centre de notifications')); m.appendChild(h('div', { class: 'card' }, [h('div', { class: 'row' }, [aud, val]), h('div', { class: 'row' }, [ti]), bo, h('div', { class: 'row' }, [h('button', { class: 'bt gold', onclick: function () { var a = aud.value === 'all' ? { type: 'all' } : aud.value === 'role' ? { type: 'role', role: val.value } : { type: 'user', id: val.value }; if (!confirm('Envoyer à : ' + JSON.stringify(a) + ' ?')) return; run(api('notif.send', { audience: a, title: ti.value, body: bo.value, scheduled_at: sc.value ? new Date(sc.value).toISOString() : null }), sc.value ? 'Envoi programmé' : 'Envoyé').then(load); } }, 'Envoyer / programmer'), sc, h('button', { class: 'bt alt', onclick: function () { var n = ask('Nom du modèle :', 2); if (n) run(api('notif.template', { name: n, title: ti.value, body: bo.value }), 'Modèle enregistré').then(load); } }, 'Enregistrer comme modèle')])]));
    m.appendChild(h('p', { class: 'note' }, 'Canal actif : notifications dans KWANGU (boîte kw2_inbox). E-mail et SMS : non branchés (fournisseur requis). Audiences secteur/agence : non disponibles sans le schéma de l’application.'));
    m.appendChild(out); return load();
  };

  VIEWS.trash = function (m) {
    m.appendChild(h('h1', {}, 'Corbeille'));
    return run(api('trash.list')).then(function (d) { m.appendChild(table([['Supprimé', function (t) { return fmt(t.deleted_at); }], ['Type', function (t) { return t.entity; }], ['Objet', function (t) { return t.entity_id; }], ['Motif', function (t) { return t.reason; }], ['', function (t) { return h('span', { class: 'row' }, [h('button', { class: 'bt alt', onclick: function () { run(api('trash.restore', { id: t.id }), 'Restauré').then(function () { show(); }); } }, 'Restaurer'), ME.actions.indexOf('trash.purge') >= 0 ? h('button', { class: 'bt red', onclick: function () { var r = ask('Suppression DÉFINITIVE — motif :', 5); if (r && confirm('Irréversible. Confirmer ?')) run(api('trash.purge', { id: t.id, reason: r }), 'Supprimé définitivement').then(function () { show(); }); } }, 'Supprimer définitivement') : null]); }]], d.items)); m.appendChild(h('p', { class: 'note' }, 'Actuellement : pages CMS. Annonces, images et catégories : non reliées (schéma de l’application requis).')); });
  };

  VIEWS.admins = function (m) {
    var uid = h('input', { placeholder: 'ID utilisateur (UUID)', style: 'min-width:300px' }), role = h('select', {}, ['admin', 'moderateur', 'verificateur', 'support', 'finance', 'marketing', 'technique'].map(function (r) { return h('option', { value: r }, r); })), out = h('div');
    function load() { return run(api('admins.list')).then(function (d) { out.textContent = ''; out.appendChild(table([['Utilisateur', function (a) { return a.user_id; }], ['Rôle', function (a) { return a.role; }], ['Permissions', function (a) { return a.perms.join(', '); }], ['Actif', function (a) { return a.active ? 'oui' : 'non'; }], ['', function (a) { return a.role === 'super' ? '' : h('button', { class: 'bt red', onclick: function () { var r = ask('Motif du retrait :', 5); if (r && confirm('Retirer cet administrateur ?')) run(api('admins.remove', { user_id: a.user_id, reason: r }), 'Retiré').then(load); } }, 'Retirer'); }]], d.admins)); }); }
    m.appendChild(h('h1', {}, 'Rôles & permissions')); m.appendChild(h('div', { class: 'row' }, [uid, role, h('button', { class: 'bt gold', onclick: function () { var r = ask('Motif :', 5); if (r && confirm('Donner ce rôle ?')) run(api('admins.set', { user_id: uid.value.trim(), role: role.value, reason: r }), 'Rôle attribué').then(load); } }, 'Attribuer')]));
    m.appendChild(h('p', { class: 'note' }, 'Seul un Super Admin peut créer ou modifier des administrateurs ; personne ne peut modifier ses propres permissions ; le dernier Super Admin est protégé.')); m.appendChild(out); return load();
  };

  VIEWS.audit = function (m) {
    m.appendChild(h('h1', {}, 'Journal d’audit')); var chk = h('span', { class: 'meta' });
    m.appendChild(h('div', { class: 'row' }, [h('button', { class: 'bt alt', onclick: function () { run(api('audit.verify')).then(function (r) { chk.textContent = r.ok ? '✔ Chaîne intacte' : '✖ Altération détectée à l’entrée ' + r.broken_at; }); } }, 'Vérifier l’intégrité'), chk]));
    return run(api('audit.list')).then(function (d) { m.appendChild(table([['Date', function (e) { return fmt(e.at); }], ['Acteur', function (e) { return e.actor || 'système'; }], ['Action', function (e) { return e.action; }], ['Objet', function (e) { return (e.object_type || '') + ' ' + (e.object_id || ''); }], ['Résultat', function (e) { return e.result; }], ['Motif', function (e) { return e.reason; }]], d.events)); });
  };

  VIEWS.monitor = function (m) {
    m.appendChild(h('h1', {}, 'Monitoring technique'));
    return run(api('monitor.status')).then(function (d) {
      m.appendChild(h('div', { class: 'grid' }, Object.keys(d.services).map(function (k) { var s = d.services[k]; return h('div', { class: 'card kpi' }, [h('b', {}, s.ok ? 'OK' : 'PANNE'), h('span', {}, k + ' · ' + s.ms + ' ms')]); })));
      m.appendChild(h('h2', {}, 'Configuration serveur (présence uniquement, jamais les valeurs)')); m.appendChild(table([['Variable', function (r) { return r[0]; }], ['Définie', function (r) { return h('span', { class: 'tag ' + (r[1] ? 'ok' : 'bad') }, r[1] ? 'oui' : 'non'); }]], Object.entries(d.configuration)));
      m.appendChild(h('h2', {}, 'IA — dernières 24 h')); m.appendChild(table([['Fournisseur', function (r) { return r[0]; }], ['Appels', function (r) { return r[1].appels; }], ['Erreurs', function (r) { return r[1].erreurs; }], ['Tokens', function (r) { return r[1].tokens; }]], Object.entries(d.ia_24h)));
      m.appendChild(h('h2', {}, 'Événements & erreurs')); m.appendChild(table([['Date', function (e) { return fmt(e.at); }], ['Niveau', function (e) { return e.level; }], ['Source', function (e) { return e.source; }], ['Message', function (e) { return e.message; }]], d.evenements));
      m.appendChild(h('div', { class: 'note' }, ['Non disponible : ', d.non_disponible.join(' ; ')]));
    });
  };

  VIEWS.ai = function (m) {
    var q = h('textarea', { placeholder: 'Ex. : quels sont les signalements non traités ? Prépare un message pour les utilisateurs.' }), out = h('div');
    function render(a) { out.textContent = ''; out.appendChild(h('div', { class: 'card' }, [h('p', {}, a.answer)].concat((a.proposals || []).map(function (p, i) { return h('div', { class: 'blk' }, [h('b', {}, p.label || p.type), h('pre', { style: 'white-space:pre-wrap;font-size:13px' }, JSON.stringify(p.params, null, 1)), p.done ? h('span', { class: 'tag ok' }, 'exécutée') : h('button', { class: 'bt red', onclick: function () { if (confirm('Exécuter cette action ?\n' + p.type + '\n' + JSON.stringify(p.params))) run(api('ai.confirm', { id: a.id, index: i }), 'Action exécutée et journalisée').then(function () { p.done = true; render(a); }); } }, 'Confirmer et exécuter')]); }), [a.donnees_utilisees ? h('details', {}, [h('summary', {}, 'Données réelles transmises à l’IA'), h('pre', { style: 'white-space:pre-wrap;font-size:12px' }, JSON.stringify(a.donnees_utilisees, null, 1))]) : null]))); }
    m.appendChild(h('h1', {}, 'Copilote IA (Super Admin)')); m.appendChild(q); m.appendChild(h('div', { class: 'row' }, [h('button', { class: 'bt', onclick: function () { out.textContent = 'Analyse…'; run(api('ai.ask', { prompt: q.value })).then(render, function () { out.textContent = ''; }); } }, 'Analyser')]));
    m.appendChild(h('p', { class: 'note' }, 'L’IA ne voit que des données agrégées réelles, ne devine rien, et ne peut jamais exécuter seule : chaque action proposée exige votre confirmation et est inscrite au journal.')); m.appendChild(out); return Promise.resolve();
  };

  VIEWS.exports = function (m) {
    m.appendChild(h('h1', {}, 'Rapports & exports (CSV)'));
    [['users', 'Utilisateurs', 'users'], ['reports', 'Signalements', 'reports'], ['sanctions', 'Sanctions', 'users'], ['audit', 'Journal d’audit', 'log']].forEach(function (k) {
      m.appendChild(h('div', { class: 'row' }, [h('button', { class: 'bt alt', onclick: function () { run(api('export.csv', { kind: k[0] }, true), 'Export prêt').then(function (f) { var a = h('a', { href: URL.createObjectURL(f.blob), download: f.name }); document.body.appendChild(a); a.click(); a.remove(); }); } }, 'Exporter : ' + k[1])]));
    });
    m.appendChild(h('p', { class: 'note' }, 'Export PDF : non implémenté. Rapports annonces/paiements/secteurs : nécessitent le schéma de l’application.')); return Promise.resolve();
  };

  function login() {
    app.textContent = '';
    var em = h('input', { type: 'email', placeholder: 'E-mail', autocomplete: 'username' }), pw = h('input', { type: 'password', placeholder: 'Mot de passe', autocomplete: 'current-password' });
    app.appendChild(h('main', { style: 'max-width:380px' }, [h('h1', {}, 'Control Center'), h('p', { class: 'meta' }, 'Accès réservé à l’administration KWANGU.'), h('div', { class: 'row' }, em), h('div', { class: 'row' }, pw), h('button', { class: 'bt', onclick: function () { SB.auth.signInWithPassword({ email: em.value, password: pw.value }).then(function (r) { if (r.error) toast('Identifiants invalides.', true); else boot(); }); } }, 'Connexion')]));
  }
  function boot() {
    if (!SB) { app.textContent = 'Configuration manquante (config.js).'; return; }
    SB.auth.getSession().then(function (r) {
      if (!r.data.session) return login();
      api('me').then(function (d) { ME = { role: d.role, actions: d.actions }; shell(); show(); }, function (e) { app.textContent = ''; app.appendChild(h('main', {}, [h('h1', {}, 'Accès refusé'), h('p', {}, e.code === 'FORBIDDEN' ? 'Ce compte n’est pas administrateur du Control Center.' : e.message), h('a', { href: '/' }, 'Retour au site')])); });
    });
  }
  window.addEventListener('error', function (e) { try { fetch('/api/kw2/public/log', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ message: e.message, page: location.pathname }) }); } catch (x) { /* ignore */ } });
  boot();
})();
