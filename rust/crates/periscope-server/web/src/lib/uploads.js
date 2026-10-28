// What the web file browser decides before sending, the same as the app:
// names with a path separator refused (lib/core/file_names.dart
// nameHasSeparator, the same cases in both tests), files over the server's
// limit refused before a byte goes, and leaving the page while files are
// on their way asked about first.

// Whether [name] has / or \ in it (a new folder's or a new name's):
// refused with filesNameNoSlash, as the app's.
export const hasSeparator = (name) => /[\\/]/.test(name);

// Whether a file of [size] bytes is over [most] (the server's limit, told
// with each folder; none told, none checked here).
export const overLimit = (size, most) => most != null && most > 0 && size > most;

// Everything with transfers under way, each a function saying whether it
// has one now.
const sources = new Set();

// [going] counts while it's registered; the function returned forgets it.
export function watchTransfers(going) {
  sources.add(going);
  return () => sources.delete(going);
}

export const transfersGoing = () => [...sources].some((going) => going());

// Whether to go on leaving the page: yes with nothing on its way, else as
// [ask] answers [message] (the browser's confirm by default).
export function mayLeave(message, ask = (m) => globalThis.confirm(m)) {
  return !transfersGoing() || ask(message);
}

// Closing or reloading the tab mid-transfer: the browser asks first (its
// own words; a page can't set them), as the viewer does.
if (typeof addEventListener === 'function') {
  addEventListener('beforeunload', (e) => {
    if (transfersGoing()) e.preventDefault();
  });
}
