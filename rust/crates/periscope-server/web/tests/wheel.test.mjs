import test from 'node:test';
import assert from 'node:assert/strict';
import { wheelNotches } from '../src/lib/wheel.js';

test('a touchpad swipe of many small movements is a few notches, not one each', () => {
  const notches = wheelNotches();
  let sent = 0;
  // 60 events of 4 px: 240 px, so 4 notches (the old page sent 60).
  for (let i = 0; i < 60; i++) sent += notches(0, 4, 0).y;
  assert.equal(sent, 4);
});

test('a mouse wheel notch is one notch, either way, and sideways', () => {
  const notches = wheelNotches();
  assert.deepEqual(notches(0, 100, 0), { x: 0, y: 2 });
  assert.deepEqual(notches(0, -50, 0), { x: 0, y: -1 });
  assert.deepEqual(notches(-120, 0, 0), { x: -2, y: 0 });
  // The 20 px left over sideways is kept for the next event.
  assert.deepEqual(notches(-30, 0, 0), { x: -1, y: 0 });
});

test('lines and pages count as the viewer counts them', () => {
  const notches = wheelNotches();
  assert.deepEqual(notches(0, 3, 1), { x: 0, y: 1 });
  assert.deepEqual(notches(0, 1, 1), { x: 0, y: 0 });
  assert.deepEqual(wheelNotches()(0, 1, 2), { x: 0, y: 1 });
});
