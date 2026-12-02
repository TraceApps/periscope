// node --test: a pasted address splits into the editor's fields as the
// app's does (test/host_editor_close_test.dart holds the same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pastedAddress } from '../src/lib/pasted-address.js';

test('what counts as a pasted address with more than an address in it', () => {
  const a = pastedAddress('jay@desk.lan:2222');
  assert.deepEqual([a.target.address, a.target.port, a.target.username, a.named], ['desk.lan', 2222, 'jay', false]);
  const b = pastedAddress('ssh://desk.lan');
  assert.deepEqual([b.target.address, b.target.protocol, b.named], ['desk.lan', 'ssh', true]);
  // A port says where, not what kind: the editor's own choice stays.
  assert.equal(pastedAddress('192.0.2.5:3389').named, false);
  assert.equal(pastedAddress('[fe80::1]:22').target.address, 'fe80::1');
  // A plain address is left alone, an IPv6 one too.
  assert.equal(pastedAddress('192.0.2.5'), null);
  assert.equal(pastedAddress('desk.lan'), null);
  assert.equal(pastedAddress('fe80::1'), null);
  assert.equal(pastedAddress('not an address'), null);
  assert.equal(pastedAddress('desk:notaport'), null);
});
