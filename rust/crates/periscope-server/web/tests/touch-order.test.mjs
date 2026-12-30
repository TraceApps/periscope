// Settings > Remote Desktop's touch choices come in the same order in the
// web console as in the app's Touch group (settings_screen.dart _input).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const KEYS = ['settingsTouchMode', 'settingsPointerSpeed', 'settingsMagnifier', 'settingsNaturalScroll', 'settingsShowKeyBar'];

// Where each key first appears in [text], in the order they appear.
function order(text) {
  return KEYS.map((k) => [k, text.indexOf(k)]).filter(([, at]) => at >= 0).sort((a, b) => a[1] - b[1]).map(([k]) => k);
}

test('the touch choices are in the app\'s order', () => {
  const web = readFileSync(new URL('../src/lib/RemoteDesktopCard.svelte', import.meta.url), 'utf8');
  const touch = web.slice(web.indexOf('{#if touchScreen}'));
  const dart = readFileSync(new URL('../../../../../lib/features/settings/settings_screen.dart', import.meta.url), 'utf8');
  const input = dart.slice(dart.indexOf('List<Widget> _input('), dart.indexOf('settingsKeyboard', dart.indexOf('List<Widget> _input(')));
  assert.deepEqual(order(input), KEYS);
  assert.deepEqual(order(touch), KEYS);
});

test('the rest of Remote Desktop is in the app\'s order', () => {
  const keys = ['settingsVideoCodec', 'statsShow', 'sessionFollowCursor', 'sessionFollowFocus', 'settingsShareClipboard', 'settingsChooseSendFolder', 'settingsChooseSaveFolder'];
  const at = (text) => keys.map((k) => [k, text.search(new RegExp(`${k}\\b`))]).sort((a, b) => a[1] - b[1]).map(([k]) => k);
  const web = readFileSync(new URL('../src/lib/RemoteDesktopCard.svelte', import.meta.url), 'utf8');
  const dart = readFileSync(new URL('../../../../../lib/features/settings/settings_screen.dart', import.meta.url), 'utf8');
  const start = dart.indexOf('List<Widget> _desktop(');
  assert.ok(start > 0);
  assert.deepEqual(at(web.slice(web.indexOf('<section'))), keys);
  assert.deepEqual(at(dart.slice(start, dart.indexOf('List<Widget> _input('))), keys);
});
