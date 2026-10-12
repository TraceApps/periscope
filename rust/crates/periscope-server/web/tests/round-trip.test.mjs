// node --test: a session's round trip, as the app's (test/round_trip_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { throughServer, rttText, rttLevel } from '../src/lib/round-trip.js';

test('through the server, both halves or nothing', () => {
  assert.equal(throughServer(12.4, 20), 32);
  assert.equal(throughServer(null, 20), null);
  assert.equal(throughServer(12, null), null);
  assert.equal(throughServer(0.2, 0), 0);
});

test('the words', () => {
  assert.equal(rttText(null), '–');
  assert.equal(rttText(0), '<1 ms');
  assert.equal(rttText(42), '42 ms');
});

test('the grades', () => {
  assert.equal(rttLevel(null), null);
  assert.equal(rttLevel(30), 'good');
  assert.equal(rttLevel(31), 'fair');
  assert.equal(rttLevel(80), 'fair');
  assert.equal(rttLevel(81), 'poor');
});
