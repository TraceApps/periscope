// Connect on a computer someone else is using asks first; one this browser
// is showing already is brought forward, as the app's Connect asks too.
import test from 'node:test';
import assert from 'node:assert/strict';
import { connectChoice, sessionWindow } from '../src/lib/session-tabs.js';

test('Connect asks before taking a computer over from someone else', () => {
  const desk = { id: 4, name: 'Desk', online: true, viewer: 'Alex (Chrome on Linux)' };
  assert.equal(connectChoice(desk, false), 'ask');
  // This browser's own tab is the one connected: brought forward, no question.
  assert.equal(connectChoice(desk, true), 'open');
  assert.equal(connectChoice({ ...desk, viewer: null }, false), 'open');
  assert.equal(connectChoice({ ...desk, online: false }, false), 'open');
});

test('each computer has one tab', () => {
  assert.equal(sessionWindow(4), 'periscope-session-4');
  assert.notEqual(sessionWindow(4), sessionWindow(5));
});
