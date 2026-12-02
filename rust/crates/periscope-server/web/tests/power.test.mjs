// node --test: what Power can ask of a computer's agent, as the app's
// agentPowerFor (test/power_test.dart holds the same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { agentPowerFor } from '../src/lib/power.js';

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
