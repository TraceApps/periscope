// node --test: whose a card's computer or host is, as the app's
// owner_line.dart says it (test/owner_line_test.dart, same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { computerOwnerLine, hostOwnerLine } from '../src/lib/owner.js';

test('a server computer: help session, shared with me, an admin\'s view, mine shared', () => {
  assert.equal(computerOwnerLine({ temporary: true, mine: true, owner: 'Jo' }), 'Help session for Jo');
  assert.equal(computerOwnerLine({ mine: false, manage: false, owner: 'Jo' }), 'Shared by Jo');
  assert.equal(computerOwnerLine({ mine: false, manage: true, owner: 'Jo' }), 'Belongs to Jo');
  assert.equal(computerOwnerLine({ sharedWith: 1, owner: 'Me' }), 'Shared with 1 person');
  assert.equal(computerOwnerLine({ sharedWith: 3, owner: 'Me' }), 'Shared with 3 people');
  assert.equal(computerOwnerLine({ owner: 'Me' }), null);
});

test('a saved host: shared with me, mine with everyone or people', () => {
  assert.equal(hostOwnerLine({ sharedBy: 'Jo' }), 'Shared by Jo');
  assert.equal(hostOwnerLine({ everyone: true, people: 2 }), 'Shared with everyone');
  assert.equal(hostOwnerLine({ people: 2 }), 'Shared with 2 people');
  assert.equal(hostOwnerLine({ sharedOut: true }), 'Shared');
  assert.equal(hostOwnerLine({}), null);
});
