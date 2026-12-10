// A session's toolbar from the keyboard, the same on the web desktop page,
// in the browser viewer and in the app: Ctrl+Alt+Home (as Microsoft's
// Remote Desktop brings up its connection bar) opens the toolbar with focus
// on its first button, Left and Right (Home and End) move along it, and
// Escape puts it away, typing going back to the computer. Ctrl+Alt+End
// sends Ctrl+Alt+Del, as Microsoft's Remote Desktop does. The viewer can't
// import this: it carries a copy between its bar-keys marks, run through
// the same cases (tests/bar-keys.test.mjs).

// <bar-keys>
/** Whether a keydown is the chord that opens the toolbar: Ctrl+Alt+Home
 *  (Ctrl+Option+Home on a Mac), not with Shift or the system key too, nor
 *  AltGr (which Windows reports as Ctrl and Alt both). */
function toolbarChord(e) {
  return !!e.ctrlKey && !!e.altKey && !e.shiftKey && !e.metaKey && !e.getModifierState?.('AltGraph') && (e.key === 'Home' || e.code === 'Home');
}

/** Whether a keydown is Ctrl+Alt+End, sent to the computer as Ctrl+Alt+Del
 *  (which Windows keeps for itself, so no page or app can take it), as in
 *  the app and Microsoft's Remote Desktop. Not with Shift or the system
 *  key too, nor AltGr. */
function cadChord(e) {
  return !!e.ctrlKey && !!e.altKey && !e.shiftKey && !e.metaKey && !e.getModifierState?.('AltGraph') && (e.key === 'End' || e.code === 'End');
}

/** Where focus goes along a row of [count] buttons from [at] (-1: none)
 *  for [key]: the next or the one before (round the ends), the first, the
 *  last, or null for a key that doesn't move it. */
function barStep(key, at, count) {
  if (!count) return null;
  if (key === 'ArrowRight') return at < 0 ? 0 : (at + 1) % count;
  if (key === 'ArrowLeft') return at < 0 ? count - 1 : (at - 1 + count) % count;
  if (key === 'Home') return 0;
  if (key === 'End') return count - 1;
  return null;
}
// </bar-keys>

export { toolbarChord, cadChord, barStep };
