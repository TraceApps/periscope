// node --test: what a snippet types, as the app's Snippet.payload
// (test/snippets_test.dart uses the same input).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { payload } from '../src/lib/snippet.js';

test('a snippet that runs ends with Enter; lines use terminal line ends', () => {
  assert.equal(payload({ command: 'cd /srv\r\nls -la', run: true }), 'cd /srv\rls -la\r');
  assert.equal(payload({ command: 'git commit -m "', run: false }), 'git commit -m "');
  assert.equal(payload({ command: 'a\nb', run: false }), 'a\rb');
});
