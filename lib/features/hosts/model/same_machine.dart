import '../../terminal/known_hosts.dart';
import 'host.dart';

/// The key or certificate a host showed and was trusted with, if any.
typedef TrustedKey = String? Function(Host host);

/// No keys known: every host at an address is the same machine.
String? noKeys(Host _) => null;

/// Whether [other] is the same machine as [host], for sharing what's
/// learned about it (what it runs, its MAC). Hosts at one address are one
/// machine (SSH and RDP into it, a VNC display each, one RDP server per
/// screen), unless the keys they were trusted with say otherwise: two of
/// one kind with different keys are two machines (a router forwarding SSH
/// to a NAS on 22 and to a Pi on 2222, a container's own SSH), and then
/// nothing crosses to that address's other kinds of host either, which
/// could be either. As the server's same_machine (gateway.rs):
/// design/host-probe.json holds the cases both test.
bool sameMachine(
  Iterable<Host> hosts,
  Host host,
  Host other, {
  TrustedKey key = noKeys,
}) {
  if (other.id == host.id) return true;
  final address = _address(host);
  if (_address(other) != address || other.jumpHostId != host.jumpHostId) {
    return false;
  }
  if (_kind(other.protocol) == _kind(host.protocol)) {
    final (a, b) = (key(host), key(other));
    if (a != null && b != null) return a == b;
    if (other.port == host.port) return true;
  }
  return !severalMachinesAt(hosts, address, host.jumpHostId, key: key);
}

/// Whether [address] is known to be several machines: two hosts of one kind
/// there trusted with different keys.
bool severalMachinesAt(
  Iterable<Host> hosts,
  String address,
  String? jumpHostId, {
  TrustedKey key = noKeys,
}) {
  final seen = <String, String>{};
  for (final h in hosts) {
    if (_address(h) != address || h.jumpHostId != jumpHostId) continue;
    final k = key(h);
    if (k == null) continue;
    final before = seen.putIfAbsent(_kind(h.protocol), () => k);
    if (before != k) return true;
  }
  return false;
}

/// The keys trusted on this device: SSH host keys, and RDP and VNC
/// certificates, each by the host's address and port.
Future<TrustedKey> trustedKeys() async {
  final ssh = KnownHosts();
  final certificates = KnownHosts.certificates();
  await ssh.load();
  await certificates.load();
  return (h) => (h.protocol.overSsh ? ssh : certificates).fingerprintFor(
    '${h.address}:${h.port}',
  );
}

String _address(Host h) => h.address.trim().toLowerCase();

/// SFTP is SSH underneath: one kind, one host key.
String _kind(Protocol p) => p == Protocol.sftp ? Protocol.ssh.name : p.name;
