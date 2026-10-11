// The web console as an installed app (public/manifest.webmanifest and
// public/sw.js): its service worker, and where sessions open.
import { lensAcrossPages } from './lens.svelte.js';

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

/** Opens a session at [url] (see sessionTarget). */
export function openSession(url) {
  if (sessionTarget() === '_self') {
    lensAcrossPages();
    location.assign(url);
  } else window.open(url, '_blank', 'noopener');
}
