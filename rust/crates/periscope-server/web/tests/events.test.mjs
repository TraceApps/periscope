// node --test: Activity lines, as the app's describeEvent words them
// (test/controller_support_events_test.dart expects the same).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { describe } from '../src/lib/events.js';

const line = (kind, detail) => describe({ kind, actor: 'Jay', device: 'WIN-DESKTOP', detail }).text;

test('a computer kept after being helped says so, not that its helper added it', () => {
  assert.equal(line('device_kept', {}), 'WIN-DESKTOP kept Periscope Agent after being helped, for Jay');
});

test('a session ending names who stopped using what', () => {
  assert.equal(line('session_end', { viewer: 'Jo', seconds: 300 }), 'Jo stopped using WIN-DESKTOP, after 5 min');
});

test('a failure with no reason ends at the failure, not a colon', () => {
  assert.equal(line('controller_support_failed', { why: null }), 'Installing controller support on WIN-DESKTOP failed.');
  assert.equal(line('agent_update_failed', { why: '' }), 'The update of WIN-DESKTOP failed.');
  assert.equal(line('controller_support_failed', { why: 'declined' }), 'Installing controller support on WIN-DESKTOP failed: declined');
});

test('Power through a computer\'s agent reads as Power over SSH does, and a late failure says so', () => {
  assert.equal(line('computer_power', { action: 'sleep' }), 'Jay put WIN-DESKTOP to sleep');
  assert.equal(line('computer_power', { action: 'restart' }), 'Jay restarted WIN-DESKTOP');
  assert.equal(line('computer_power', { action: 'shutdown' }), 'Jay shut down WIN-DESKTOP');
  assert.equal(line('computer_power', { action: 'sleep', answered: false }), 'Jay asked WIN-DESKTOP to go to sleep; it went offline before answering');
  assert.equal(line('computer_power', { action: 'shutdown', answered: false }), 'Jay asked WIN-DESKTOP to shut down; it went offline before answering');
  assert.equal(line('computer_power_failed', { action: 'sleep', why: 'Access denied' }), "WIN-DESKTOP said yes to a power request, then couldn't carry it out: Access denied");
  assert.equal(line('computer_power_failed', { action: 'sleep', why: '' }), "WIN-DESKTOP said yes to a power request, then couldn't carry it out");
});
