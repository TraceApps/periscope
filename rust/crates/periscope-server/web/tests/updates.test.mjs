// node --test: what a computer's card says while its agent is behind, as
// the app's agentBadge says it (test/agent_update_test.dart, same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { agentBadge, updateRunning, updateStatus } from '../src/lib/updates.js';

const pc = (more = {}) => ({ agent: 'behind', online: true, viewer: null, agent_version: '1.0.0-dev13', update: null, ...more });

test('a current agent has no badge', () => {
  assert.equal(agentBadge(pc({ agent: 'current' }), { admin: true }), null);
});

test('an admin gets Update, with the version it has', () => {
  assert.deepEqual(agentBadge(pc(), { admin: true }), { text: 'Update Agent', tip: 'Update Periscope Agent (Now 1.0.0-dev13)', action: 'update' });
  assert.deepEqual(agentBadge(pc({ agent_version: null }), { admin: true }), { text: 'Update Agent', tip: 'Update Periscope Agent', action: 'update' });
});

test('anyone else sees Out of Date, and who can update it', () => {
  assert.deepEqual(agentBadge(pc(), { admin: false }), { text: 'Out of Date', tip: 'An admin can update it.', action: null });
  assert.deepEqual(agentBadge(pc({ online: false }), { admin: true }), { text: 'Out of Date', tip: "It can be updated when it's online.", action: null });
});

test('pressed a moment ago: Updating, after the session when someone is in it', () => {
  assert.deepEqual(agentBadge(pc(), { admin: true, updating: true }), { text: 'Updating…', tip: null, action: null });
  assert.deepEqual(agentBadge(pc({ viewer: 'Jo' }), { admin: true, updating: true }), { text: 'Updating after the session…', tip: null, action: null });
});

test('the agent saying how it goes, then a failure to try again', () => {
  assert.deepEqual(agentBadge(pc({ update: { state: 'downloading', percent: 40 } }), { admin: true }), { text: 'Downloading the update 40%', tip: null, action: null });
  assert.deepEqual(agentBadge(pc({ update: { state: 'failed', detail: 'No space left.' } }), { admin: true, updating: true }),
    { text: 'Update Failed: Try Again', tip: 'No space left. Click to try again.', action: 'retry' });
  // Someone who isn't an admin reads the failure, with nothing to press.
  assert.deepEqual(agentBadge(pc({ update: { state: 'failed', detail: 'No space left.' } })), { text: 'Update failed', tip: null, action: null });
});

test('an update runs while the agent says so, or just after it was asked for', () => {
  assert.equal(updateRunning(pc(), false), false);
  assert.equal(updateRunning(pc(), true), true);
  assert.equal(updateRunning(pc({ update: { state: 'installing' } }), false), true);
  assert.equal(updateRunning(pc({ update: { state: 'failed' } }), true), false);
});

test('progress words', () => {
  assert.equal(updateStatus({ state: 'sent' }).text, 'Update sent, waiting for it to start…');
  assert.equal(updateStatus(null), null);
});
