// node --test: every icon the console asks for is one it has (a missing
// name draws nothing, silently).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { ICONS } from '../src/lib/icons.g.js';

const files = [];
(function walk(dir) {
  for (const f of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, f.name);
    if (f.isDirectory()) walk(p);
    else if (/\.(svelte|js)$/.test(f.name) && f.name !== 'icons.g.js') files.push(p);
  }
})(new URL('../src', import.meta.url).pathname);

test('every icon name in the code is drawn', () => {
  const asked = new Set();
  for (const f of files) {
    const src = fs.readFileSync(f, 'utf8');
    // <Icon name="x">, name={a ? 'x' : 'y'}, icon: 'x', and maps of icons.
    for (const m of src.matchAll(/<Icon\s+name=(?:"([a-z0-9-]+)"|\{([^}]*)\})/g)) {
      if (m[1]) asked.add(m[1]);
      else for (const q of m[2].matchAll(/[?:]\s*'([a-z0-9-]+)'/g)) asked.add(q[1]);
    }
    for (const m of src.matchAll(/\bicon:\s*'([a-z0-9-]+)'/g)) asked.add(m[1]);
    // Tables of [key, label, icon] (the view picker's), and [key, icon].
    for (const m of src.matchAll(/\[\s*'[a-z-]+',\s*t\('[A-Za-z]+'\),\s*'([a-z0-9-]+)'\s*\]/g)) asked.add(m[1]);
    for (const m of src.matchAll(/\bicon=\{([^}]*)\}/g)) for (const q of m[1].matchAll(/[?:]\s*'([a-z0-9-]+)'/g)) asked.add(q[1]);
    for (const m of src.matchAll(/(?:protocolIcons|icons)\s*=\s*\{([^}]*)\}/g)) {
      for (const q of m[1].matchAll(/:\s*'([a-z0-9-]+)'/g)) asked.add(q[1]);
    }
  }
  assert.ok(asked.size > 40, `only found ${asked.size} names`);
  const missing = [...asked].filter((n) => !(n in ICONS)).sort();
  assert.deepEqual(missing, []);
});

test('the generated icons are the list in design/web-icons.json', () => {
  const names = JSON.parse(fs.readFileSync(new URL('../../../../../design/web-icons.json', import.meta.url), 'utf8'));
  delete names._doc;
  assert.deepEqual(Object.keys(ICONS).sort(), Object.keys(names).sort(),
    'run python3 tool/icons.py');
});

test('every icon the browser viewer asks for is one it has', () => {
  const html = fs.readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
  const have = JSON.parse(/const ICONS = (\{.*?\});\n\/\* icons:end/s.exec(html)[1]);
  const body = html.replace(/\/\* icons:begin[\s\S]*?icons:end \*\//, '');
  const asked = new Set();
  // svg('x'), svg(a ? 'x' : 'y'), icon: 'x' (and ternaries), '@x' key labels, row('x' ...), [id, 'x'] tables.
  for (const m of body.matchAll(/svg\(([^)]*)\)/g)) for (const q of m[1].matchAll(/'([a-z0-9-]+)'/g)) asked.add(q[1]);
  for (const m of body.matchAll(/\bicon:\s*'([a-z0-9-]+)'/g)) asked.add(m[1]);
  for (const m of body.matchAll(/\bicon:\s*([^,}\n]*\?[^,}\n]*)/g)) for (const q of m[1].matchAll(/[?:]\s*'([a-z0-9-]+)'/g)) asked.add(q[1]);
  for (const m of body.matchAll(/'@([a-z0-9-]+)'/g)) asked.add(m[1]);
  for (const m of body.matchAll(/\brow\(([^;]*?),\s*'[^']*'/g)) for (const q of m[1].matchAll(/'([a-z0-9-]+)'/g)) asked.add(q[1]);
  for (const m of body.matchAll(/\[\s*'[A-Za-z]+',\s*'([a-z0-9-]+)'\s*\]/g)) asked.add(m[1]);
  // Words in those calls that aren't icons (a level, an event name).
  for (const w of ['good', 'fair', 'poor', 'done', 'failed', 'completed', 'pageswap', 'pagereveal', 'anyway', 'join']) asked.delete(w);
  assert.ok(asked.size > 30, `only found ${asked.size} names`);
  assert.deepEqual([...asked].filter((n) => !(n in have)).sort(), []);
});
