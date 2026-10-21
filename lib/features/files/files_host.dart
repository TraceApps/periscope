import '../hosts/model/host.dart';
import '../hosts/model/same_machine.dart';

/// The SSH login that browses [host]'s files.
///
/// An SSH host is its own. For a desktop host: a saved SSH host for the same
/// machine, if there is one, since that is the login the user set up for it;
/// otherwise the same machine on port 22 with the desktop host's own
/// credentials, which is the same account on most machines. That one keeps
/// the desktop host's id, so its saved password is found.
Host filesHostFor(List<Host> hosts, Host host, {TrustedKey key = noKeys}) {
  if (host.protocol.overSsh) return host;
  // A saved SSH host for this machine: not one at the same address that the
  // keys say is another machine behind the same router (sameMachine).
  final saved = hosts
      .where((h) => h.protocol.overSsh && sameMachine(hosts, host, h, key: key))
      .firstOrNull;
  return saved ??
      host.copyWith(protocol: Protocol.ssh, port: Protocol.ssh.defaultPort);
}
