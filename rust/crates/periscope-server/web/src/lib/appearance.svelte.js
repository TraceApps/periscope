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

const KEY = 'periscope-appearance';

/** The accents offered, the first Periscope's own, as the app's. */
export const ACCENTS = [
  ['#45d6c6', 'Sonar Teal'],
  ['#3b9bff', 'Azure'],
  ['#6c8cff', 'Indigo'],
  ['#9b7bff', 'Violet'],
  ['#e879f9', 'Orchid'],
  ['#ff6b8b', 'Coral'],
  ['#ff9f43', 'Amber'],
  ['#f5d547', 'Sun'],
  ['#7bd66a', 'Moss'],
  ['#b6c2d1', 'Graphite'],
];

const DEFAULTS = { theme: 'system', accent: null, black: false, scale: 1, compact: false, calm: false };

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

/** The choices on the page: its theme, accent, black, size, spacing, motion. */
export function apply() {
  const root = document.documentElement;
  const theme = resolvedTheme();
  root.dataset.theme = theme;
  root.toggleAttribute('data-black', theme === 'dark' && appearance.black);
  root.toggleAttribute('data-compact', appearance.compact);
  root.toggleAttribute('data-calm', appearance.calm);
  root.style.zoom = appearance.scale === 1 ? '' : String(appearance.scale);
  // What's sized to the window (the sidebar's height, a dialog's most
  // width) is divided by it, or it would be zoomed past the window's edge.
  root.style.setProperty('--zoom', String(appearance.scale));
  document.querySelector('meta[name="color-scheme"]')?.setAttribute('content', theme);
  for (const name of ['--accent', '--accent-hover', '--accent-muted', '--on-accent', '--alt']) root.style.removeProperty(name);
  if (appearance.accent) {
    for (const [name, value] of Object.entries(accentColors(appearance.accent, theme))) root.style.setProperty(name, value);
  }
}

// As the system's theme changes, when the page follows it.
darkQuery?.addEventListener('change', () => {
  if (appearance.theme === 'system') apply();
});

/** The accent's colors for [theme], as the app works them out. */
export function accentColors(hex, theme) {
  const { h, s, l } = toHsl(hex);
  const dark = theme === 'dark';
  // A light page needs a deeper tone of the same hue to stay legible.
  const tone = dark ? { h, s, l } : { h, s, l: clamp(l * 0.72, 0.22, 0.42) };
  const accent = fromHsl(tone);
  const muted = dark ? fromHsl({ h, s: clamp(s * 0.55, 0, 1), l: 0.13 }) : fromHsl({ h, s: clamp(s * 0.6, 0, 1), l: 0.9 });
  const onAccent = luminance(accent) > 0.35 ? fromHsl({ h, s: 0.6, l: 0.08 }) : '#ffffff';
  return {
    '--accent': accent,
    '--accent-hover': fromHsl({ h: tone.h, s: tone.s, l: clamp(tone.l + (dark ? 0.1 : -0.06), 0, 1) }),
    '--accent-muted': muted,
    '--on-accent': onAccent,
    '--alt': fromHsl({ h: (tone.h + 42) % 360, s: tone.s, l: tone.l }),
  };
}

const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));

function toHsl(hex) {
  const n = parseInt(hex.slice(1), 16);
  const [r, g, b] = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => v / 255);
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  if (max === min) return { h: 0, s: 0, l };
  const d = max - min;
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  const h = max === r ? ((g - b) / d + (g < b ? 6 : 0)) * 60 : max === g ? ((b - r) / d + 2) * 60 : ((r - g) / d + 4) * 60;
  return { h, s, l };
}

function fromHsl({ h, s, l }) {
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = l - c / 2;
  const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x];
  return `#${[r, g, b].map((v) => Math.round((v + m) * 255).toString(16).padStart(2, '0')).join('')}`;
}

/** Relative luminance, as WCAG (and Flutter's computeLuminance) has it. */
function luminance(hex) {
  const n = parseInt(hex.slice(1), 16);
  const [r, g, b] = [(n >> 16) & 255, (n >> 8) & 255, n & 255].map((v) => {
    const c = v / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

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
