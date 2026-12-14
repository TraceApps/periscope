// Invite a Helper links, read as the app reads one (lib/features/server/
// helper_invite_link.dart), with the same cases (design/helper-invite-
// cases.json): `{server}/connect/{id}?invite=CODE`, or the sign-in page it
// leads to when signed out (`{server}/?next=%2Fconnect%2F...`), pasted on
// its own or inside a message.

const CODE = /^[A-Za-z0-9_-]+$/;

function decode(s) {
  try {
    return decodeURIComponent(s);
  } catch {
    return null;
  }
}

/** The query's [key], decoded; null when it isn't there. */
function param(query, key) {
  for (const part of query.split('&')) {
    const i = part.indexOf('=');
    const k = i < 0 ? part : part.slice(0, i);
    if (k === key) return decode(i < 0 ? '' : part.slice(i + 1));
  }
  return null;
}

function read(url, again) {
  const hash = url.indexOf('#');
  if (hash >= 0) url = url.slice(0, hash);
  const q = url.indexOf('?');
  const path = q < 0 ? url : url.slice(0, q);
  const query = q < 0 ? '' : url.slice(q + 1);
  const m = /^(https?):\/\/([^/]+)(\/.*)?$/i.exec(path);
  if (!m) return null;
  const origin = `${m[1].toLowerCase()}://${m[2].toLowerCase()}`;
  const rest = m[3] ?? '';
  const at = /^(.*?)\/connect\/(\d{1,15})\/?$/.exec(rest);
  if (at) {
    const code = param(query, 'invite');
    if (!code || !CODE.test(code)) return null;
    return { base: origin + at[1], id: Number(at[2]), code };
  }
  // The sign-in page the link led to, signed out: where it goes back to.
  const next = again ? null : param(query, 'next');
  if (!next || !next.startsWith('/') || next.startsWith('//') || next.startsWith('/\\')) return null;
  return read(origin + rest.replace(/\/+$/, '') + next, true);
}

/** [text] as a helper invite: { base, id, code }, or null. */
export function helperInvite(text) {
  const url = /https?:\/\/\S+/i.exec(String(text ?? '').trim());
  // Ending a sentence: "... ?invite=ab12." or "(https://...)".
  return url ? read(url[0].replace(/[.,;:!?)\]>'"]+$/, ''), false) : null;
}

function normal(address) {
  const m = /^(https?):\/\/([^/]+)(.*)$/i.exec(String(address ?? '').trim());
  if (!m) return null;
  const scheme = m[1].toLowerCase();
  let host = m[2].toLowerCase();
  if (scheme === 'https' && host.endsWith(':443')) host = host.slice(0, -4);
  if (scheme === 'http' && host.endsWith(':80')) host = host.slice(0, -3);
  return `${scheme}://${host}${m[3].replace(/\/+$/, '')}`;
}

/** Whether an invite's [base] is one of this server's [addresses]. */
export function sameServer(base, addresses) {
  const b = normal(base);
  return b !== null && addresses.some((a) => normal(a) === b);
}

/** What's shown for the server's answer to an invite's check: "open",
 *  "gone" (This Invite Doesn't Work), "old" (a server before the check:
 *  update it) or "error" (its words, with Try Again). */
export function inviteOutcome({ status, missing }) {
  if (status === 200) return 'open';
  if (status === 410) return 'gone';
  if (status === 404 && missing) return 'old';
  return 'error';
}
