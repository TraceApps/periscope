// A phone's keyboard as remote keystrokes, as the app's SoftKeyboardCapture:
// soft keyboards talk to text fields, not key handlers. They replace text
// rather than pressing keys, and a backspace in an empty field is often never
// sent at all. So a hidden field is kept holding a few spaces, and each change
// is diffed against what it held before: typing and deleting both come back,
// from any keyboard.
//
// The field is put back to the spaces only when backspaces have nearly
// emptied it, or it has grown very long, both rare mid-word: a keyboard learns
// of a reset only on its next round trip, and an edit that lands in between
// would be lost.

export const SENTINEL = '                ';
const RESET_BEYOND = 2000;

/** What an edit amounts to: how many characters were deleted from the end
 *  of [before], then what was typed. Counted in characters, not UTF-16
 *  units, so deleting an emoji is one Backspace. */
export function diff(before, after) {
  let prefix = 0;
  const max = Math.min(before.length, after.length);
  while (prefix < max && before.charCodeAt(prefix) === after.charCodeAt(prefix)) prefix++;
  // Never split a surrogate pair.
  if (prefix > 0 && prefix < before.length && /[\uD800-\uDBFF]/.test(before[prefix - 1])) prefix--;
  return { backspaces: [...before.slice(prefix)].length, inserted: after.slice(prefix) };
}

/**
 * Watches [el] (a textarea) and calls onText(string), onBackspace() and
 * onEnter() for what was typed into it. Returns a function that stops.
 */
export function capture(el, { onText, onBackspace, onEnter }) {
  let last = SENTINEL;
  // The text a reset replaced, until the next edit: an edit that still builds
  // on it was made before the keyboard saw the reset.
  let beforeReset = null;
  let composing = false;

  const reset = () => {
    if (last !== SENTINEL) beforeReset = last;
    last = SENTINEL;
    el.value = SENTINEL;
    try { el.setSelectionRange(SENTINEL.length, SENTINEL.length); } catch {}
  };

  const changed = () => {
    // Mid-composition (a word being built by an input method) the text is
    // provisional; wait until the keyboard commits it.
    if (composing) return;
    const value = el.value;
    const stale = beforeReset != null && value.startsWith(beforeReset);
    const base = stale ? beforeReset : last;
    beforeReset = null;
    const edit = diff(base, value);
    for (let i = 0; i < edit.backspaces; i++) onBackspace();
    const parts = edit.inserted.replace(/\r\n?/g, '\n').split('\n');
    parts.forEach((part, i) => {
      if (i > 0) onEnter();
      if (part) onText(part);
    });
    last = value;
    // Nearly out of text to delete: refill now, or the next backspace would
    // have nothing to act on and never reach the remote. A stale edit means
    // the keyboard has yet to apply the reset: reset again so both settle.
    if (stale || value.length < 2 || value.length > RESET_BEYOND) reset();
  };

  const onInput = (e) => {
    if (e.isComposing) { composing = true; return; }
    changed();
  };
  const onStart = () => { composing = true; };
  // Chrome sends the last input before compositionend, Firefox after it; a
  // diff that finds nothing new sends nothing, so both are safe.
  const onEnd = () => { composing = false; changed(); };
  // The caret stays at the end, so a Backspace always has something to take.
  const onFocus = () => { reset(); beforeReset = null; };

  reset();
  el.addEventListener('input', onInput);
  el.addEventListener('compositionstart', onStart);
  el.addEventListener('compositionend', onEnd);
  el.addEventListener('focus', onFocus);
  return () => {
    el.removeEventListener('input', onInput);
    el.removeEventListener('compositionstart', onStart);
    el.removeEventListener('compositionend', onEnd);
    el.removeEventListener('focus', onFocus);
  };
}
