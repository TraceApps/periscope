// Where an SSH card's last terminal screen is kept: in this browser, as the
// app keeps its own, and per person, so a host shared with everyone never
// shows one person's screen to the next on the same browser. Signing out
// forgets them all.
import { server } from './server.svelte.js';

const PREFIX = 'periscope-term-preview:';
const KEY = (id) => `${PREFIX}${server.userId}:${id}`;

export function savePreview(id, text) {
  if (server.userId == null) return;
  try { localStorage.setItem(KEY(id), text); } catch { /* private window */ }
}

export function loadPreview(id) {
  if (server.userId == null) return null;
  try { return localStorage.getItem(KEY(id)); } catch { return null; }
}

export function clearPreviews() {
  try {
    for (const k of Object.keys(localStorage)) if (k.startsWith(PREFIX)) localStorage.removeItem(k);
  } catch { /* private window */ }
}
