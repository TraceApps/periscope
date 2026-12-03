// The same cases as test/sso_test.dart (design/sso-cases.json): a single
// sign-on provider reads the same in the web console and the app.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { SSO_PRESETS, presetExample, nameAfterPick, ssoSummary } from '../src/lib/sso.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/sso-cases.json', import.meta.url), 'utf8'));

test('the Provider choices and their example addresses', () => {
  assert.deepEqual(SSO_PRESETS, cases.presets);
  for (const [name, example] of cases.presets) assert.equal(presetExample(name), example);
  assert.equal(presetExample(''), 'https://');
});

test('choosing one names the button after it, until the name is changed', () => {
  for (const c of cases.pick) assert.equal(nameAfterPick(c.name, c.preset), c.expect, JSON.stringify(c));
});

test('a provider row sums it up', () => {
  for (const c of cases.summary) assert.equal(ssoSummary(c.provider), c.expect, JSON.stringify(c));
});
