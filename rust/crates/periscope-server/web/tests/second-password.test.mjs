import { test } from 'node:test';
import assert from 'node:assert/strict';
import { secondPassword } from '../src/lib/second-password.js';

const ask = { password: true, prompts: [{ prompt: "jo's password: ", echo: false }] };
const code = { password: false, prompts: [{ prompt: 'Verification code: ', echo: true }] };

test('the password asked after a key is kept once it signed in, and answers the next connection by itself', () => {
  const s = secondPassword();
  s.start();
  assert.equal(s.answerFor(ask), null, 'nothing kept yet: the person is asked');
  s.typed(ask, ['hunter2']);
  s.signedIn();
  // A reconnect.
  s.start();
  assert.deepEqual(s.answerFor(ask), ['hunter2']);
  s.signedIn();
  s.start();
  assert.deepEqual(s.answerFor(ask), ['hunter2']);
});

test('asked again in one connection, the kept one was wrong: the person is asked, and the new one is kept', () => {
  const s = secondPassword();
  s.start(); s.typed(ask, ['old']); s.signedIn();
  s.start();
  assert.deepEqual(s.answerFor(ask), ['old']);
  assert.equal(s.answerFor(ask), null);
  s.typed(ask, ['new']);
  s.signedIn();
  s.start();
  assert.deepEqual(s.answerFor(ask), ['new']);
});

test('one that never signed in is not kept; the host\'s own questions are never answered from it', () => {
  const s = secondPassword();
  s.start(); s.typed(ask, ['wrong']);
  s.start();
  assert.equal(s.answerFor(ask), null);
  s.typed(ask, ['right']); s.signedIn();
  s.start();
  assert.equal(s.answerFor(code), null);
  s.typed(code, ['123456']); s.signedIn();
  s.start();
  assert.deepEqual(s.answerFor(ask), ['right'], 'a code typed is not taken for the password');
});

test('a new sign-in typed into the form forgets it', () => {
  const s = secondPassword();
  s.start(); s.typed(ask, ['hunter2']); s.signedIn();
  s.forget();
  s.start();
  assert.equal(s.answerFor(ask), null);
});
