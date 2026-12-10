import test from 'node:test';
import assert from 'node:assert/strict';
import { wakingThrough } from '../src/lib/host-delete.js';

const router = { id: 1, label: 'Router', client: 'r1', mine: true, options: {} };
const hosts = [
  router,
  { id: 2, label: 'Desk', mine: true, options: { mac: 'aa:bb:cc:dd:ee:ff', wake_via: 'r1' } },
  { id: 3, label: 'Shared Desk', mine: false, options: { wake_via: 'r1' } },
  { id: 4, label: 'NAS', mine: true, options: { wake_via: 'other' } },
];
const devices = [{ id: 7, name: 'Studio', wake_via: 'r1' }, { id: 8, name: 'Laptop', wake_via: null }];

test('Delete names what wakes through the host: your hosts, then your computers', () => {
  assert.deepEqual(wakingThrough(router, hosts, devices), ['Desk', 'Studio']);
});

test('nothing for a host nothing wakes through, or one with no client id', () => {
  assert.deepEqual(wakingThrough(hosts[3], hosts, devices), []);
  assert.deepEqual(wakingThrough({ id: 9, label: 'New', options: {} }, hosts, devices), []);
});

// The app says "deleted from the web console too" only for a host that's
// there (host_delete.dart); the web says "from the app too" only where the
// person's app keeps the list in step, else plainly that it can't be undone.
test('Delete says the app loses it too only where the app syncs the list', async () => {
  const { readFileSync } = await import('node:fs');
  const page = readFileSync(new URL('../src/pages/Computers.svelte', import.meta.url), 'utf8');
  assert.match(page, /\{synced \? t\('computersDeleteHostBody'\) : t\('computersDeleteHostBodyLocal'\)\}/);
});
