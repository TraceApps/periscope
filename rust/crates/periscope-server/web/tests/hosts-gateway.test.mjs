// node --test: asking whether saved hosts are on stops where asking again
// only fails again, and Add Host says what's true while it can't be added.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { gatewayRetryIn, addHostWords } from '../src/lib/hosts-gateway.js';

test('asked again, sooner then less often, except signed out or not allowed', () => {
  assert.equal(gatewayRetryIn({ status: 500 }, 0), 2000);
  assert.equal(gatewayRetryIn(new Error('offline'), 3), 16000);
  assert.equal(gatewayRetryIn({ status: 502 }, 10), 30000);
  assert.equal(gatewayRetryIn({ status: 401 }, 0), null);
  assert.equal(gatewayRetryIn({ status: 403 }, 2), null);
});

test("Add Host's words while it can't be used", () => {
  assert.equal(addHostWords(true, '', false), 'An RDP, VNC or SSH machine, with nothing to install.');
  // Not known yet: never the "available" words on a button that's off.
  assert.equal(addHostWords(null, '', true), 'Checking');
  assert.equal(addHostWords(null, 'Couldn\'t reach the server.', true), 'Couldn\'t reach the server.');
  assert.equal(addHostWords(false, '', true), 'Turn on the web terminal in Server > Features to add RDP, VNC and SSH machines.');
  assert.equal(addHostWords(false, '', false), 'An admin can turn on RDP, VNC and SSH machines here.');
});
