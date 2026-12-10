// Every dialog leaves quickly rather than vanishing, as the app's
// (PsDialogRoute): a fade over Tk.quick on Tk.exit, its backdrop with it,
// then it closes. Arriving is app.css's dialog-in. Whatever closes it:
// close() from a button, Escape or a click outside (the dialog's cancel,
// when nothing kept it open). At once with less motion.
import { ms } from './motion.js';
import { EXIT } from './motion.g.js';

const easing = `cubic-bezier(${EXIT.join(', ')})`;
const closing = new WeakSet();

/** Installs it (once, from main.js). */
export function animateDialogClosing(proto = globalThis.HTMLDialogElement?.prototype) {
  if (!proto || proto.close.__animated) return;
  const close = proto.close;
  function animatedClose(value) {
    const duration = ms('quick');
    if (!duration || !this.open || typeof this.animate !== 'function' || !this.isConnected) return close.call(this, value);
    if (closing.has(this)) return;
    closing.add(this);
    this.style.pointerEvents = 'none';
    const opts = { duration, easing, fill: 'forwards' };
    const parts = [this.animate({ opacity: [1, 0] }, opts)];
    try { parts.push(this.animate({ opacity: [1, 0] }, { ...opts, pseudoElement: '::backdrop' })); } catch { /* no ::backdrop animation */ }
    const done = () => {
      if (!closing.has(this)) return;
      closing.delete(this);
      for (const a of parts) a.cancel();
      this.style.pointerEvents = '';
      if (this.open) close.call(this, value);
    };
    parts[0].finished.then(done, done);
  }
  animatedClose.__animated = true;
  proto.close = animatedClose;
  // Escape or a click outside: the browser's cancel closes it outright;
  // once the dialog's own handlers have let it go, it goes this way instead.
  document.addEventListener('cancel', (e) => {
    const d = e.target;
    if (!(d instanceof HTMLDialogElement)) return;
    d.addEventListener('cancel', (c) => {
      if (c.defaultPrevented || !ms('quick')) return;
      c.preventDefault();
      d.close();
    }, { once: true });
  }, true);
}
