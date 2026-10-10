// node --test: the Computers page's Show choice applies to saved hosts too.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { showsHost } from '../src/lib/filter.js';

test('Online shows only saved hosts that answer', () => {
  assert.equal(showsHost('online', 'online'), true);
  for (const s of ['offline', 'asleep']) assert.equal(showsHost('online', s), false);
});

test('a saved host still being checked shows until its answer comes', () => {
  assert.equal(showsHost('online', 'unknown'), true);
  assert.equal(showsHost('offline', 'unknown'), true);
  assert.equal(showsHost('in-use', 'unknown'), false);
});

test('Offline shows saved hosts that do not answer, asleep or not', () => {
  assert.equal(showsHost('offline', 'offline'), true);
  assert.equal(showsHost('offline', 'asleep'), true);
  assert.equal(showsHost('offline', 'online'), false);
});

test('In Use is only for computers with the agent; All shows everything', () => {
  assert.equal(showsHost('in-use', 'online'), false);
  for (const s of ['online', 'offline', 'asleep', 'unknown']) assert.equal(showsHost('all', s), true);
});
