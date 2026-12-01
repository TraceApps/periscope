import test from 'node:test';
import assert from 'node:assert/strict';
import { endedOnPurpose, afterEnd, retryDelay, MAX_RETRIES } from '../src/lib/session-end.js';

const live = { hadPicture: true, haveSignIn: true, attempts: 0 };

test('a lost link between the server and the computer is retried, as the app does', () => {
  assert.equal(afterEnd({ type: 'error', error: "The server couldn't reach 192.0.2.5:5900.", technical: 'connection timed out' }, live), 'retry');
  assert.equal(afterEnd({ type: 'error', error: 'input failed: Broken pipe' }, live), 'retry');
  // The computer hung up without a word (VNC): retried too.
  assert.equal(afterEnd({ type: 'closed' }, live), 'retry');
});

test('a failed retry counts and the next is made, up to three', () => {
  const failed = { type: 'error', error: '192.0.2.5:5900 refused the connection.', technical: 'Connection refused (os error 111)' };
  assert.equal(afterEnd(failed, { ...live, attempts: 1 }), 'retry');
  assert.equal(afterEnd(failed, { ...live, attempts: 2 }), 'retry');
  assert.equal(afterEnd(failed, { ...live, attempts: MAX_RETRIES }), 'end');
  assert.deepEqual([1, 2, 3].map(retryDelay), [2000, 4000, 8000]);
});

test('an end made on purpose at the computer is not undone', () => {
  for (const reason of ['server ended the session: logged off', 'server closed the connection', 'the computer ended the session']) {
    assert.equal(endedOnPurpose(reason), true);
    assert.equal(afterEnd({ type: 'error', error: reason }, live), 'end');
    assert.equal(afterEnd({ type: 'error', error: 'Put another way.', technical: reason }, live), 'end');
  }
  assert.equal(endedOnPurpose(null), false);
  assert.equal(endedOnPurpose('session error: bad data'), false);
});

test('never before a picture, never without the sign-in, never when the server says it is final', () => {
  assert.equal(afterEnd({ type: 'error', error: 'Bad password' }, { ...live, hadPicture: false }), 'end');
  assert.equal(afterEnd({ type: 'closed' }, { ...live, haveSignIn: false }), 'end');
  assert.equal(afterEnd({ type: 'error', error: 'The remote computer filled Shared Files, so the session ended.', final: true }, live), 'end');
});
