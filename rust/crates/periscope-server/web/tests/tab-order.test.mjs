// Moving session tabs and grouping them: the same cases as the app's
// (test/tab_order_test.dart), from one file.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as order from '../src/lib/tab-order.js';
import { ACCENTS } from '../src/lib/accents.g.js';

const all = JSON.parse(readFileSync(new URL('../../../../../test/fixtures/tab_order.json', import.meta.url), 'utf8'));
const read = (s) => s.split(' ').map((t) => { const [id, g] = t.split(':'); return { id, group: g ? Number(g) : null }; });
const write = (tabs) => tabs.map((t) => (t.group === null ? t.id : `${t.id}:${t.group}`)).join(' ');

for (const c of all.cases) {
  test(`${c.op}: ${c.why}`, () => assert.equal(write(order[c.op](read(c.tabs), ...c.args)), c.want));
}
for (const d of all.drops) {
  test(`drop ${d.why}`, () => assert.deepEqual(order.dropSpot(all.strip, all.count, d.x), d.want));
}

test('a group gets the first color no other has', () => {
  assert.equal(order.nextGroupColor([]), 'Blue');
  assert.equal(order.nextGroupColor(['Blue', 'Purple']), 'Mint');
  assert.equal(order.nextGroupColor(order.TAB_GROUP_COLORS), 'Blue');
});

test("the colors are accent presets, in the app's order", () => {
  const names = ACCENTS.map(([, name]) => name);
  for (const c of order.TAB_GROUP_COLORS) assert.ok(names.includes(c), c);
  const dart = readFileSync(new URL('../../../../../lib/features/sessions/tab_order.dart', import.meta.url), 'utf8');
  const theirs = [...dart.match(/tabGroupColors = <String>\[([^\]]*)\]/)[1].matchAll(/'(\w+)'/g)].map((m) => m[1]);
  assert.deepEqual(theirs, order.TAB_GROUP_COLORS);
});
