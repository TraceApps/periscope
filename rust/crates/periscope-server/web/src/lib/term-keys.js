// What goes to the shell for a key with the key row's Ctrl or Alt held, as
// the app's terminal sends it (lib/features/terminal/terminal_key_bar.dart:
// TerminalModifiers.apply for typed characters, the terminal's own key
// table for arrows and the like; the same cases in both tests).

// An arrow, Home or End as the shell gets it bare: ESC [ A, or ESC O A in
// application cursor mode.
const CURSOR = /^\x1b[[O]([ABCDHF])$/;
// Page Up, Page Down, Insert, Delete: ESC [ 5 ~ and the like.
const TILDE = /^\x1b\[(\d+)~$/;

/**
 * [data] (one typed character, one key's sequence, or a pasted block) with
 * [ctrl] and [alt] held. `out` is what to send; `used` is whether the
 * modifiers were spent on it, so one held for the next key only lets go.
 *
 * - A single character: Ctrl makes its control character (Ctrl+C is 0x03,
 *   Ctrl+Space 0x00), Alt prefixes Esc.
 * - An arrow, Home, End, Page Up or Page Down: the modified form shells
 *   and editors read (Ctrl+Left is ESC [ 1 ; 5 D: back a word).
 * - Anything longer (a paste, a snippet): as it is, the modifiers still
 *   waiting for a key. Alt never wraps a paste.
 */
export function withModifiers(data, { ctrl = false, alt = false } = {}) {
  if (!ctrl && !alt) return { out: data, used: false };
  // xterm's modifier number: 1, plus 2 for Alt, plus 4 for Ctrl.
  const mod = 1 + (alt ? 2 : 0) + (ctrl ? 4 : 0);
  const cursor = CURSOR.exec(data);
  if (cursor) return { out: `\x1b[1;${mod}${cursor[1]}`, used: true };
  const tilde = TILDE.exec(data);
  if (tilde) return { out: `\x1b[${tilde[1]};${mod}~`, used: true };
  if ([...data].length !== 1) return { out: data, used: false };
  let out = data;
  if (ctrl) {
    const c = data.toUpperCase().charCodeAt(0);
    if (c >= 64 && c <= 95) out = String.fromCharCode(c - 64);
    else if (data === ' ') out = '\0';
  }
  if (alt) out = `\x1b${out}`;
  return { out, used: true };
}

/** A terminal's own keys, kept from the shell: what [e] (a keydown or
 *  keyup) is, or null for the shell's. Ctrl+Shift+F finds, Ctrl+Shift+C
 *  (and Ctrl+Insert) copies the selection, Ctrl+Shift+V pastes and
 *  Ctrl+Shift+A selects everything, as in the app (terminalShortcuts in
 *  terminal_tool_bar.dart) and desktop terminals. Plain Ctrl+F, Ctrl+C,
 *  Ctrl+V and Ctrl+A are the shell's. */
export function terminalShortcut(e) {
  if (!e.ctrlKey || e.altKey || e.metaKey) return null;
  if (!e.shiftKey) return e.code === 'Insert' ? 'copy' : null;
  return { KeyF: 'find', KeyC: 'copy', KeyV: 'paste', KeyA: 'selectAll' }[e.code] ?? null;
}
