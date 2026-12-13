// Back to the invite once signed in, and never to another site: the same
// cases as the server's (design/return-path-cases.json, auth.rs).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pendingReturn, returnPath, takeReturn } from '../src/lib/return-path.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/return-path-cases.json', import.meta.url), 'utf8'));

test('a page here only', () => {
  for (const [given, want] of cases.cases) assert.equal(returnPath(given), want, JSON.stringify(given));
  assert.equal(returnPath(null), null);
});

test('kept through sign-in, then gone', () => {
  const kept = new Map();
  const store = { getItem: (k) => kept.get(k) ?? null, setItem: (k, v) => kept.set(k, v), removeItem: (k) => kept.delete(k) };
  assert.equal(pendingReturn('?next=%2Fconnect%2F7%3Finvite%3Dab12', store), '/connect/7?invite=ab12');
  // Back from a provider that said no: the query's gone, the way back isn't.
  assert.equal(pendingReturn('?sso_error=No', store), '/connect/7?invite=ab12');
  assert.equal(takeReturn(store), '/connect/7?invite=ab12');
  assert.equal(takeReturn(store), null);
  // Another site is never kept.
  assert.equal(pendingReturn('?next=%2F%2Fevil.example', store), null);
  assert.equal(takeReturn(store), null);
});
