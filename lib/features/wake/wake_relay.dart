import '../../app/app_scope.dart';
import '../hosts/model/host.dart';
import 'router_networks.dart';

/// The SSH host that should send [host]'s magic packet, or null to broadcast
/// from this device. Thin wrapper over [wakeRelayFor]; [resolved] is the
/// host's IPv4 address where its name has been looked up.
Host? effectiveWakeRelay(AppScope scope, Host host, {int? resolved}) =>
    wakeRelayFor(
      host,
      scope.hosts.hosts,
      scope.settings.wakeRouters,
      resolved: resolved,
    );

/// Which of [hosts] wakes [host], given the [routers] set up in Settings,
/// or null to broadcast from this device.
///
/// The host's own Wake Through wins. Otherwise a router does, since a
/// broadcast from a phone can't cross to a machine that is off, and the
/// router can: the one serving the host's network. A known address that
/// no router serves is on none of those networks, most likely the one this
/// device is on, so it's woken from here; unless a router's networks
/// haven't been read yet, when (as before there were several) the first
/// router still does. An unknown address goes to the first router. A
/// Tailscale address (100.64/10) is reached directly, so it isn't routed;
/// and a router never wakes itself.
Host? wakeRelayFor(
  Host host,
  List<Host> hosts,
  List<WakeRouterEntry> routers, {
  int? resolved,
}) {
  Host? byId(String? id) =>
      id == null ? null : hosts.where((h) => h.id == id).firstOrNull;

  final own = byId(host.wakeViaId);
  if (own != null) return own;
  if (host.wakeViaId != null) return null; // set, but the relay is gone

  if (routers.any((r) => r.id == host.id)) return null;
  final ip = ipv4ToInt(host.address) ?? resolved;
  if (ip != null && _isTailscale(ip)) return null;
  final present = <(WakeRouterEntry, Host)>[
    for (final r in routers)
      if (byId(r.id) case final h?) (r, h),
  ];
  if (present.isEmpty) return null;
  if (ip != null) {
    for (final (entry, router) in present) {
      if (entry.servedNetworks(router.address).any((n) => n.contains(ip))) {
        return router;
      }
    }
    if (present.every((p) => p.$1.networks.isNotEmpty)) return null;
  }
  return present.first.$2;
}

bool _isTailscale(int ip) => (ip >> 22) == (100 << 2 | 1);

/// Why [wakeRelayFor] chose [relay] for [host] (or nothing, to wake it from
/// this device), in a few words for the wake's log; the server's log says
/// the same of its choice (wake_router::router_reason).
String wakeRouteReason(
  Host host,
  Host? relay,
  List<Host> hosts,
  List<WakeRouterEntry> routers, {
  int? resolved,
}) {
  if (host.wakeViaId != null) {
    return relay == null
        ? 'its Wake Through is no longer saved here'
        : 'its Wake Through';
  }
  final ip = ipv4ToInt(host.address) ?? resolved;
  if (relay == null) {
    if (routers.isEmpty) return 'no Wake Through, and no Wake Routers set up';
    if (routers.any((r) => r.id == host.id)) {
      return 'it is a Wake Router itself';
    }
    if (ip != null && _isTailscale(ip)) {
      return 'a Tailscale address is reached directly';
    }
    final served = <String>[
      for (final r in routers)
        if (hosts.where((h) => h.id == r.id).firstOrNull case final h?)
          ...r.servedNetworks(h.address).map((n) => '$n'),
    ];
    if (served.isEmpty) {
      return 'none of the Wake Routers is a saved host any more';
    }
    return 'no Wake Router serves ${ip == null ? 'it' : intToIpv4(ip)} '
        '(they serve ${served.join(', ')})';
  }
  final entry = routers.where((r) => r.id == relay.id).firstOrNull;
  if (ip != null && entry != null) {
    final net = entry
        .servedNetworks(relay.address)
        .where((n) => n.contains(ip))
        .firstOrNull;
    if (net != null) return 'Wake Router, matched network $net';
    return "Wake Router, default: the first router, as some routers' "
        "networks aren't known yet";
  }
  return "Wake Router, default: the first router, as its address isn't known";
}
