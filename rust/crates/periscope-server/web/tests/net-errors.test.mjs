// node --test: network errors in plain words, as the app's net_errors.dart
// words them (test/net_errors_test.dart has the same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { describeNetworkError } from '../src/lib/net-errors.js';

const d = (e) => describeNetworkError(e, '198.51.100.2', 2222);

test('refused, from the Rust core', () => {
  assert.match(d('could not connect to 198.51.100.2:2222: Connection refused (os error 111)'), /Nothing answered on port 2222 at 198\.51\.100\.2/);
});

test('timeouts, and the server giving up', () => {
  assert.match(d('connection timed out (os error 110)'), /didn't answer/);
  assert.match(d("198.51.100.2:2222 didn't answer in time."), /198\.51\.100\.2:2222 didn't answer\. It may be asleep/);
});

test('an agent reached, then cut off by a router', () => {
  assert.match(d('the agent at 203.0.113.40:28740 was reached, but the connection stopped after its first packets'), /a router on the way drops the rest/);
});

test('names that do not resolve, no route, reset', () => {
  assert.match(d('failed to lookup address information: Name or service not known'), /Couldn't find 198\.51\.100\.2/);
  assert.match(d('No route to host (os error 113)'), /no route to 198\.51\.100\.2 from here/);
  assert.match(d('Connection reset by peer (os error 104)'), /closed the connection as it opened/);
});

test('anything else is left as it is', () => {
  assert.equal(d('The host refused that sign-in.'), null);
  assert.equal(d(''), null);
});

test('an RDP failure code in plain words, as the app words it', async () => {
  const { describeRdpError } = await import('../src/lib/net-errors.js');
  assert.match(describeRdpError('nla-required', 'Desk'), /^Desk requires NLA \(Network Level Authentication\)\. Set Authentication to Automatic or NLA/);
  assert.match(describeRdpError('wrong-password', 'Desk'), /^Desk turned down the username or password/);
  assert.match(describeRdpError('gateway-sign-in', 'Desk'), /Gateway turned down the sign-in for Desk/);
  // Every code the RDP crate sends has words (periscope-rdp failure.rs).
  for (const code of ['nla-required', 'tls-required', 'old-security-only', 'entra-required', 'client-certificate', 'no-server-certificate', 'wrong-password', 'password-expired', 'account-locked', 'account-disabled', 'not-allowed', 'licensing', 'tls', 'gateway', 'gateway-sign-in', 'gateway-denied', 'gateway-unreachable']) {
    assert.ok(describeRdpError(code, 'Desk')?.includes('Desk'), code);
  }
  assert.equal(describeRdpError('ended-other-connection', 'Desk'), 'Someone else connected to Desk, which ended this session.');
  for (const code of ['ended-other-connection', 'ended-idle', 'ended-time-limit', 'ended-signed-out', 'ended-by-admin', 'ended-shutdown']) {
    assert.ok(describeRdpError(code, 'Desk')?.includes('Desk'), code);
  }
  assert.equal(describeRdpError(null, 'Desk'), null);
  assert.equal(describeRdpError('something-new', 'Desk'), null);
});

test('only a machine that says nothing may be asleep (the app has the same cases)', async () => {
  const { mayBeAsleep } = await import('../src/lib/net-errors.js');
  assert.equal(mayBeAsleep('could not connect: Connection timed out (os error 110)'), true);
  assert.equal(mayBeAsleep('No route to host (os error 113)'), true);
  // The server's own words when a host says nothing (gateway.rs).
  assert.equal(mayBeAsleep("192.0.2.5:22 didn't answer in time."), true);
  // Refused means it's awake, with nothing on that port; a name that
  // doesn't resolve isn't a sleeping machine either, nor an agent cut short.
  assert.equal(mayBeAsleep('Connection refused (os error 111)'), false);
  assert.equal(mayBeAsleep('Failed host lookup: nas.lan'), false);
  assert.equal(mayBeAsleep('the agent at 192.0.2.4:28740 was reached, but the connection stopped after its first packets'), false);
  assert.equal(mayBeAsleep(''), false);
  assert.equal(mayBeAsleep(null), false);
});
