// A role="menu" that behaves like one: opened from the keyboard it lands on
// the first item, Up and Down (and Home and End) move between items, Escape
// closes it, and a press outside it closes it. [trigger] is the button that
// opens it; focus goes back to [back] (that button, or a session's screen or
// typing field) when it closes from the keyboard. Opened by a tap, focus
// stays where it was, so a phone's keyboard isn't dismissed.
//
//   <div role="menu" use:menuKeys={{ onClose: () => (open = false), trigger: button }}>

const ITEMS = '[role^="menuitem"]:not([disabled])';

export function menuKeys(node, options) {
  let opts = options;
  const items = () => [...node.querySelectorAll(ITEMS)];

  function close(refocus) {
    opts.onClose?.();
    if (refocus) (opts.back ?? opts.trigger)?.focus?.();
  }

  function key(e) {
    const all = items();
    if (!all.length) return;
    const at = all.indexOf(document.activeElement);
    const go = (i) => { e.preventDefault(); all[(i + all.length) % all.length].focus(); };
    if (e.key === 'ArrowDown') go(at + 1);
    else if (e.key === 'ArrowUp') go(at < 0 ? all.length - 1 : at - 1);
    else if (e.key === 'Home') go(0);
    else if (e.key === 'End') go(all.length - 1);
    else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(true); }
    else if (e.key === 'Tab') close(false);
  }

  // A press anywhere else: the opening button's own click toggles it, so
  // that one is left to it.
  function away(e) {
    if (node.contains(e.target) || opts.trigger?.contains?.(e.target)) return;
    close(false);
  }

  node.addEventListener('keydown', key);
  document.addEventListener('pointerdown', away, true);
  const fromKeys = !!opts.trigger && opts.trigger.contains(document.activeElement);
  requestAnimationFrame(() => { if (fromKeys) items()[0]?.focus({ preventScroll: true }); });

  return {
    update(next) { opts = next; },
    destroy() {
      node.removeEventListener('keydown', key);
      document.removeEventListener('pointerdown', away, true);
    },
  };
}
