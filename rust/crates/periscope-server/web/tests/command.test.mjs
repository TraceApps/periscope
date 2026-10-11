// The same cases the app's bar is held to (design/command-cases.json).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { matchCommand, looksLikeAddress } from '../src/lib/command.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/command-cases.json', import.meta.url), 'utf8'));

for (const c of cases.cases) {
  test(`"${c.q}" finds ${c.expect.length ? c.expect.join(', ') : 'nothing'}`, () => {
    const got = matchCommand(c.q, cases.targets).slice(0, c.expect.length || 99).map((m) => `${m.verb}:${m.target.id}`);
    assert.deepEqual(got, c.expect);
  });
}

test('addresses are told from searches', () => {
  for (const a of cases.addresses.yes) assert.equal(looksLikeAddress(a), true, a);
  for (const a of cases.addresses.no) assert.equal(looksLikeAddress(a), false, a);
});
