// node --test: every t('key', { ... }) gives the string exactly the
// placeholders it has (app_en.arb's {names}, plurals' too), so no screen
// ever shows a raw "{name}" or loses a word. Calls whose arguments aren't
// an object literal (a variable, a spread) are the caller's to get right.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const arb = JSON.parse(fs.readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));

// Every {name} in a string, plurals' branches included; not the plural's
// own "=1{" or "other{" bodies, which are text.
function names(text) {
  const out = new Set();
  // A brace right after a selector (=1{, other{) opens text, not a name.
  for (const m of text.matchAll(/(?<!(?:=\d+|\b(?:zero|one|two|few|many|other)))\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*(?=[,}])/g)) out.add(m[1]);
  return out;
}

// The top-level keys of the object literal starting at [open] ("{").
function keys(src, open) {
  let depth = 0;
  let end = open;
  for (; end < src.length; end++) {
    if (src[end] === '{') depth++;
    else if (src[end] === '}' && --depth === 0) break;
  }
  const body = src.slice(open + 1, end);
  const parts = [];
  let cur = '';
  depth = 0;
  for (const ch of body) {
    if ('([{'.includes(ch)) depth++;
    if (')]}'.includes(ch)) depth--;
    if (ch === ',' && depth === 0) { parts.push(cur); cur = ''; } else cur += ch;
  }
  parts.push(cur);
  const found = new Set();
  for (const p of parts.map((x) => x.trim()).filter(Boolean)) {
    if (p.startsWith('...')) return null;
    const m = /^['"]?([A-Za-z_][A-Za-z0-9_]*)['"]?\s*(?::|$)/.exec(p);
    if (m) found.add(m[1]);
  }
  return found;
}

const src = path.join(import.meta.dirname, '..', 'src');
const files = fs.readdirSync(src, { recursive: true }).filter((f) => /\.(svelte|js)$/.test(f) && !f.endsWith('strings.g.js'));

test('each call gives its string the placeholders it has', () => {
  const wrong = [];
  for (const f of files) {
    const text = fs.readFileSync(path.join(src, f), 'utf8');
    for (const m of text.matchAll(/\bt\('([A-Za-z0-9]+)'(\s*,\s*)?/g)) {
      const want = names(arb[m[1]] ?? '');
      let got = new Set();
      if (m[2]) {
        const at = m.index + m[0].length;
        if (text[at] !== '{') continue;
        got = keys(text, at);
        if (got === null) continue;
      }
      const missing = [...want].filter((n) => !got.has(n));
      const extra = [...got].filter((n) => !want.has(n));
      if (missing.length || extra.length) {
        wrong.push(`${f}:${text.slice(0, m.index).split('\n').length} ${m[1]} missing [${missing}] extra [${extra}]`);
      }
    }
  }
  assert.deepEqual(wrong, []);
});
