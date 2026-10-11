// Any accent someone picks reads, in both themes, as the app's test and
// tool/tokens.py check it: accent text on every surface and its own tint,
// and the label on the fill.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { accentColors } from '../src/lib/accent.js';
import { ACCENTS } from '../src/lib/accents.g.js';

const surfaces = {
  dark: ['#16181C', '#1D2025', '#262A30', '#2B2F36'],
  light: ['#F2F3F5', '#FFFFFF', '#E9EBEE'],
};
const lum = (hex) => {
  const n = parseInt(hex.slice(1), 16);
  const ch = (v) => ((v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  return 0.2126 * ch((n >> 16) & 255) + 0.7152 * ch((n >> 8) & 255) + 0.0722 * ch(n & 255);
};
const contrast = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
const hsl = (h, s, l) => {
  const c = (1 - Math.abs(2 * l - 1)) * s, x = c * (1 - Math.abs(((h / 60) % 2) - 1)), m = l - c / 2;
  const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x];
  return '#' + [r, g, b].map((v) => Math.round((v + m) * 255).toString(16).padStart(2, '0')).join('');
};

test('any accent reads in both themes', () => {
  // Every preset, then a sweep of what someone might pick.
  const picks = [...ACCENTS.map(([hex]) => hex), '#000000', '#808080', '#ffffff', '#66ff66', '#ffe066'];
  for (let h = 0; h < 360; h += 30) for (const s of [1, 0.5]) for (const l of [0.2, 0.4, 0.5, 0.6, 0.75, 0.9]) picks.push(hsl(h, s, l));
  for (const theme of ['dark', 'light']) {
    for (const pick of picks) {
      const c = accentColors(pick, theme);
      for (const bg of [...surfaces[theme], c['--accent-muted']]) {
        assert.ok(contrast(c['--accent'], bg) >= 4.5, `${theme} ${pick}: accent on ${bg} is ${contrast(c['--accent'], bg).toFixed(2)}`);
      }
      assert.ok(contrast(c['--on-accent'], c['--accent-fill']) >= 4.5, `${theme} ${pick}: label on fill`);
    }
  }
});

test("the presets: Periscope's own first, then the Trace apps' and Graphite", () => {
  assert.deepEqual(ACCENTS.map(([, name]) => name), ['Brass', 'Mint', 'Blue', 'Red', 'Purple', 'Orange', 'Teal', 'Pink', 'Yellow', 'Indigo', 'Lime', 'Rose', 'Cyan', 'Graphite']);
});
