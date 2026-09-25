import 'dart:io';

import '../../app/app_scope.dart';
import '../hosts/model/host.dart';

/// The SSH host that should send [host]'s magic packet, or null to broadcast
/// from this device. Thin wrapper over [wakeRelayFor].
Host? effectiveWakeRelay(AppScope scope, Host host) =>
    wakeRelayFor(host, scope.hosts.hosts, scope.settings.wakeRouterId);

/// Which of [hosts] wakes [host], given the network's designated
/// [routerId], or null to broadcast from this device.
///
/// The host's own Wake Through wins. Otherwise the designated router does,
/// since a broadcast from a phone can't cross to a machine that is off, and
/// the router can. A Tailscale address (100.64/10) is reached directly, so
/// it isn't routed; and the router never wakes itself.
Host? wakeRelayFor(Host host, List<Host> hosts, String? routerId) {
  Host? byId(String? id) =>
      id == null ? null : hosts.where((h) => h.id == id).firstOrNull;

  final own = byId(host.wakeViaId);
  if (own != null) return own;
  if (host.wakeViaId != null) return null; // set, but the relay is gone

  final router = byId(routerId);
  if (router == null || router.id == host.id) return null;
  return _isTailscale(host.address) ? null : router;
}

bool _isTailscale(String address) {
  final ip = InternetAddress.tryParse(address);
  if (ip == null || ip.type != InternetAddressType.IPv4) return false;
  final p = address.split('.').map(int.tryParse).toList();
  return p.length == 4 &&
      p[0] == 100 &&
      (p[1] ?? -1) >= 64 &&
      (p[1] ?? -1) <= 127;
}
