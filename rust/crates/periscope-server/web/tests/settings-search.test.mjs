// Settings' search finds sections as the app's does (settings_screen.dart
// _matchesWords): every word typed starts a word of the section's name or
// its other words.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { matchesWords, matchSections, settingNames } from '../src/lib/settings-search.js';

const sections = [
  { id: 'appearance', title: 'Appearance', words: 'theme dark light accent' },
  { id: 'desktop', title: 'Remote Desktop', words: 'rdp vnc clipboard keyboard' },
  { id: 'wake', title: 'Wake', words: 'wol magic packet router' },
];

test('a word matches the start of a word, case aside', () => {
  assert.ok(matchesWords('DARK', 'theme dark light'));
  assert.ok(matchesWords('clip', 'rdp, clipboard'));
  assert.ok(!matchesWords('board', 'clipboard'));
  assert.ok(matchesWords('remote desk', 'Remote Desktop'));
  assert.ok(!matchesWords('remote wake', 'Remote Desktop'));
});

test('nothing typed finds every section; a word finds its sections in order', () => {
  assert.deepEqual(matchSections(sections, '  ').map((s) => s.id), ['appearance', 'desktop', 'wake']);
  assert.deepEqual(matchSections(sections, 'router').map((s) => s.id), ['wake']);
  assert.deepEqual(matchSections(sections, 'k').map((s) => s.id), ['desktop']);
  assert.deepEqual(matchSections(sections, 'zzz'), []);
});

// Each section's settings are found by the names its card shows (Pure Black,
// Video Codec and the rest once found nothing).
test('every setting a card shows is found by its name', () => {
  const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), 'utf8');
  const english = JSON.parse(readFileSync(new URL('../../../../../lib/l10n/app_en.arb', import.meta.url), 'utf8'));
  const labels = (s) => [...s.matchAll(/class="label"[^>]*>\{t\('(\w+)'\)/g)].map((m) => m[1]);
  const cards = { appearance: 'AppearanceCard', wake: 'WakeSettingsCard', desktop: 'RemoteDesktopCard', terminal: 'TerminalCard' };
  for (const [id, card] of Object.entries(cards)) {
    const shown = labels(src(`lib/${card}.svelte`));
    assert.ok(shown.length, card);
    for (const key of shown) {
      assert.ok(settingNames(id, true).includes(key), `${card}: add ${key} to settingNames`);
    }
  }
  const support = src('pages/BrowserSettings.svelte');
  for (const [, key] of support.matchAll(/title: t\('(support\w+)'\)/g)) assert.ok(settingNames('support').includes(key), key);
  for (const id of ['appearance', 'wake', 'desktop', 'terminal', 'trusted', 'support', 'about']) {
    for (const key of settingNames(id, true)) {
      assert.ok(english[key], key);
      const one = [{ id, title: '', words: settingNames(id, true).map((k) => english[k]).join(' ') }];
      assert.equal(matchSections(one, english[key]).length, 1, english[key]);
    }
  }
  // A touch screen's rows only where they show.
  assert.ok(!settingNames('desktop').includes('settingsMagnifier'));
});
