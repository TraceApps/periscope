// The same cases as test/plain_http_test.dart.
import test from 'node:test';
import assert from 'node:assert/strict';
import { sendsInTheClear } from '../src/lib/plain-http.js';

test('http:// to the internet is in the clear; to a home network or https it is not', () => {
  assert.equal(sendsInTheClear('http://203.0.113.5:28740'), true);
  assert.equal(sendsInTheClear('http://periscope.example.com'), true);
  assert.equal(sendsInTheClear('HTTP://198.51.100.9'), true);
  assert.equal(sendsInTheClear('http://[2001:db8::1]:28740'), true);
  for (const a of ['http://127.0.0.1:28740', 'http://localhost:28740', 'http://192.168.1.20:28740', 'http://10.1.2.3', 'http://172.20.0.4', 'http://169.254.10.10',
    'http://100.101.102.103', 'http://[fd12:3456::1]', 'http://[::1]:28740', 'http://nas:28740', 'http://periscope.local', 'http://box.home.arpa', 'http://desk.tail1234.ts.net']) {
    assert.equal(sendsInTheClear(a), false, a);
  }
  assert.equal(sendsInTheClear('https://203.0.113.5'), false);
  assert.equal(sendsInTheClear('203.0.113.5:28740'), false);
  assert.equal(sendsInTheClear('http://'), false);
});
