// The terminal's color schemes: Periscope's own cursor follows the page's
// accent, as the app's terminalColors follows the app's; the others keep
// their published palettes.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { THEMES, themeFor } from '../src/lib/terminal-themes.js';

test("Periscope's cursor is the accent", () => {
  assert.equal(themeFor('periscope', '#5aa9ff').cursor, '#5aa9ff');
  assert.equal(themeFor('periscope').cursor, THEMES.periscope.theme.cursor);
});

test('the other schemes keep their own cursor', () => {
  for (const key of Object.keys(THEMES).filter((k) => k !== 'periscope')) {
    assert.equal(themeFor(key, '#5aa9ff').cursor, THEMES[key].theme.cursor, key);
  }
});

test('an unknown scheme falls back to Periscope', () => {
  assert.equal(themeFor('gone').background, THEMES.periscope.theme.background);
});
