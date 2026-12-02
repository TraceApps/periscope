// The same cases as test/signed_in_test.dart: one sign-in reads the same in
// the web console and the app.
import test from 'node:test';
import assert from 'node:assert/strict';
import { deviceName, deviceLines, deviceIcon } from '../src/lib/signed-in.js';

const now = Date.UTC(2026, 11, 2, 12, 0, 0);
const at = (secondsAgo) => Math.floor(now / 1000) - secondsAgo;

test('a sign-in is named by its browser or app and its system', () => {
  assert.equal(deviceName({ client: 'Firefox', system: 'Linux' }), 'Firefox on Linux');
  assert.equal(deviceName({ client: 'Periscope', system: 'Android', app: true }), 'Periscope on Android');
  assert.equal(deviceName({ client: 'Periscope', system: null }), 'Periscope');
  assert.equal(deviceName({ client: null, system: 'Windows' }), 'Windows');
  // From before these were kept.
  assert.equal(deviceName({ client: null, system: null }), 'Unknown device');
  assert.equal(deviceName({}), 'Unknown device');
});

test('its lines say when it was used and made, and leave out what is not known', () => {
  assert.deepEqual(
    deviceLines({ used: at(300), address: '203.0.113.7', created: at(7200) }, now),
    ['Last used: 5 min ago, from 203.0.113.7', 'Signed in: 2 h ago'],
  );
  assert.deepEqual(deviceLines({ used: at(10), address: null, created: null }, now), ['Last used: Just now']);
  assert.deepEqual(deviceLines({ used: null, address: null, created: null }, now), []);
});

test('a browser, a phone and a computer each have their picture', () => {
  assert.equal(deviceIcon({ app: false, system: 'Android' }), 'browser');
  assert.equal(deviceIcon({ app: true, system: 'Android' }), 'device-mobile');
  assert.equal(deviceIcon({ app: true, system: 'iOS' }), 'device-mobile');
  assert.equal(deviceIcon({ app: true, system: 'Linux' }), 'laptop');
});
