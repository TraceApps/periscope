// Motion the console runs from script (Svelte transitions), on the same
// tokens as its CSS and the app's Tk: the durations and curves come from
// design/tokens.json (motion.g.js), and "less motion" is the browser's
// reduced-motion setting or Settings' Reduce Motion (data-calm), as the
// app's MediaQuery.disableAnimations folds in its own Reduce Motion.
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
