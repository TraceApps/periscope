// Whether two saved hosts are the same machine, as the app's sameMachine
// (same_machine.dart) and the server's same_machine (gateway.rs) tell it,
// with the same cases (design/host-probe.json, tests/same-machine.test.mjs):
// hosts at one address are one machine, unless the keys they were trusted
// with say otherwise (two of one kind with different keys: a router
// forwarding to two machines), and then nothing crosses to that address's
// other kinds of host either. key(host): the key or certificate it was
// trusted with, if known.
const address = (h) => String(h.address ?? '').trim().toLowerCase();
const kind = (h) => (h.protocol === 'sftp' ? 'ssh' : h.protocol);
const noKeys = () => null;

export function severalMachinesAt(hosts, at, key = noKeys) {
  const seen = new Map();
  for (const h of hosts) {
    if (address(h) !== at) continue;
    const k = key(h);
    if (!k) continue;
    if (!seen.has(kind(h))) seen.set(kind(h), k);
    else if (seen.get(kind(h)) !== k) return true;
  }
  return false;
}

export function sameMachine(hosts, host, other, key = noKeys) {
  if (other.id === host.id) return true;
  const at = address(host);
  if (address(other) !== at) return false;
  if (kind(other) === kind(host)) {
    const a = key(host), b = key(other);
    if (a && b) return a === b;
    if (other.port === host.port) return true;
  }
  return !severalMachinesAt(hosts, at, key);
}
