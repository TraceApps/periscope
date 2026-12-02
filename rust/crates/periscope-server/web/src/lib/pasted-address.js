// An address pasted with more than an address in it ("jay@desk.lan:2222",
// "ssh://desk.lan", "192.0.2.5:3389"), split for the host editor's fields,
// as the app's QuickTarget.parse and .pasted (quick_connect.dart) read one.

const IPV4 = /^(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}$/;
const HOSTNAME = /^[A-Za-z0-9]([A-Za-z0-9-]{0,62}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,62}[A-Za-z0-9])?)*$/;

function isIp(host) {
  if (IPV4.test(host)) return true;
  // IPv6: hex groups and colons (one "::" at most), maybe a dotted end.
  return host.includes(':') && /^[0-9a-fA-F:.]+$/.test(host) && (host.match(/::/g) ?? []).length <= 1;
}

/** [input] read as Quick Connect reads it: { address, port, username,
 *  protocol }, or null when it doesn't look like an address at all. */
export function quickTarget(input) {
  let s = String(input ?? '').trim();
  if (!s || /\s/.test(s)) return null;
  let protocol = null;
  const scheme = /^(rdp|vnc|ssh):\/\//i.exec(s);
  if (scheme) {
    protocol = scheme[1].toLowerCase();
    s = s.slice(scheme[0].length);
  }
  if (s.endsWith('/')) s = s.slice(0, -1);
  let username = null;
  const at = s.lastIndexOf('@');
  if (at >= 0) {
    username = s.slice(0, at);
    s = s.slice(at + 1);
    if (!username) return null;
  }
  let host;
  let port = null;
  const bracketed = /^\[([0-9a-fA-F:.]+)\](?::(\d+))?$/.exec(s);
  if (bracketed) {
    host = bracketed[1];
    port = bracketed[2] ? Number(bracketed[2]) : null;
  } else if ((s.match(/:/g) ?? []).length === 1) {
    const i = s.indexOf(':');
    host = s.slice(0, i);
    if (!/^\d+$/.test(s.slice(i + 1))) return null;
    port = Number(s.slice(i + 1));
  } else {
    host = s;
  }
  if (port !== null && (port < 1 || port > 65535)) return null;
  if (!host) return null;
  const ip = isIp(host);
  if (!ip && !HOSTNAME.test(host)) return null;
  // "desk" alone is a search; "desk:3389", "me@desk" or "desk.lan" are not.
  if (!(ip || host.includes('.') || port !== null || username !== null || protocol !== null)) return null;
  protocol ??= port === 22 ? 'ssh' : port === 3389 ? 'rdp' : port >= 5900 && port <= 5999 ? 'vnc' : null;
  return { address: host, port, username, protocol };
}

/** [input] when it's an address carrying more than an address, for the
 *  editor to split into its fields: { target, named } (named: the kind was
 *  spelled out, `ssh://`, not guessed from the port), or null for a plain
 *  address or anything else. */
export function pastedAddress(input) {
  const target = quickTarget(input);
  if (!target) return null;
  const named = /^(rdp|vnc|ssh):\/\//i.test(String(input).trim());
  if (!named && target.username === null && target.port === null) return null;
  return { target, named };
}
