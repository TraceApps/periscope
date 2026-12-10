// node --test: the admin pages' words, as the app's admin_words.dart puts
// them (test/admin_words_test.dart expects the same).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { personLine, deployInfo, deployState, activityExtras } from '../src/lib/admin-words.js';

const now = Date.UTC(2026, 11, 10, 12, 0, 0);
const sec = now / 1000;

test('a person on a phone: username, computers, when they were last about', () => {
  assert.equal(personLine({ username: 'vic', computers: 0, last_active: null }, now), 'vic, 0 computers, Last active never');
  assert.equal(personLine({ username: 'rig', computers: 1, last_active: sec - 300 }, now), 'rig, 1 computer, Last active 5 min ago');
  assert.equal(personLine({ username: 'jo', computers: 3, last_active: sec - 10 }, now), 'jo, 3 computers, Last active just now');
});

test('a computer whose version is not known says so, never "version ?"', () => {
  const d = { label: 'Linux x86_64', version: null, state: 'unknown', online: false };
  assert.equal(deployInfo(d), 'Linux x86_64');
  assert.equal(deployState(d), 'Version unknown, offline');
  assert.equal(`${deployInfo(d)} · ${deployState(d)}`, 'Linux x86_64 · Version unknown, offline');
});

test('a known version reads with its state and when an update happens', () => {
  assert.equal(deployInfo({ label: 'Linux x86_64', version: '1.0.0' }), 'Linux x86_64, version 1.0.0');
  assert.equal(deployState({ version: '1.0.0', state: 'behind', online: true, in_use: true }), 'Out of Date, after the session');
  assert.equal(deployState({ version: '1.0.0', state: 'current', online: true }), 'Up to Date');
  assert.equal(deployState({ version: '1.0.0', state: 'no-build', online: false }), 'No Build on This Server, offline');
  assert.equal(deployState({ version: '1.0.0', state: 'unknown', online: true }), 'Not Known Yet');
});

test('an Activity row\'s extras: Undone, From, then the time', () => {
  assert.deepEqual(activityExtras({ undone: true, ip: '192.0.2.4' }, '1:32 AM'), ['Undone', 'from 192.0.2.4', '1:32 AM']);
  assert.deepEqual(activityExtras({}, '1:32 AM'), ['1:32 AM']);
});

test("a deploy key's group allows what the server does (1 to 40 characters, devices.rs)", async () => {
  const { readFileSync } = await import('node:fs');
  const src = readFileSync(new URL('../src/pages/Deploy.svelte', import.meta.url), 'utf8');
  assert.match(src, /id="key-group"[^>]*maxlength="40"/);
});

test('Server: tabs on a wide page, a list of pages narrower (the app\'s 920), the policy as choice cards, Format a dropdown', async () => {
  const { readFileSync } = await import('node:fs');
  const page = readFileSync(new URL('../src/pages/ServerSettings.svelte', import.meta.url), 'utf8');
  assert.match(page, /const listed = \$derived\(width < 920\)/);
  assert.match(page, /<ChoiceCards legend=\{t\('adminPolicy'\)\}/);
  // A phone's rows open their editor.
  assert.match(page, /<EmailSettings bare /);
  assert.match(page, /<AlertSettings bare /);
  const alerts = readFileSync(new URL('../src/lib/AlertSettings.svelte', import.meta.url), 'utf8');
  assert.match(alerts, /<Select id="alert-format"/);
  assert.doesNotMatch(alerts, /Segmented/);
});
