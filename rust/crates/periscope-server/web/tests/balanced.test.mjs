// node --test: balanced columns, the same cases and numbers as the app's
// test/balanced_columns_test.dart.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { columnsFor, place } from '../src/lib/balanced.js';

const opts = { min: 400, gap: 20, run: 10 };

test('columns by width: one on a phone, more as it widens', () => {
  assert.equal(columnsFor(390, { min: 400 }), 1);
  assert.equal(columnsFor(820, { min: 400, gap: 20 }), 2);
  assert.equal(columnsFor(1260, { min: 400, gap: 20 }), 3);
  assert.equal(columnsFor(9000, { min: 400, max: 4 }), 4);
});

test('one column stacks in order', () => {
  const { at } = place([{ height: 100 }, { height: 50 }], 390, opts);
  assert.deepEqual(at, [{ left: 0, top: 0, width: 390 }, { left: 0, top: 110, width: 390 }]);
});

test('each block goes in the shortest column', () => {
  const { at, height } = place([{ height: 300 }, { height: 100 }, { height: 100 }, { height: 100 }], 820, opts);
  assert.deepEqual(at.map((a) => [a.left, a.top]), [[0, 0], [420, 0], [420, 110], [420, 220]]);
  assert.equal(at[0].width, 400);
  assert.equal(height, 320);
});

test('a full-width block spans every column, below the rest', () => {
  const { at } = place([{ height: 300 }, { height: 100 }, { height: 40, full: true }, { height: 50 }], 820, opts);
  assert.deepEqual(at[2], { left: 0, top: 310, width: 820 });
  assert.deepEqual([at[3].left, at[3].top], [0, 360]);
});
