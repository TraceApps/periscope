// The viewer tabs open in this browser, by computer: each announces itself
// on the 'periscope-sessions' channel while it's in (viewer.html, tabs), and
// answers "who". Connect goes to a computer's own tab, and asks before
// taking over a computer someone else is using (see connectChoice).

const open = new Map();
let channel = null;

function listen() {
  if (channel || typeof window === 'undefined' || typeof BroadcastChannel === 'undefined') return;
  channel = new BroadcastChannel('periscope-sessions');
  channel.addEventListener('message', ({ data }) => {
    if (data?.type === 'open') open.set(data.tab, data.device);
    else if (data?.type === 'closed') open.delete(data.tab);
  });
  channel.postMessage({ type: 'who' });
}
listen();

/** Whether a tab of this browser is showing computer [device] now. */
export function tabOpenFor(device) {
  listen();
  return [...open.values()].some((d) => String(d) === String(device));
}

/** What Connect does for a computer: 'ask' when someone else is connected
 *  to it (its session would end), 'open' otherwise (this browser's own tab
 *  showing it is brought forward instead of a second). The app asks the
 *  same, in the same words. */
export function connectChoice(device, ownTab) {
  return device?.online && device.viewer && !ownTab ? 'ask' : 'open';
}

/** Connect Anyway: the session about to open for computer [id] takes over
 *  from whoever is using it, as the person just said. Said in this
 *  browser's own storage, which the viewer reads once within half a minute,
 *  never in the address (a link anyone could send). */
export function sayTakeOver(id, store = globalThis.localStorage) {
  try { store?.setItem(`periscope-take-${id}`, String(Date.now())); } catch {}
}

/** The same for Join (Together): the viewer comes in watching beside them,
 *  without being asked again. */
export function sayJoin(id, store = globalThis.localStorage) {
  try { store?.setItem(`periscope-join-${id}`, String(Date.now())); } catch {}
}

/** The window name a computer's session opens in: one tab per computer. */
export const sessionWindow = (id) => `periscope-session-${id}`;
