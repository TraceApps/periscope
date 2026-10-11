// The web console's keyboard shortcuts, as the app's (lib/app/keyboard_shortcuts.dart),
// with keys a browser leaves free: one key on its own where the app uses Ctrl
// (Ctrl+K and Ctrl+N are the browser's own).

export const SHORTCUTS = [
  {
    title: 'Periscope',
    rows: [
      ['/ or Ctrl+K', 'Find a computer, a page or something to do'],
      ['N', 'Add a host'],
      ['Ctrl+B', 'Open or close the sidebar'],
      ['Ctrl+,', 'Settings'],
      ['?', 'This list'],
    ],
  },
  {
    title: 'Terminal',
    rows: [
      ['Ctrl+Shift+F', 'Find'],
      ['Enter / Shift+Enter', 'Next / previous match'],
    ],
  },
];

/** Whether a key press is for something else: typing in a field, a dialog
 *  that's open, or a key held with Ctrl, Alt or the Command key. */
export function notForShortcuts(e) {
  if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return true;
  const t = e.target;
  if (t instanceof Element && (t.closest('input, textarea, select, [contenteditable=""], [contenteditable="true"]') || t.isContentEditable)) return true;
  return !!document.querySelector('dialog[open]');
}
