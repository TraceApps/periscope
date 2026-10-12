// The web console's keyboard shortcuts, as the app's (lib/app/keyboard_shortcuts.dart),
// with keys a browser leaves free: one key on its own where the app uses Ctrl
// (Ctrl+K and Ctrl+N are the browser's own).

import { t } from './i18n.js';

// In the app's order and words (its list's).
export const SHORTCUTS = [
  {
    title: t('shortcutsApp'),
    rows: [
      [t('shortcutsKeysCommandBar'), t('shortcutsCommandBar')],
      ['N', t('shortcutsAddHost')],
      ['Ctrl+,', t('shortcutsSettings')],
      ['Ctrl+B', t('shortcutsSidebar')],
      ['?', t('shortcutsThisList')],
    ],
  },
  {
    title: t('shortcutsTerminal'),
    rows: [
      ['Ctrl+Shift+F', t('shortcutsFind')],
      ['Enter / Shift+Enter', t('shortcutsFindNext')],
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
