// Whether a desktop session's end is one to come back from, as the app's
// _endedOnPurpose: a failed connection is retried; one the computer ended
// on purpose (someone signed this session out there) is not, since coming
// straight back would undo their choice. The words are the protocol's own
// (periscope-rdp's SERVER_ENDED and SERVER_CLOSED).

const ON_PURPOSE = ['server ended the session', 'server closed the connection', 'the computer ended the session'];

/** [reason]: why it ended as the protocol said it, or null when it only
 *  said the connection was gone (which is retried, as the app does). */
export function endedOnPurpose(reason) {
  return typeof reason === 'string' && ON_PURPOSE.some((p) => reason.startsWith(p));
}

/** How many times a dropped session signs in again by itself, and how long
 *  it waits before try [attempt] (1, 2, 3): 2, 4, then 8 s, as the app. */
export const MAX_RETRIES = 3;
export const retryDelay = (attempt) => 1000 * (1 << attempt);

/** What to do when a session that had a picture ends: 'retry' or 'end'.
 *  [m] is the server's message ({ type: 'error' | 'closed', error,
 *  technical, final }); [attempts] is how many tries have been made. */
export function afterEnd(m, { hadPicture, haveSignIn, attempts, refusedOnRetry = false }) {
  if (!hadPicture || !haveSignIn || attempts >= MAX_RETRIES) return 'end';
  // The server's own decision (Shared Files filled), or the computer turning
  // the sign-in down (a password changed since): not a drop. Trying a bad
  // sign-in three times a drop can lock an account.
  if (m.final) return 'end';
  // A retry that signed in and was closed before any picture: how servers
  // such as KDE's turn a username or password down (the app's
  // refusedAtSignIn).
  if (refusedOnRetry) return 'end';
  return endedOnPurpose(m.technical ?? m.error ?? null) ? 'end' : 'retry';
}

/** What to do when the page's own connection to the server closes under a
 *  live session. A phone that was in another app for a while comes back to
 *  a session the server has closed for silence: that isn't a failing
 *  network, so it signs in again at once and the try isn't counted.
 *  [hidden]: the page isn't showing; [sinceVisible]: ms since it last came
 *  to the front (Infinity if it never left). 'when-visible': wait until
 *  it's showing, then at once; 'now': at once, uncounted; 'retry': a drop,
 *  counted, after its wait. */
export const BACK_WITHIN = 3000;
export function afterSocketClose({ hidden, sinceVisible }) {
  if (hidden) return 'when-visible';
  return sinceVisible <= BACK_WITHIN ? 'now' : 'retry';
}
