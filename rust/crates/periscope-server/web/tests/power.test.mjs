// node --test: what Power can ask of a computer's agent, as the app's
// agentPowerFor (test/power_test.dart holds the same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { agentPowerFor, computerPowerHost, powerFailureText, powerRouteFor } from '../src/lib/power.js';

test('an agent that knows Power does all three, whatever it runs as', () => {
  assert.equal(agentPowerFor({ online: true, power: true, runs_as: 'service' }), 'all');
  assert.equal(agentPowerFor({ online: true, power: true, runs_as: 'person' }), 'all');
});

test('an agent from before Power: a service one still restarts, another is told to update', () => {
  assert.equal(agentPowerFor({ online: true, power: false, runs_as: 'service' }), 'restart');
  assert.equal(agentPowerFor({ online: true, runs_as: 'person' }), 'old');
  assert.equal(agentPowerFor({ online: true }), 'old');
});

test('a computer that is not connected cannot be asked', () => {
  assert.equal(agentPowerFor({ online: false, power: true, runs_as: 'service' }), 'offline');
  assert.equal(agentPowerFor(null), 'offline');
});

// An SSH login saved at the server's own address (the address a computer
// reaches through it) is the server's machine: never the way to power a
// computer (the app's tests: manage_screens_test.dart, Power group).
test("a computer's SSH way is only ever at its own address on its network", () => {
  const box = { id: 1, label: 'Server Box', protocol: 'ssh', address: 'srv.example', port: 22 };
  const own = { id: 2, label: 'Desk SSH', protocol: 'ssh', address: '192.0.2.5', port: 22 };
  const desk = { id: 7, name: 'Desk', online: false, power: true };
  const page = { address: 'srv.example', machine: { addresses: [{ kind: 'wired', address: '192.0.2.5', mac: 'aa:bb:cc:dd:ee:ff' }] } };
  const host = computerPowerHost(desk, page);
  assert.equal(host.address, '192.0.2.5');
  assert.equal(powerRouteFor([box, own], host)?.label, 'Desk SSH');
  // No address of its own (its page unread, or nothing reported): no way,
  // not the address it reaches the server from.
  for (const none of [computerPowerHost(desk), computerPowerHost(desk, { address: 'srv.example', machine: {} })]) {
    assert.equal(none.address, '');
    assert.equal(powerRouteFor([box, own], none), null);
  }
});

// The same cases as test/power_test.dart.
test("a refusal over SSH: that it wasn't accepted, then what the system said", () => {
  const failed = "Desk didn't accept the request.";
  assert.equal(powerFailureText(failed, 'Failed to suspend system: Access denied'), "Desk didn't accept the request. Failed to suspend system: Access denied");
  assert.equal(powerFailureText(failed, ''), failed);
  assert.equal(powerFailureText(failed, '  \n'), failed);
  assert.equal(powerFailureText(failed, null), failed);
});
