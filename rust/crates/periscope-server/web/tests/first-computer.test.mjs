// Add This Computer asks after its link every 2 s only while someone can
// see the page: not in a hidden tab, as the app's waits in the background
// and under another place (test/manage_screens_test.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const page = readFileSync(new URL('../src/lib/FirstComputer.svelte', import.meta.url), 'utf8');

test('the 2 s look waits while the tab is hidden', () => {
  const every = page.slice(page.indexOf('const every = setInterval('), page.indexOf('}, 2000);'));
  assert.match(every, /if \(document\.hidden\) return;/);
});
