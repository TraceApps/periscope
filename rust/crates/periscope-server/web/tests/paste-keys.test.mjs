import test from 'node:test';
import assert from 'node:assert/strict';
import { pasteKeys, pasteChord, applePlatform } from '../src/lib/paste-keys.js';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const make = () => {
  const log = [];
  const paste = pasteKeys({ send: (k, down) => log.push(`${k} ${down ? 'down' : 'up'}`), toClipboard: (text) => log.push(`clipboard ${text}`), missed: () => log.push('missed'), settle: 20, wait: 40 });
  return { log, paste };
};
const V = { isV: true, chord: true }, other = { isV: false, chord: false };

test('Ctrl+V sends what is copied here to the computer, then V, then the keys that waited', async () => {
  const { log, paste } = make();
  // Ctrl went down before, as any key. V's keydown is left to the browser.
  assert.equal(paste.key('V', true, V), 'browser');
  assert.equal(paste.pasted('hello'), true);
  // Released at once, as fingers do: both wait for V's press.
  assert.equal(paste.key('V', false, V), 'held');
  assert.equal(paste.key('Ctrl', false, other), 'held');
  assert.deepEqual(log, ['clipboard hello']);
  await sleep(40);
  assert.deepEqual(log, ['clipboard hello', 'V down', 'V up', 'Ctrl up']);
  // Over: the next key is any other key.
  assert.equal(paste.key('A', true, other), null);
  assert.equal(paste.busy, false);
});

test('a browser that hands nothing over still pastes, and says so', async () => {
  const { log, paste } = make();
  paste.key('V', true, V);
  await sleep(70);
  assert.deepEqual(log, ['missed', 'V down']);
  assert.equal(paste.key('V', false, V), 'held');
  assert.deepEqual(log, ['missed', 'V down', 'V up']);
});

test('V held down repeats without a second press; a paste from elsewhere is not taken', async () => {
  const { log, paste } = make();
  assert.equal(paste.pasted('from the menu'), false);
  paste.key('V', true, V);
  paste.pasted('x');
  assert.equal(paste.key('V', true, V), 'browser');
  await sleep(40);
  paste.pasted('x');
  assert.deepEqual(log, ['clipboard x', 'V down']);
  paste.key('V', false, V);
  assert.deepEqual(log, ['clipboard x', 'V down', 'V up']);
});

test('plain V, and Ctrl+Alt+V, are keys like any other', () => {
  const { log, paste } = make();
  assert.equal(paste.key('V', true, { isV: true, chord: false }), null);
  assert.equal(paste.key('V', false, { isV: true, chord: false }), null);
  assert.deepEqual(log, []);
});

test('cancel drops a paste under way', async () => {
  const { log, paste } = make();
  paste.key('V', true, V);
  paste.cancel();
  await sleep(60);
  assert.deepEqual(log, []);
});

test('the paste chord is Cmd on a Mac and Ctrl elsewhere', () => {
  const ctrl = { ctrlKey: true, metaKey: false, altKey: false }, cmd = { ctrlKey: false, metaKey: true, altKey: false };
  assert.equal(pasteChord(ctrl, false), true);
  assert.equal(pasteChord(cmd, false), false);
  // On a Mac, Ctrl+V pastes nothing in the browser: straight through as keys.
  assert.equal(pasteChord(ctrl, true), false);
  assert.equal(pasteChord(cmd, true), true);
  assert.equal(pasteChord({ ctrlKey: true, altKey: true }, false), false);
  assert.equal(pasteChord({ metaKey: true, ctrlKey: true }, true), false);
  assert.equal(applePlatform({ platform: 'MacIntel' }), true);
  assert.equal(applePlatform({ userAgentData: { platform: 'macOS' } }), true);
  assert.equal(applePlatform({ platform: 'iPad' }), true);
  assert.equal(applePlatform({ platform: 'Win32' }), false);
  assert.equal(applePlatform({ platform: 'Linux x86_64' }), false);
});
