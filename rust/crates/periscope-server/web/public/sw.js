// The web console installed as an app: it opens quickly, and says plainly
// when the server can't be reached instead of the browser's error page.
// Nothing from the server's API, sessions or remote screens is ever kept:
// pages always come from the server (so a redeploy shows at once), and only
// the console's own built files, fonts and icons are kept on the device.
const CACHE = 'periscope-v1';
// Built files carry a hash in their names: once kept, they never change. The
// oldest go when more than this many are kept (one release's worth or two).
const MOST = 80;

// The offline page's icon, kept from the start: the browser fetches the
// manifest's icons itself, past this worker.
const ICON = '/icons/icon-192.png';

self.addEventListener('install', (e) => {
  self.skipWaiting();
  e.waitUntil(caches.open(CACHE).then((cache) => cache.add(ICON)).catch(() => {}));
});
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (req.mode === 'navigate') {
    // Downloads (backups, agent builds) go straight to the server.
    if (url.pathname.startsWith('/api/') || url.pathname.startsWith('/downloads/')) return;
    e.respondWith(fetch(req).catch(() => offline(url)));
    return;
  }
  if (url.pathname.startsWith('/assets/')) {
    e.respondWith(kept(req, true));
  } else if (url.pathname.startsWith('/fonts/') || url.pathname.startsWith('/icons/') || url.pathname === '/favicon.ico') {
    e.respondWith(kept(req, false));
  }
  // Everything else (the API, sessions, files) goes to the server as it is.
});

/** From the device when it's there ([fixed]: it never changes), else from
 *  the server, kept for next time. Fonts and icons are looked at again
 *  behind the kept copy. */
async function kept(req, fixed) {
  const cache = await caches.open(CACHE);
  const have = await cache.match(req);
  if (have && fixed) return have;
  const fresh = fetch(req).then(async (res) => {
    // Not the console's page, which the server sends for a file it doesn't
    // have (a built file from another release, say).
    if (res.ok && !(res.headers.get('Content-Type') || '').startsWith('text/html')) {
      await cache.put(req, res.clone());
      const keys = await cache.keys();
      for (const old of keys.slice(0, Math.max(0, keys.length - MOST))) await cache.delete(old);
    }
    return res;
  });
  if (have) {
    fresh.catch(() => {});
    return have;
  }
  return fresh;
}

/** The page for a server that can't be reached: what to check, and Try Again. */
function offline(url) {
  const host = url.host.replace(/[<>&"]/g, '');
  const page = `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark light">
<title>Can't Reach the Server</title>
<style>
  :root { --canvas: #090c11; --surface: #0f141b; --border: #1f2732; --text: #e8edf3; --muted: #9aa6b2; --accent: #45d6c6; --on-accent: #062a26; }
  @media (prefers-color-scheme: light) {
    :root { --canvas: #f5f7fa; --surface: #ffffff; --border: #dde3ea; --text: #0f151d; --muted: #5b6673; --accent: #0b9484; --on-accent: #ffffff; }
  }
  * { box-sizing: border-box; }
  html, body { margin: 0; min-height: 100%; background: var(--canvas); color: var(--text);
    font: 15px/1.5 Inter, system-ui, sans-serif; }
  main { min-height: 100vh; display: grid; place-items: center; padding: 16px; }
  .card { width: 100%; max-width: 420px; background: var(--surface); border: 1px solid var(--border);
    border-radius: 16px; padding: 28px 24px; text-align: center; }
  img { width: 56px; height: 56px; }
  h1 { font-size: 20px; margin: 16px 0 8px; }
  p { color: var(--muted); margin: 0 0 22px; overflow-wrap: anywhere; }
  a { display: inline-block; background: var(--accent); color: var(--on-accent); text-decoration: none;
    font-weight: 600; padding: 10px 22px; border-radius: 10px; }
</style></head>
<body><main><div class="card">
  <img src="/icons/icon-192.png" alt="">
  <h1>Can't Reach the Server</h1>
  <p>Periscope can't reach ${host}. Check that this device is online and that the server is running, then try again.</p>
  <a href="${url.pathname}${url.search}">Try Again</a>
</div></main></body></html>`;
  return new Response(page, { status: 503, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' } });
}
