// Rendu sûr du contenu CMS : uniquement des nœuds DOM + textContent (aucun HTML interprété).
(function () {
  function el(t, c, txt) { const e = document.createElement(t); if (c) e.className = c; if (txt != null) e.textContent = txt; return e; }
  function ok(u, kind) { return kind === 'media' ? /^(\/(?!\/)|https:\/\/[a-z0-9-]+\.supabase\.co\/)/i.test(u) : /^(\/(?!\/)|https:\/\/|#|tel:\+?\d+$)/i.test(u); }
  window.KWCMS = { render(content, root) {
    root.textContent = '';
    ((content && content.blocks) || []).forEach(function (b) {
      if (b.hidden) return; let n = null;
      if (b.type === 'heading') n = el('h' + (b.level || 2), 'cms-h', b.text);
      else if (b.type === 'text') { n = el('div', 'cms-t'); String(b.text || '').split(/\n{2,}/).forEach(function (p) { n.appendChild(el('p', null, p)); }); }
      else if (b.type === 'button' && b.href && ok(b.href)) { n = el('a', 'cms-btn', b.label); n.href = b.href; }
      else if (b.type === 'image' && b.src && ok(b.src, 'media')) { n = el('img', 'cms-img'); n.src = b.src; n.alt = b.alt || ''; n.loading = 'lazy'; }
      else if (b.type === 'video' && b.src && ok(b.src, 'media')) { n = el('video', 'cms-img'); n.src = b.src; n.controls = true; n.preload = 'none'; }
      else if (b.type === 'banner') { n = el('section', 'cms-banner'); if (b.image && ok(b.image, 'media')) n.style.backgroundImage = 'linear-gradient(rgba(11,23,48,.65),rgba(11,23,48,.65)),url("' + b.image.replace(/["()\\]/g, '') + '")'; n.appendChild(el('h2', null, b.title)); if (b.text) n.appendChild(el('p', null, b.text)); if (b.href && ok(b.href)) { const a = el('a', 'cms-btn', b.label || 'En savoir plus'); a.href = b.href; n.appendChild(a); } }
      else if (b.type === 'list') { n = el('ul', 'cms-l'); (b.items || []).forEach(function (i) { n.appendChild(el('li', null, i)); }); }
      else if (b.type === 'faq') { n = el('div', 'cms-faq'); (b.items || []).forEach(function (i) { const d = el('details'); d.appendChild(el('summary', null, i.q)); d.appendChild(el('p', null, i.a)); n.appendChild(d); }); }
      if (n) root.appendChild(n);
    });
  } };
})();
