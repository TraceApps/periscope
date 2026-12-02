// node --test: the Computers page's Status choice, the same for computers
// and saved hosts.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { shows } from '../src/lib/filter.js';

test('Online shows what answers, in use or not', () => {
  for (const s of ['online', 'in-use']) assert.equal(shows('online', s), true);
  for (const s of ['offline', 'asleep']) assert.equal(shows('online', s), false);
});

test('a machine still being checked shows until its answer comes', () => {
  for (const show of ['online', 'asleep', 'offline']) assert.equal(shows(show, 'unknown'), true);
  // Checked, but a minute's recheck couldn't tell (reach.rs): the same.
  for (const show of ['online', 'asleep', 'offline']) assert.equal(shows(show, 'untold'), true);
  assert.equal(shows('in-use', 'untold'), false);
  assert.equal(shows('in-use', 'unknown'), false);
});

test('Asleep and Offline are apart: offline is what nothing can wake', () => {
  assert.equal(shows('asleep', 'asleep'), true);
  assert.equal(shows('asleep', 'offline'), false);
  assert.equal(shows('offline', 'offline'), true);
  assert.equal(shows('offline', 'asleep'), false);
  assert.equal(shows('offline', 'online'), false);
});

test('In Use is only what someone is connected to; All shows everything', () => {
  assert.equal(shows('in-use', 'in-use'), true);
  assert.equal(shows('in-use', 'online'), false);
  for (const s of ['online', 'in-use', 'offline', 'asleep', 'unknown']) assert.equal(shows('all', s), true);
});

test('status:asleep finds computers the server can wake, and only those', async () => {
  const { parse, matches } = await import('../src/lib/filter.js');
  const q = parse('status:asleep');
  assert.equal(matches({ name: 'a', online: false, can_wake: true, tags: [] }, q), true);
  assert.equal(matches({ name: 'b', online: false, can_wake: false, tags: [] }, q), false);
  assert.equal(matches({ name: 'c', online: true, can_wake: true, tags: [] }, q), false);
});
