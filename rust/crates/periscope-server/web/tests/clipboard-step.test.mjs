import test from 'node:test';
import assert from 'node:assert/strict';
import { clipboardStep } from '../src/lib/clipboard-step.js';

const make = ({ allow = true, focused = true } = {}) => {
  const state = { allow, focused, local: 'local' };
  const step = clipboardStep({ write: async (t) => { if (!state.allow) throw new Error('refused'); state.local = t; }, focused: () => state.focused });
  return { state, step };
};

test('copied on the computer: written here at once where the browser allows', async () => {
  const { state, step } = make();
  await step.fromComputer('there');
  assert.equal(state.local, 'there');
  assert.equal(step.owed, null);
});

test('refused: owed until the next click on the page', async () => {
  const { state, step } = make({ allow: false });
  await step.fromComputer('there');
  assert.equal(state.local, 'local');
  assert.equal(step.owed, 'there');
  state.allow = true;
  await step.pressed();
  assert.equal(state.local, 'there');
  assert.equal(step.owed, null);
});

test('what is owed never overwrites a newer copy made while the page was away', async () => {
  const { state, step } = make({ allow: false });
  await step.fromComputer('older, from the computer');
  // Off to another window, where something newer is copied.
  step.blurred();
  state.local = 'newer, copied here';
  state.allow = true;
  await step.pressed();
  assert.equal(state.local, 'newer, copied here');
  // Arriving while the page isn't in front isn't owed either.
  const away = make({ allow: false, focused: false });
  await away.step.fromComputer('there');
  assert.equal(away.step.owed, null);
});

test('an echo of what was just sent is not written back', async () => {
  const { state, step } = make();
  state.local = 'rich copy, with its formatting';
  step.sent('plain text of it\nline two');
  await step.fromComputer('plain text of it\r\nline two');
  assert.equal(state.local, 'rich copy, with its formatting');
  // Something else copied there afterwards does come.
  await step.fromComputer('new there');
  assert.equal(state.local, 'new there');
});
