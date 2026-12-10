// The console's scripted motion runs on the app's tokens and curves: the
// durations and the two cubics from design/tokens.json, the cubic drawn as
// Flutter's Cubic draws it, and none of it when motion is turned down.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { cubic, ease, exit, ms, calm } from '../src/lib/motion.js';
import { MS, EASE, EXIT } from '../src/lib/motion.g.js';

const tokens = JSON.parse(readFileSync(new URL('../../../../../design/tokens.json', import.meta.url), 'utf8')).motion;

test('the tokens are design/tokens.json', () => {
  for (const k of ['tap', 'quick', 'move', 'reveal', 'ping']) assert.equal(MS[k], tokens[k]);
  assert.deepEqual(EASE, tokens.ease);
  assert.deepEqual(EXIT, tokens.exit);
});

// Flutter's Cubic(0.2, 0, 0, 1) and Cubic(0.4, 0, 1, 1) at a few points,
// from Curve.transform (flutter test, Cubic._evaluateCubic).
test('the curves are the app\'s', () => {
  const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-3, `${a} vs ${b}`);
  near(ease(0), 0); near(ease(1), 1);
  near(ease(0.25), 0.6076); near(ease(0.5), 0.8774); near(ease(0.75), 0.9753);
  near(exit(0.25), 0.0986); near(exit(0.5), 0.3247); near(exit(0.75), 0.6305);
  // Straight is straight.
  const lin = cubic(0, 0, 1, 1);
  for (const x of [0.1, 0.33, 0.9]) near(lin(x), x);
});

test('nothing moves with motion turned down', () => {
  globalThis.document = { documentElement: { hasAttribute: (a) => a === 'data-calm' } };
  try {
    assert.equal(calm(), true);
    assert.equal(ms('move'), 0);
  } finally {
    delete globalThis.document;
  }
  assert.equal(ms('move'), MS.move);
});
