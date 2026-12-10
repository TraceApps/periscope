// Account's phone editors (name, password): widening past 760 closes the
// dialog, its form now in the card with what was typed (two would share
// the fields' ids and the strength meter); Cancel on a phone takes what
// was typed with it. The app's Account rebuilds one way or the other from
// its width, its dialogs' fields their own (test/manage_screens_test.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../src/pages/Account.svelte', import.meta.url), 'utf8');

test('widening closes a phone editor', () => {
  assert.match(page, /\$effect\(\(\) => \{ if \(!narrow\.on\) editing = null; \}\);/);
});

test('Cancel on a phone clears what was typed', () => {
  const end = page.slice(page.indexOf('function endEditing()'), page.indexOf('editing = null;\n  }', page.indexOf('function endEditing()')));
  assert.match(end, /if \(editing === 'password'\) \{ current = password = again = ''; passwordError = ''; \}/);
  assert.match(end, /if \(editing === 'name'\) name = user\.name;/);
  assert.equal(page.match(/onClose=\{endEditing\}/g)?.length, 2);
  assert.doesNotMatch(page, /onClose=\{\(\) => \(editing = null\)\}/);
});
