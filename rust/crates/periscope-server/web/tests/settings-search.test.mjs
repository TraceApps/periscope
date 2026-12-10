// Settings' search finds sections as the app's does (settings_screen.dart
// _matchesWords): every word typed starts a word of the section's name or
// its other words.
import test from 'node:test';
import assert from 'node:assert/strict';
import { matchesWords, matchSections } from '../src/lib/settings-search.js';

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
