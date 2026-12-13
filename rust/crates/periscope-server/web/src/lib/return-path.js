// Where a browser goes back to once signed in: an invite opened signed out
// sends it to "/?next=/connect/7?invite=...". A page on this server only,
// never another site; the server's auth.rs local_path is the same
// (design/return-path-cases.json).

const KEY = 'periscope-next';

/// [path] if it's a page here to go back to, else null.
export function returnPath(path) {
  if (typeof path !== 'string') return null;
  if (!path.startsWith('/') || path.startsWith('//') || path.length > 1024) return null;
  // eslint-disable-next-line no-control-regex
  if (/[\\\u0000-\u001f\u007f-\u009f]/.test(path)) return null;
  return path;
}

/// The page's ?next=, kept for this tab (it survives a single sign-on that
/// comes back with an error), or what was kept before.
export function pendingReturn(search = location.search, store = globalThis.sessionStorage) {
  const asked = returnPath(new URLSearchParams(search).get('next'));
  try {
    if (asked) store?.setItem(KEY, asked);
    return asked ?? returnPath(store?.getItem(KEY) ?? null);
  } catch {
    return asked;
  }
}

/// Signed in: where to go now (once), or null to stay.
export function takeReturn(store = globalThis.sessionStorage) {
  try {
    const back = returnPath(store?.getItem(KEY) ?? null);
    store?.removeItem(KEY);
    return back;
  } catch {
    return null;
  }
}
