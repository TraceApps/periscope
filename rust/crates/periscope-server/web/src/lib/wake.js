// Waking a saved host, as the app does (lib/features/wake): the wake itself,
// whether it has come up, and the sign-in of the router it is woken through,
// kept only in this tab's memory (never saved) so a second wake doesn't ask.

import { api } from './api.js';

/** Router sign-ins typed in this tab, by the router's id. */
export const typed = {};

/** The SSH host [host] is woken through (its Wake Through), from [hosts]. */
export function wakeVia(host, hosts) {
  const id = host?.options?.wake_via;
  return id ? (hosts ?? []).find((x) => x.client === id && x.mine) ?? null : null;
}

/** Sends the wake. Returns the server's answer: `{ ok, via, on, relayed,
 *  through }`, or `{ ask: 'login' | 'hostkey', ... }` when the router's
 *  sign-in is needed first. Throws with the reason when it couldn't be sent.
 *  [again] is a resend while waiting (not written to Activity again). */
export async function sendWake(host, via, { creds = null, trust = null, again = false } = {}) {
  const body = via ? { ...(creds ?? typed[via.client] ?? {}), trust, again } : { again };
  try {
    const r = await api('POST', `/hosts/${host.id}/wake`, body);
    if (r.ask && via) delete typed[via.client];
    else if (via && creds) typed[via.client] = creds;
    return r;
  } catch (e) {
    if (via && e.status === 502 && /sign in/i.test(e.message)) delete typed[via.client];
    throw e;
  }
}

/** Whether [host]'s service answers the server (where the session comes from). */
export async function isUp(host) {
  try {
    return (await api('GET', `/hosts/${host.id}/reachable`)).up === true;
  } catch {
    return false;
  }
}

/** Where a wake went, for the note: " through Router (br0)". */
export function wentThrough(r) {
  if (r?.via) return ` through ${r.via}${r.on?.length ? ` (${r.on.join(', ')})` : ''}`;
  if (r?.relayed) return ` through ${r.through?.length ? r.through.join(', ') : 'a computer on its network'}`;
  return '';
}
