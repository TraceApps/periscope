// A person's accent as the page's colors, worked out as the app does it
// (PsColors.withAccent) and the browser viewer does. Plain JavaScript, so
// tests can check every color reads.

// The hardest surface for accent text in each theme (surfaceHigh).
const FLOOR = {"dark": "#2B2F36", "light": "#E9EBEE"}; // tool/tokens.py

/** The accent's colors for [theme], as the app works them out
 *  (PsColors.withAccent): the color itself on dark; on light, a fill of the
 *  same hue and a deeper tone of it for text, so both stay legible. */
export function accentColors(hex, theme) {
  const { h, s, l } = toHsl(hex);
  const dark = theme === 'dark';
  const at = (light, sat = s) => fromHsl({ h, s: clamp(sat, 0, 1), l: clamp(light, 0, 1) });
  const contrast = (a, b) => { const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
  // On the fill: near-black or white, whichever reads better; a mid tone
  // that reads poorly with either moves away from the one that suits it.
  const darkText = at(0.08, 0.6);
  const label = (L) => (contrast(darkText, at(L)) >= contrast('#ffffff', at(L)) ? darkText : '#ffffff');
  let fillL = dark ? l : clamp(l, 0.42, 0.56);
  for (let i = 0; i < 20 && contrast(label(fillL), at(fillL)) < 4.5; i++) fillL += label(fillL) === darkText ? 0.02 : -0.02;
  const muted = dark ? at(0.16, s * 0.45) : at(0.91, s * 0.6);
  // Text in the accent: a first guess, then lighter (dark) or deeper (light)
  // until it reads on the hardest surface and on its own tint.
  const floor = FLOOR[dark ? 'dark' : 'light'];
  let inkL = dark ? (l >= 0.6 ? l : 0.65) : clamp(l * 0.45, 0.2, 0.3);
  for (let i = 0; i < 40 && Math.min(contrast(at(inkL), floor), contrast(at(inkL), muted)) < 4.5; i++) inkL += dark ? 0.02 : -0.02;
  return {
    '--accent': at(inkL),
    '--accent-fill': at(fillL),
    '--accent-hover': at(fillL + (dark ? 0.08 : -0.05)),
    '--accent-muted': muted,
    '--on-accent': label(fillL),
    '--alt': fromHsl({ h: (h + 342) % 360, s, l: clamp(fillL, 0, 1) }),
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
