// node --test: an edited form holds the page; going elsewhere asks it first
// (the app's editor holds its route the same way, with PopScope).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { guardLeaving, holding, leave } from '../src/lib/leave-guard.js';

test('nothing held: it goes at once', () => {
  let went = 0;
  assert.equal(leave(() => went++), true);
  assert.equal(went, 1);
});

test('held: asked first, and only goes when let go', () => {
  let edited = true;
  let asked = null;
  const off = guardLeaving({ held: () => edited, ask: (go) => (asked = go) });
  let went = 0;
  assert.equal(leave(() => went++), false);
  assert.equal(went, 0);
  assert.equal(typeof asked, 'function');
  // Discard: it goes.
  asked();
  assert.equal(went, 1);
  // Nothing edited any more: no question.
  edited = false;
  assert.equal(holding(), null);
  assert.equal(leave(() => went++), true);
  off();
  edited = true;
  assert.equal(holding(), null);
});
