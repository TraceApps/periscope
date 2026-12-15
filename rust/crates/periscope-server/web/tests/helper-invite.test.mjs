// Invite a Helper links read the same as the app reads them
// (design/helper-invite-cases.json, test/helper_invite_link_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { helperInvite, inviteOutcome, sameServer } from '../src/lib/helper-invite.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/helper-invite-cases.json', import.meta.url), 'utf8'));

test('a link read, on its own or in a message', () => {
  for (const [given, want] of cases.parse) assert.deepEqual(helperInvite(given), want, JSON.stringify(given));
  assert.equal(helperInvite(null), null);
});

test('this server, by any of its addresses', () => {
  for (const [base, addresses, want] of cases.same) assert.equal(sameServer(base, addresses), want, JSON.stringify([base, addresses]));
});

test("what's shown for the server's answer", () => {
  for (const [answer, want] of cases.outcome) assert.equal(inviteOutcome(answer), want, JSON.stringify(answer));
});
