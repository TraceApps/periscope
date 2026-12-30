// Dragging a tab along its strip: at once with a mouse, after a long press by
// touch (a swipe scrolls the strip). A long press let go in place is
// onHold, for the menu. A click that ends a drag never reaches the tab.
//
//   <span use:tabDrag={{ onMove: (x) => ..., onDrop: () => ..., onCancel: () => ..., onHold: (x, y) => ... }}>

const HOLD = 500;
const SLOP = 8;

export function tabDrag(node, options) {
  let opts = options;
  let press = null;

  function stop(how) {
    if (!press) return;
    const p = press;
    press = null;
    clearTimeout(p.timer);
    removeEventListener('pointermove', move);
    removeEventListener('pointerup', up);
    removeEventListener('pointercancel', cancel);
    removeEventListener('keydown', key, true);
    node.removeEventListener('touchmove', still);
    if (p.going || p.held) {
      // The click this press ends in isn't a tap on the tab.
      const eat = (e) => { e.preventDefault(); e.stopPropagation(); };
      addEventListener('click', eat, { capture: true, once: true });
      setTimeout(() => removeEventListener('click', eat, true), 50);
    }
    if (p.going) { if (how === 'drop') opts.onDrop(); else opts.onCancel(); }
    else if (p.held && how === 'drop') opts.onHold(p.x, p.y);
  }

  function move(e) {
    if (!press || e.pointerId !== press.id) return;
    const far = Math.hypot(e.clientX - press.x, e.clientY - press.y);
    if (!press.going) {
      if (far < SLOP) return;
      // Moved before the long press was up: it's a scroll.
      if (press.touch && !press.held) return stop('scroll');
      press.going = true;
    }
    e.preventDefault();
    opts.onMove(e.clientX);
  }
  const up = (e) => { if (e.pointerId === press?.id) stop('drop'); };
  const cancel = (e) => { if (e.pointerId === press?.id) stop('cancel'); };
  const key = (e) => { if (e.key === 'Escape' && press?.going) { e.preventDefault(); e.stopPropagation(); stop('cancel'); } };
  // Once it's held, the strip under the finger stays still.
  const still = (e) => { if (press?.held) e.preventDefault(); };

  function down(e) {
    if (e.button !== 0 || press || !e.isPrimary) return;
    const touch = e.pointerType !== 'mouse';
    press = { id: e.pointerId, x: e.clientX, y: e.clientY, touch, held: false, going: false, timer: 0 };
    if (touch) press.timer = setTimeout(() => { if (press) { press.held = true; navigator.vibrate?.(10); } }, HOLD);
    addEventListener('pointermove', move);
    addEventListener('pointerup', up);
    addEventListener('pointercancel', cancel);
    addEventListener('keydown', key, true);
    node.addEventListener('touchmove', still, { passive: false });
  }
  // By touch the browser's own long press menu is ours, on letting go.
  const menu = (e) => { if (press?.touch) { e.preventDefault(); e.stopImmediatePropagation(); press.held = true; } };

  node.addEventListener('pointerdown', down);
  node.addEventListener('contextmenu', menu, true);
  return {
    update(next) { opts = next; },
    destroy() {
      stop('cancel');
      node.removeEventListener('pointerdown', down);
      node.removeEventListener('contextmenu', menu, true);
    },
  };
}
