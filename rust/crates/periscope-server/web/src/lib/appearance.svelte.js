// How the web page looks, as the app's Appearance settings have it: the
// theme (as the system has it, light or dark), an accent of its own, pure
// black in the dark, text size, compact spacing and less motion. Kept in
// this browser, and put on the page before it's drawn (main.js), so it
// never flashes the wrong theme.
//
// The accent is worked into the palette as the app does (PsColors.resolve,
// lib/core/theme/tokens.dart): on a light page, a deeper tone of the same
// hue, so it stays legible; a muted shade of it behind selected things;
// dark or white text on it, whichever reads.

import { accentColors } from './accent.js';
import { api } from './api.js';

const KEY = 'periscope-appearance';

/** The accents offered, the first Periscope's own, then the Trace apps'
 *  and Graphite, as the app's (design/tokens.json accentPresets). Status
 *  dots keep their own shapes, so a green or red accent doesn't pass for
 *  one. */
export { ACCENTS } from './accents.g.js';

const DEFAULTS = { theme: 'system', accent: null, black: false, scale: 1, compact: false, calm: false, confirmWake: false };

function load() {
  try {
    return { ...DEFAULTS, ...JSON.parse(localStorage.getItem(KEY) ?? '{}') };
  } catch {
    return { ...DEFAULTS };
  }
}

/** The choices, live: change one and the page follows (see apply). */
export const appearance = $state(load());

/** Keeps the choices, and puts them on the page. */
export function save() {
  try {
    localStorage.setItem(KEY, JSON.stringify(appearance));
  } catch {
    // Private browsing: they hold until the tab closes.
  }
  apply();
}

const darkQuery = typeof matchMedia === 'function' ? matchMedia('(prefers-color-scheme: dark)') : null;

/** Light or dark, as chosen or as the system has it now. */
export function resolvedTheme() {
  if (appearance.theme === 'light' || appearance.theme === 'dark') return appearance.theme;
  return darkQuery?.matches === false ? 'light' : 'dark';
}

// A remote desktop on the page: dark around the picture whatever the
// theme, as the app's session and the browser viewer are (a light bar
// glares over a desktop). See sessionDark.
let sessionOn = false;

/** A remote desktop session took the page ([on]) or left it: the page goes
 *  dark meanwhile, the person's accent with it, and Pure Black where their
 *  own theme is dark with it chosen. */
export function sessionDark(on) {
  if (sessionOn === on) return;
  sessionOn = on;
  apply();
}

/** The choices on the page: its theme, accent, black, size, spacing, motion. */
export function apply() {
  const root = document.documentElement;
  const own = resolvedTheme();
  const theme = sessionOn ? 'dark' : own;
  root.dataset.theme = theme;
  root.toggleAttribute('data-black', own === 'dark' && appearance.black);
  root.toggleAttribute('data-compact', appearance.compact);
  root.toggleAttribute('data-calm', appearance.calm);
  root.style.zoom = appearance.scale === 1 ? '' : String(appearance.scale);
  // What's sized to the window (the sidebar's height, a dialog's most
  // width) is divided by it, or it would be zoomed past the window's edge.
  root.style.setProperty('--zoom', String(appearance.scale));
  document.querySelector('meta[name="color-scheme"]')?.setAttribute('content', theme);
  // The browser's (and an installed app's) bar, the page's own color.
  const canvas = getComputedStyle(root).getPropertyValue('--canvas').trim();
  if (canvas) document.querySelector('meta[name="theme-color"]')?.setAttribute('content', canvas);
  for (const name of ['--accent', '--accent-fill', '--accent-hover', '--accent-muted', '--on-accent', '--alt']) root.style.removeProperty(name);
  if (appearance.accent) {
    for (const [name, value] of Object.entries(accentColors(appearance.accent, theme))) root.style.setProperty(name, value);
  }
}

// As the system's theme changes, when the page follows it.
darkQuery?.addEventListener('change', () => {
  if (appearance.theme === 'system') apply();
});

/** [hex] as hue (0 to 360), saturation and value (0 to 1), as the app's
 *  custom color dialog works in. */
export function toHsv(hex) {
  const n = parseInt(hex.slice(1), 16);
  const [r, g, b] = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => v / 255);
  const max = Math.max(r, g, b);
  const d = max - Math.min(r, g, b);
  const h = d === 0 ? 0 : max === r ? ((g - b) / d + (g < b ? 6 : 0)) * 60 : max === g ? ((b - r) / d + 2) * 60 : ((r - g) / d + 4) * 60;
  return { h, s: max === 0 ? 0 : d / max, v: max };
}

/** Back from toHsv's, as #rrggbb. */
export function fromHsv({ h, s, v }) {
  const f = (k) => {
    const at = (k + h / 60) % 6;
    return v - v * s * Math.max(0, Math.min(at, 4 - at, 1));
  };
  return `#${[f(5), f(3), f(1)].map((c) => Math.round(c * 255).toString(16).padStart(2, '0')).join('')}`;
}

// Kept in step with the app (through the server): the theme, accent, pure black,
// less motion, the terminal's colors, and Confirm Before Waking. Each has the time it was chosen here,
// and the newest choice, here or in the app, wins. Text size and spacing stay
// per device, as the app keeps them.

const AT_KEY = 'periscope-appearance-at';
const SHARED = ['theme', 'accent', 'black', 'calm', 'terminal_theme', 'confirm_wake'];

const ats = () => {
  try {
    return JSON.parse(localStorage.getItem(AT_KEY) ?? '{}');
  } catch {
    return {};
  }
};

const mine = (key) => {
  if (key === 'accent') return appearance.accent ?? '';
  if (key === 'terminal_theme') {
    try { return localStorage.getItem('terminal.theme') ?? 'periscope'; } catch { return 'periscope'; }
  }
  if (key === 'confirm_wake') return appearance.confirmWake === true;
  return appearance[key];
};

function adopt(key, value) {
  if (key === 'accent') appearance.accent = value || null;
  else if (key === 'terminal_theme') {
    try { localStorage.setItem('terminal.theme', value); } catch { /* private window */ }
  } else if (key === 'confirm_wake') appearance.confirmWake = value === true;
  else appearance[key] = value;
}

/** Takes what's newer in the app, and sends what's newer here. */
export async function syncPrefs() {
  try {
    const remote = (await api('GET', '/me/prefs')).prefs ?? {};
    const at = ats();
    let taken = false;
    for (const key of SHARED) {
      const r = remote[key];
      if (r && r.at > (at[key] ?? 0)) {
        adopt(key, r.v);
        at[key] = r.at;
        taken = true;
      }
    }
    if (taken) {
      try { localStorage.setItem(AT_KEY, JSON.stringify(at)); } catch { /* private window */ }
      save();
    }
    const send = {};
    for (const key of SHARED) {
      if ((at[key] ?? 0) > (remote[key]?.at ?? 0)) send[key] = { v: mine(key), at: at[key] };
    }
    if (Object.keys(send).length) await api('PUT', '/me/prefs', { prefs: send });
  } catch {
    // Not signed in yet, or the server is old: the choices stay as they are here.
  }
}

let pushing;

/** A shared choice was just made here: note when, and send it shortly. */
export function chose(key) {
  if (!SHARED.includes(key)) return;
  const at = ats();
  at[key] = Date.now();
  try { localStorage.setItem(AT_KEY, JSON.stringify(at)); } catch { /* private window */ }
  clearTimeout(pushing);
  pushing = setTimeout(syncPrefs, 600);
}
