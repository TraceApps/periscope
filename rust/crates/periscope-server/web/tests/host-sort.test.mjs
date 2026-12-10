// Computers' order, the same cases as the app's (design/host-sort-cases.json,
// test/host_sort_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { sortMachines } from '../src/lib/host-sort.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/host-sort-cases.json', import.meta.url), 'utf8'));

for (const [sort, want] of Object.entries(cases.sorts)) {
  test(`Computers by ${sort}: favorites first, then ${sort}, then by name`, () => {
    assert.deepEqual(sortMachines(cases.machines, sort).map((m) => m.name), want);
  });
}
