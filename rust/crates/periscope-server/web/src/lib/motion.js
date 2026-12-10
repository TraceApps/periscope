// Motion the console runs from script (Svelte transitions), on the same
// tokens as its CSS and the app's Tk: the durations and curves come from
// design/tokens.json (motion.g.js), and "less motion" is the browser's
// reduced-motion setting or Settings' Reduce Motion (data-calm), as the
// app's MediaQuery.disableAnimations folds in its own Reduce Motion.
import { tick } from 'svelte';
import { MS, EASE, EXIT } from './motion.g.js';

/** Whether motion is turned down, by the browser or in Settings. */
export function calm() {
  if (typeof document === 'undefined') return false;
  if (document.documentElement.hasAttribute('data-calm')) return true;
  return typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;
}

/** A token's duration in ms (tap, quick, move, reveal, ping), 0 when calm. */
export function ms(name) {
  return calm() ? 0 : MS[name];
}

/** A CSS cubic-bezier(x1, y1, x2, y2) as an easing function (0..1 to 0..1),
 *  the same curve Flutter's Cubic draws. */
export function cubic(x1, y1, x2, y2) {
  const a = (p1, p2) => 1 - 3 * p2 + 3 * p1;
  const b = (p1, p2) => 3 * p2 - 6 * p1;
  const c = (p1) => 3 * p1;
  const at = (t, p1, p2) => ((a(p1, p2) * t + b(p1, p2)) * t + c(p1)) * t;
  const slope = (t, p1, p2) => 3 * a(p1, p2) * t * t + 2 * b(p1, p2) * t + c(p1);
  return (x) => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    // Newton first, then halving where the slope is too flat to trust.
    let t = x;
    for (let i = 0; i < 8; i++) {
      const dx = at(t, x1, x2) - x;
      if (Math.abs(dx) < 1e-6) return at(t, y1, y2);
      const d = slope(t, x1, x2);
      if (Math.abs(d) < 1e-6) break;
      t -= dx / d;
    }
    let lo = 0, hi = 1;
    t = x;
    for (let i = 0; i < 40; i++) {
      const v = at(t, x1, x2);
      if (Math.abs(v - x) < 1e-7) break;
      if (v < x) lo = t; else hi = t;
      t = (lo + hi) / 2;
    }
    return at(t, y1, y2);
  };
}

/** Tk.ease and Tk.exit. */
export const ease = cubic(...EASE);
export const exit = cubic(...EXIT);

/** A cross-fade in, as the app's AnimatedSwitcher (in on Tk.ease). */
export function fadeIn(node, { duration = ms('move') } = {}) {
  return { duration, easing: ease, css: (x) => `opacity: ${x}` };
}

/** Its way out (Tk.exit). */
export function fadeOut(node, { duration = ms('move') } = {}) {
  return { duration, easing: exit, css: (x) => `opacity: ${x}` };
}

/** Which way a page change goes, as the app's routes: between two places
 *  (the sidebar's) a cross-fade, as its FadeIndexedStack; into a page
 *  opened from one, it fades in over it (PsPageTransitionsBuilder); back
 *  out of one, it fades away over the page below. */
export function pageKind(from, to, isPlace, back = false) {
  if (isPlace(from) && isPlace(to)) return 'place';
  if (back || isPlace(to)) return 'back';
  return 'push';
}

/** Changes the page on that motion (app.css, html[data-vt]): a view
 *  transition of the whole page, the sidebar unchanged in it. At once with
 *  less motion, or where View Transitions don't run. */
export function pageChange(kind, change) {
  if (calm() || typeof document.startViewTransition !== 'function') return change();
  const root = document.documentElement;
  root.dataset.vt = kind;
  const vt = document.startViewTransition(async () => { await change(); await tick(); });
  vt.ready.catch(() => {});
  vt.updateCallbackDone.catch(() => {});
  vt.finished.catch(() => {}).finally(() => { if (root.dataset.vt === kind) delete root.dataset.vt; });
}

/** A screenshot's flash over [el], as the app's: white up to 55% in 60 ms,
 *  held to 90 ms, then gone over 260 ms. None with less motion. */
export function shutterFlash(el) {
  if (!el || calm() || typeof el.getBoundingClientRect !== 'function') return;
  const r = el.getBoundingClientRect();
  const f = document.createElement('div');
  Object.assign(f.style, { position: 'fixed', left: `${r.left}px`, top: `${r.top}px`, width: `${r.width}px`, height: `${r.height}px`,
    background: '#fff', opacity: '0', pointerEvents: 'none', zIndex: '40' });
  document.body.append(f);
  const a = f.animate([{ opacity: 0 }, { opacity: 0.55, offset: 60 / 350 }, { opacity: 0.55, offset: 90 / 350 }, { opacity: 0 }], { duration: 350 });
  a.onfinish = a.oncancel = () => f.remove();
}
