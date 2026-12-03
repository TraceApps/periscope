// node --test: a generated passphrase, as the app's recovery_key_test expects.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKey, MIN_BACKUP_PASSPHRASE } from '../src/lib/recovery-key.js';

test('a generated passphrase is five groups of five, none misread', () => {
  const key = generateKey();
  assert.match(key, /^[A-HJKMNP-Z2-9]{5}(-[A-HJKMNP-Z2-9]{5}){4}$/);
  assert.notEqual(generateKey(), key);
  assert.ok(key.length >= MIN_BACKUP_PASSPHRASE);
});
