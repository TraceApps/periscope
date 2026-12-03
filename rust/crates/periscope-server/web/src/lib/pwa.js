// The web console as an installed app (public/manifest.webmanifest and
// public/sw.js): its service worker, and where sessions open.
import { lensAcrossPages } from './lens.svelte.js';
import { sessionWindow } from './session-tabs.js';

/** Starts the service worker, where the browser allows one (a secure page). */
export function register() {
  if (!('serviceWorker' in navigator) || !window.isSecureContext || import.meta.env.DEV) return;
  addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').catch(() => {
      // Not kept as an app here (a private window, say): the console works
      // just the same.
    });
  });
}

/** Installed: opened from the home screen or in its own window. */
export function installed() {
  return matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
}

/** Where a session opens: a new tab or window, except on a phone or tablet
 *  where the console is installed, where a new one would leave the app for
 *  the browser, so it opens in place, full screen. (An iPad with a trackpad
 *  counts: an installed web app there doesn't share the browser's sign-in.) */
export function sessionTarget() {
  return installed() && (matchMedia('(pointer: coarse)').matches || navigator.standalone === true) ? '_self' : '_blank';
}

/** Opens a session at [url] (see sessionTarget). With [device], in that
 *  computer's own tab: a second Connect brings forward the tab already
 *  showing it (a live session there is left as it is), or opens it there
 *  again once its session has ended. */
export function openSession(url, device = null) {
  if (sessionTarget() === '_self') {
    lensAcrossPages();
    location.assign(url);
    return;
  }
  if (device == null) {
    window.open(url, '_blank', 'noopener');
    return;
  }
  const w = window.open('', sessionWindow(device));
  if (!w) return;
  let fresh = true;
  let over = false;
  try {
    fresh = w.location.href === 'about:blank';
    over = !!w.document.querySelector('#ended.done:not([hidden])');
  } catch {
    // Another address (it went elsewhere): opened here afresh.
  }
  if (!fresh && !over) {
    w.focus();
    return;
  }
  try { w.opener = null; } catch {}
  w.location.href = url;
  w.focus();
}
