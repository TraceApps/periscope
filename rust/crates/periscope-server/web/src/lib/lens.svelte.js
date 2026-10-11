// The signature motion: Connect grows the card's lens into the session.
// Within the console (a saved host's desktop or terminal), a view
// transition grows the card's lens into the session's place (the page
// marks it data-lens while it arrives);
// into the computer viewer, opened in place, the browser carries it across
// the page load (@view-transition, the viewer's #stateLens). Where neither
// can run (another tab, no View Transitions, reduced motion), it just opens.
import { tick } from 'svelte';

let from = null;

// (Page-to-page transitions the browser gives up on: public/transitions.js.)

// The session about to arrive takes the name while the transition runs,
// and gives it back after, so a later one finds it once.
export const arrival = $state({ live: false });
let claimable = false;

/** The lens a Connect was pressed on, for a moment. */
export function lensFrom(el) {
  from = { el, at: performance.now() };
}

function fresh() {
  const f = from;
  from = null;
  if (!f || performance.now() - f.at > 1500 || !f.el.isConnected) return null;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return null;
  return f.el;
}

/** Whether the session's lens mounting now is the one arriving (once). */
export function claimArrival() {
  if (!claimable) return false;
  claimable = false;
  return true;
}

/** Changes the page with the pressed lens growing into what arrives. */
export function withLens(change) {
  const el = typeof document.startViewTransition === 'function' ? fresh() : (from = null);
  if (!el) return change();
  el.style.viewTransitionName = 'lens';
  const vt = document.startViewTransition(async () => {
    el.style.viewTransitionName = '';
    claimable = true;
    arrival.live = true;
    await change();
    await tick();
    claimable = false;
    // What it grows into may need a moment (a host's details to load):
    // 300 ms at most, then it opens without it. Timers, not frames: the
    // page doesn't draw frames while a transition's update runs.
    const until = performance.now() + 300;
    while (performance.now() < until && !document.querySelector('[data-lens]')) {
      await new Promise((r) => setTimeout(r, 16));
    }
  });
  // A transition the browser skips (another one started, say) still
  // changed the page; nothing to report.
  vt.ready.catch(() => {});
  vt.updateCallbackDone.catch(() => {});
  vt.finished.catch(() => {}).finally(() => { arrival.live = false; });
}

/** Leaving the page for the viewer, in place: the lens goes with it, and
 *  gives the name back when this page is shown again (Back, from the
 *  browser's cache), so the next card's lens is the only one. */
export function lensAcrossPages() {
  const el = fresh();
  if (!el) return;
  el.style.viewTransitionName = 'lens';
  addEventListener('pageshow', () => { el.style.viewTransitionName = ''; }, { once: true });
}
