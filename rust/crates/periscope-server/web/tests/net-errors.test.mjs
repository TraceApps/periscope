// node --test: network errors in plain words, as the app's net_errors.dart
// words them (test/net_errors_test.dart has the same cases).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { describeNetworkError } from '../src/lib/net-errors.js';

const d = (e) => describeNetworkError(e, '198.51.100.2', 2222);

test('refused, from the Rust core', () => {
  assert.match(d('could not connect to 198.51.100.2:2222: Connection refused (os error 111)'), /Nothing answered on port 2222 at 10\.0\.2\.2/);
});

test('timeouts, and the server giving up', () => {
  assert.match(d('connection timed out (os error 110)'), /didn't answer/);
  assert.match(d("198.51.100.2:2222 didn't answer in time."), /10\.0\.2\.2:2222 didn't answer\. It may be asleep/);
});

test('an agent reached, then cut off by a router', () => {
  assert.match(d('the agent at 192.0.2.4:28740 was reached, but the connection stopped after its first packets'), /a router on the way drops the rest/);
});

test('names that do not resolve, no route, reset', () => {
  assert.match(d('failed to lookup address information: Name or service not known'), /Couldn't find 10\.0\.2\.2/);
  assert.match(d('No route to host (os error 113)'), /no route to 10\.0\.2\.2 from here/);
  assert.match(d('Connection reset by peer (os error 104)'), /closed the connection as it opened/);
});

test('anything else is left as it is', () => {
  assert.equal(d('The host refused that sign-in.'), null);
  assert.equal(d(''), null);
});
