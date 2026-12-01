import test from 'node:test';
import assert from 'node:assert/strict';
import { heldKeys } from '../src/lib/held-keys.js';

const make = () => {
  const sent = [];
  return { sent, held: heldKeys((sym, code) => sent.push([sym, code])) };
};

test('leaving the page lets go of every key that is down, once', () => {
  const { sent, held } = make();
  held.press('AltLeft', 0xffe9, 0x38);
  held.press('Tab', 0xff09, 0x0f);
  held.letGo();
  assert.deepEqual(sent, [[0xffe9, 0x38], [0xff09, 0x0f]]);
  held.letGo();
  assert.equal(sent.length, 2);
  assert.equal(held.size, 0);
});

test('a key released by its own keyup is not released again', () => {
  const { sent, held } = make();
  held.press('KeyA', 0x61, 0x1e);
  assert.equal(held.released('KeyA'), true);
  held.letGo();
  assert.deepEqual(sent, []);
});

test('a modifier the browser no longer reports is let go before the next key', () => {
  const { sent, held } = make();
  held.press('MetaLeft', 0xffeb, 0xe05b);
  held.press('ShiftLeft', 0xffe1, 0x2a);
  // The launcher took Meta's release; Shift is still held here.
  held.reconcile({ code: 'KeyA', metaKey: false, shiftKey: true, ctrlKey: false, altKey: false });
  assert.deepEqual(sent, [[0xffeb, 0xe05b]]);
  assert.equal(held.has('ShiftLeft'), true);
});

test('AltGr is kept while the browser says AltGraph, and a key is never let go by its own event', () => {
  const { sent, held } = make();
  held.press('AltRight', 0xffea, 0xe038);
  held.reconcile({ code: 'KeyQ', altKey: false, getModifierState: (m) => m === 'AltGraph' });
  held.reconcile({ code: 'AltRight', altKey: false });
  assert.deepEqual(sent, []);
});
