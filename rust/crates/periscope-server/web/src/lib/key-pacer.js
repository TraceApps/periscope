// Keyboard events one at a time, spaced the way fingers space them, as the
// app's KeyPacer: KDE's krdp hands keys to KWin through xdg-desktop-portal,
// which handles every call on its own thread, so a press and release that
// arrive together can reach KWin in either order. When the release wins the
// key is left held and repeats ("Welcome" typed as "eeeeeeee"). So every event
// waits [spacing] after the one before, a tap holds its key for [hold], and a
// release can be followed, [againAfter] later, by a second one in case the
// first overtook its press. One queue keeps their order too: a latched Ctrl
// is released after the key it modifies, never before.

export function keyPacer({ hold = 45, spacing = 20, againAfter = 250 } = {}) {
  const queue = [];
  const again = new Set();
  let timer = null;

  const next = () => {
    const item = queue.shift();
    if (!item) { timer = null; return; }
    item.run();
    timer = setTimeout(next, item.after);
  };

  /** Queues [event], followed by at least [after] ms before the next. */
  function add(event, { after = 0, then = null } = {}) {
    const run = then
      ? () => {
          event();
          const t = setTimeout(() => { again.delete(t); then(); }, againAfter);
          again.add(t);
        }
      : event;
    queue.push({ run, after: Math.max(after, spacing) });
    if (!timer) next();
  }

  return {
    add,
    /** A key pressed, held, and released, and [then] (its second release) a
     *  while after. */
    tap(down, up, then = null) {
      add(down, { after: hold });
      add(up, { then });
    },
    /** Drops anything still waiting, for a session that has ended. */
    cancel() {
      clearTimeout(timer);
      timer = null;
      queue.length = 0;
      for (const t of again) clearTimeout(t);
      again.clear();
    },
  };
}
