import { test } from 'node:test';
import assert from 'node:assert/strict';
import { withModifiers, terminalShortcut } from '../src/lib/term-keys.js';

// The same cases as the app's test/terminal_extras_test.dart (Ctrl and Alt
// from the key bar) and its terminal_shortcuts_test.dart.
test('nothing held leaves typing alone', () => {
  assert.deepEqual(withModifiers('c', {}), { out: 'c', used: false });
});

test('Ctrl turns a letter into its control code', () => {
  assert.deepEqual(withModifiers('c', { ctrl: true }), { out: '\x03', used: true });
  assert.equal(withModifiers('D', { ctrl: true }).out, '\x04');
  assert.equal(withModifiers('[', { ctrl: true }).out, '\x1b');
  assert.equal(withModifiers(' ', { ctrl: true }).out, '\x00');
  assert.equal(withModifiers('a', { ctrl: true }).out, '\x01');
});

test('Alt prefixes Escape to one key', () => {
  assert.deepEqual(withModifiers('b', { alt: true }), { out: '\x1bb', used: true });
  assert.equal(withModifiers('c', { ctrl: true, alt: true }).out, '\x1b\x03');
});

test('a paste is not touched, and the modifiers wait for a key', () => {
  assert.deepEqual(withModifiers('ls -la', { ctrl: true }), { out: 'ls -la', used: false });
  // Alt used to put Esc in front of a whole paste (bracketed or not).
  assert.deepEqual(withModifiers('ls -la', { alt: true }), { out: 'ls -la', used: false });
  assert.deepEqual(withModifiers('\x1b[200~rm -rf x\x1b[201~', { alt: true }), { out: '\x1b[200~rm -rf x\x1b[201~', used: false });
});

test('Ctrl and Alt with arrows, Home, End and paging send the modified keys', () => {
  // As the app's key bar (the terminal's key table): Ctrl+Left is back a word.
  assert.deepEqual(withModifiers('\x1b[D', { ctrl: true }), { out: '\x1b[1;5D', used: true });
  assert.equal(withModifiers('\x1b[C', { ctrl: true }).out, '\x1b[1;5C');
  assert.equal(withModifiers('\x1b[A', { alt: true }).out, '\x1b[1;3A');
  assert.equal(withModifiers('\x1b[B', { ctrl: true, alt: true }).out, '\x1b[1;7B');
  // Application cursor mode's form takes the same modified one.
  assert.equal(withModifiers('\x1bOD', { ctrl: true }).out, '\x1b[1;5D');
  assert.equal(withModifiers('\x1b[H', { ctrl: true }).out, '\x1b[1;5H');
  assert.equal(withModifiers('\x1b[F', { ctrl: true }).out, '\x1b[1;5F');
  assert.equal(withModifiers('\x1b[5~', { ctrl: true }).out, '\x1b[5;5~');
  assert.equal(withModifiers('\x1b[6~', { alt: true }).out, '\x1b[6;3~');
});

test('the terminal keeps Ctrl+Shift+F, C and V; plain Ctrl keys are the shell\'s', () => {
  const key = (code, mods = {}) => ({ code, ctrlKey: false, shiftKey: false, altKey: false, metaKey: false, ...mods });
  assert.equal(terminalShortcut(key('KeyC', { ctrlKey: true, shiftKey: true })), 'copy');
  assert.equal(terminalShortcut(key('KeyV', { ctrlKey: true, shiftKey: true })), 'paste');
  assert.equal(terminalShortcut(key('KeyF', { ctrlKey: true, shiftKey: true })), 'find');
  for (const code of ['KeyC', 'KeyV', 'KeyA', 'KeyF']) assert.equal(terminalShortcut(key(code, { ctrlKey: true })), null, code);
  assert.equal(terminalShortcut(key('KeyC', { ctrlKey: true, shiftKey: true, altKey: true })), null);
  assert.equal(terminalShortcut(key('KeyA', { ctrlKey: true, shiftKey: true })), 'selectAll');
  assert.equal(terminalShortcut(key('Insert', { ctrlKey: true })), 'copy');
  assert.equal(terminalShortcut(key('Insert', { shiftKey: true })), null, 'the browser pastes on Shift+Insert itself');
  assert.equal(terminalShortcut(key('KeyB', { ctrlKey: true, shiftKey: true })), null);
});
