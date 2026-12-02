// The keys this page has down on the computer, as the agent viewer's
// keysDown and the app's held keys: let go when the page loses focus or is
// hidden (their releases would go to another window), so none stays down
// there and turns every key after it into a shortcut.

// A modifier's key codes, and what on a key event says it's still held here.
const MODIFIERS = [
  ['MetaLeft', (e) => e.metaKey], ['MetaRight', (e) => e.metaKey],
  ['ControlLeft', (e) => e.ctrlKey], ['ControlRight', (e) => e.ctrlKey],
  // AltGr is its own modifier where layouts have it (Linux reports it as
  // AltGraph, with altKey false): held, not let go before its key.
  ['AltLeft', (e) => e.altKey], ['AltRight', (e) => e.altKey || !!e.getModifierState?.('AltGraph')],
  ['ShiftLeft', (e) => e.shiftKey], ['ShiftRight', (e) => e.shiftKey],
];

/** [release(sym, code)] sends a key's release to the computer. */
export function heldKeys(release) {
  const down = new Map();
  const up = (id) => {
    const k = down.get(id);
    if (!k) return false;
    down.delete(id);
    release(k.sym, k.code);
    return true;
  };
  return {
    /** A key went down ([id] is its event's code), sent as [sym] and [code]. */
    press(id, sym, code) { down.set(id, { sym, code }); },
    /** Its own release was sent: no longer held. */
    released(id) { return down.delete(id); },
    has: (id) => down.has(id),
    /** Lets go of one key, if it's down. */
    letGoOf: (id) => up(id),
    get size() { return down.size; },
    /** Before a key event [e] is sent: a modifier that's down there but not
     *  here (its release went to another window: the desktop's launcher on
     *  Meta, a shortcut that took focus) is let go first. */
    reconcile(e) {
      for (const [id, on] of MODIFIERS) if (id !== e.code && down.has(id) && !on(e)) up(id);
    },
    /** Everything held is let go (the page lost focus, was hidden, or
     *  stopped controlling). */
    letGo() {
      for (const id of [...down.keys()]) up(id);
    },
  };
}
