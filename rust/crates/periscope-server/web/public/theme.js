// The theme before the first frame, so a light (or pure-black) choice never
// flashes dark. A file, not an inline script: the server's Content Security
// Policy (script-src 'self') blocks inline ones. Mirrors
// src/lib/appearance.svelte.js apply(); that module then adds the accent and
// the matching bar color.
(function () {
  try {
    var a = JSON.parse(localStorage.getItem('periscope-appearance') || '{}');
    var t = a.theme === 'light' || a.theme === 'dark' ? a.theme
      : (typeof matchMedia === 'function' && matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark');
    var r = document.documentElement;
    r.dataset.theme = t;
    if (t === 'dark' && a.black) r.setAttribute('data-black', '');
    if (a.compact) r.setAttribute('data-compact', '');
    if (a.calm) r.setAttribute('data-calm', '');
    if (a.scale && a.scale !== 1) { r.style.zoom = String(a.scale); r.style.setProperty('--zoom', String(a.scale)); }
    var m = document.querySelector('meta[name="color-scheme"]');
    if (m) m.setAttribute('content', t);
  } catch (e) {}
})();
