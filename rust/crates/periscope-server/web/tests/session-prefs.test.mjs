// node --test: a session's choices in this browser, with the app's defaults
// (lib/core/settings/settings_store.dart: confirmDisconnect false,
// pointerSpeed 1.0 within 0.5 to 2, magnifier and naturalScroll true), under
// the keys the agent's viewer reads too.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { KEYS, confirmDisconnect, pointerSpeed, magnifier, naturalScroll, shareClipboard, followCursor, followFocus } from '../src/lib/session-prefs.js';

test('the app\'s defaults when nothing is kept', () => {
  assert.equal(confirmDisconnect(null), false);
  assert.equal(pointerSpeed(null), 1);
  assert.equal(magnifier(null), true);
  assert.equal(naturalScroll(null), true);
});

test('what was kept', () => {
  assert.equal(confirmDisconnect('1'), true);
  assert.equal(confirmDisconnect('0'), false);
  assert.equal(pointerSpeed('1.5'), 1.5);
  assert.equal(pointerSpeed('9'), 2);
  assert.equal(pointerSpeed('0.1'), 0.5);
  assert.equal(pointerSpeed('fast'), 1);
  assert.equal(magnifier('0'), false);
  assert.equal(naturalScroll('0'), false);
});

test('read without storage (a private window) as the defaults', () => {
  assert.equal(confirmDisconnect(), false);
  assert.equal(pointerSpeed(), 1);
  assert.equal(magnifier(), true);
  assert.equal(naturalScroll(), true);
});

test('the agent\'s viewer reads the same keys', () => {
  const viewer = readFileSync(new URL('../../../periscope-agent/src/viewer.html', import.meta.url), 'utf8');
  for (const key of Object.values(KEYS)) assert.ok(viewer.includes(`sessionPref('${key}')`), key);
});

test('Share Clipboard is on unless turned off, as the app\'s (settings_store.dart shareClipboard true)', () => {
  assert.equal(shareClipboard(null), true);
  assert.equal(shareClipboard('1'), true);
  assert.equal(shareClipboard('0'), false);
  assert.equal(KEYS.shareClipboard, 'periscope-share-clipboard');
});

test('Follow Remote Cursor and Window Focus are off unless turned on, as the app\'s (settings_store.dart followCursor, followFocus false)', () => {
  for (const read of [followCursor, followFocus]) {
    assert.equal(read(null), false);
    assert.equal(read('0'), false);
    assert.equal(read('1'), true);
  }
  assert.equal(KEYS.followCursor, 'periscope-follow-cursor');
  assert.equal(KEYS.followFocus, 'periscope-follow-focus');
});
