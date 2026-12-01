import test from 'node:test';
import assert from 'node:assert/strict';
import { desktopSize } from '../src/lib/desktop-size.js';

test('a dense screen asks for its own pixels and says its scale, as the app does', () => {
  // A 2x laptop window: the old page asked for 1440 x 810 and drew it doubled.
  assert.deepEqual(desktopSize(1440, 810, 2), { w: 2880, h: 1620, s: 200 });
  // A phone at 3x.
  assert.deepEqual(desktopSize(412, 780, 3), { w: 1236, h: 2340, s: 300 });
  // A plain screen is as before.
  assert.deepEqual(desktopSize(1280, 720, 1), { w: 1280, h: 720, s: 100 });
});

test('sizes are even and within what the protocol takes; odd ratios round', () => {
  assert.deepEqual(desktopSize(1001.4, 701, 1.25), { w: 1252, h: 876, s: 125 });
  assert.deepEqual(desktopSize(50, 50, 1), { w: 200, h: 200, s: 100 });
  assert.deepEqual(desktopSize(5000, 3000, 6), { w: 8192, h: 8192, s: 500 });
  assert.deepEqual(desktopSize(800, 600, undefined), { w: 800, h: 600, s: 100 });
  // A browser zoomed out reports less than 1: never under 100%.
  assert.equal(desktopSize(1600, 900, 0.8).s, 100);
});
