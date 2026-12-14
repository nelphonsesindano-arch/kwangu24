(function () {
  var slug = (location.pathname.match(/^\/p\/([a-z0-9-]+)\/?$/) || [])[1], root = document.getElementById('root');
  if (!slug) { root.textContent = 'Page introuvable.'; return; }
  fetch('/api/kw2/public/cms/' + slug).then(function (r) { return r.ok ? r.json() : Promise.reject(); }).then(function (j) {
    document.title = j.title + ' — Kwangu'; root.textContent = ''; var h = document.createElement('h1'); h.textContent = j.title; root.appendChild(h);
    var c = document.createElement('div'); root.appendChild(c); window.KWCMS.render(j.content, c);
  }).catch(function () { root.textContent = 'Page introuvable.'; });
})();
