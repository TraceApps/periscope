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
export function afterEnd(m, { hadPicture, haveSignIn, attempts }) {
  if (!hadPicture || !haveSignIn || attempts >= MAX_RETRIES) return 'end';
  // The server's own decision (Shared Files filled): not a drop.
  if (m.final) return 'end';
  return endedOnPurpose(m.technical ?? m.error ?? null) ? 'end' : 'retry';
}
