// The terminal's choices in this browser, as the app keeps them for its
// device: text size, colors (shared with the app through the account's
// prefs, appearance.svelte.js), and Special Keys (the key row on a touch
// screen, and a remote desktop's keys there). Settings and the terminal
// read and change them here, so each sees the other's.
import { chose } from './appearance.svelte.js';
import { THEMES, DEFAULT_THEME } from './terminal-themes.js';

// As the app's terminalFontMin and terminalFontMax.
export const FONT_MIN = 8;
export const FONT_MAX = 28;

const read = (key, fallback) => { try { return localStorage.getItem(key) ?? fallback; } catch { return fallback; } };
const write = (key, value) => { try { localStorage.setItem(key, String(value)); } catch { /* private window */ } };
const clampFont = (n) => Math.min(FONT_MAX, Math.max(FONT_MIN, Math.round(Number(n)) || 13));
const knownTheme = (k) => (THEMES[k] ? k : DEFAULT_THEME);

export const terminalPrefs = $state({
  font: clampFont(read('terminal.font', '13')),
  theme: knownTheme(read('terminal.theme', DEFAULT_THEME)),
  specialKeys: read('periscope-special-keys', '1') !== '0',
});

export function setTerminalFont(n) {
  terminalPrefs.font = clampFont(n);
  write('terminal.font', terminalPrefs.font);
}

export function setTerminalTheme(key) {
  terminalPrefs.theme = knownTheme(key);
  write('terminal.theme', terminalPrefs.theme);
  chose('terminal_theme');
}

// The account's prefs brought a theme chosen elsewhere (the app).
export function reloadTerminalTheme() {
  terminalPrefs.theme = knownTheme(read('terminal.theme', DEFAULT_THEME));
}

export function setSpecialKeys(on) {
  terminalPrefs.specialKeys = !!on;
  write('periscope-special-keys', on ? '1' : '0');
}
