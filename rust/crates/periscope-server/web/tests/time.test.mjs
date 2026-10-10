// node --test: the web console's time words.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { span, clock } from '../src/lib/time.js';

process.env.TZ = 'UTC';

test('a run within one minute shows one time', () => {
  const at = Date.UTC(2026, 9, 9, 20, 22, 5) / 1000;
  assert.equal(span(at, at + 40), clock(at));
  assert.ok(!span(at, at + 40).includes(' to '));
});

test('a longer run shows where it started and ended', () => {
  const at = Date.UTC(2026, 9, 9, 20, 14) / 1000;
  assert.equal(span(at, at + 8 * 60), `${clock(at)} to ${clock(at + 8 * 60)}`);
});
