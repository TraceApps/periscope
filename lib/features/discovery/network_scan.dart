import 'package:flutter/foundation.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

import '../hosts/model/host.dart';

/// A service found on the network.
class FoundService {
  const FoundService(this.protocol, this.port);

  final Protocol protocol;
  final int port;

  @override
  bool operator ==(Object other) =>
      other is FoundService && other.protocol == protocol && other.port == port;

  @override
  int get hashCode => Object.hash(protocol, port);
}

/// A machine found on the network, and what it offers.
class FoundHost {
  FoundHost(this.address);

  final String address;
  String? name;

  /// From an Avahi workstation record, which Linux machines publish with
  /// their MAC address in the name: enough to set up Wake-on-LAN unasked.
  String? mac;
  final Set<FoundService> services = <FoundService>{};

  /// The name to show: a proper name when one was found.
  String get label => name ?? address;
}

/// Which protocol listens on a port by convention.
Protocol? protocolForPort(int port) => switch (port) {
  22 => Protocol.ssh,
  3389 => Protocol.rdp,
  >= 5900 && <= 5909 => Protocol.vnc,
  _ => null,
};

/// The /24 networks this device is on, from its private IPv4 addresses. A
/// sweep wider than a /24 takes too long to be worth the wait on a phone.
Future<List<String>> localPrefixes() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  final prefixes = <String>{};
  for (final i in interfaces) {
    // Container and VM bridges are this machine's own plumbing, not the
    // network anyone is looking for hosts on.
    if (isVirtualInterface(i.name)) continue;
    for (final a in i.addresses) {
      if (isPrivateIPv4(a.address)) {
        prefixes.add(a.address.substring(0, a.address.lastIndexOf('.')));
      }
    }
  }
  return prefixes.toList();
}

/// Docker, libvirt, VirtualBox, VMware and similar bridges.
bool isVirtualInterface(String name) => RegExp(
  r'^(docker|br-|virbr|veth|vmnet|vboxnet|podman|cni|flannel|lxc|lxd|tailscale|tun|wg)',
).hasMatch(name);

/// RFC 1918 space: the networks worth sweeping. Tailscale's 100.64/10 is
/// left out; its devices are listed properly by the Tailscale source.
bool isPrivateIPv4(String address) {
  final p = address.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((x) => x == null)) return false;
  final a = p[0]!;
  final b = p[1]!;
  return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

/// Finds SSH, RDP and VNC servers nearby, by asking (mDNS) and by knocking
/// (a TCP sweep of the local /24s). Asking finds names and MACs; knocking
/// finds everything that does not advertise, which includes every Windows
/// machine.
class NetworkScanner {
  /// Tests: never knock on the real network (screenshots of Find Hosts
  /// scanned the developer's LAN, and some remote desktop servers keep a
  /// session open for every knock). Sweeping the local network, mDNS and
  /// name lookups do nothing while it's on, nor do the quiet background
  /// checks for what a host runs and its MAC address (learnOsQuietly,
  /// learnMacQuietly); a sweep of given addresses still runs.
  @visibleForTesting
  static bool offline = false;

  /// Whether [offline] is on, for the other background checks that honor it.
  static bool get isOffline => offline;

  /// Tests: what sweeping the local network finds while [offline] is on.
  @visibleForTesting
  static List<FoundHost> Function() offlineFinds = () => const <FoundHost>[];

  NetworkScanner({
    this.ports = defaultPorts,
    this.timeout = const Duration(milliseconds: 500),
    this.concurrency = 96,
    this.classify = protocolForPort,
  });

  final List<int> ports;

  static const List<int> defaultPorts = <int>[22, 3389, 5900, 5901];

  /// Which protocol an open port means. Replaceable so tests can listen on
  /// ports the conventions do not cover.
  final Protocol? Function(int port) classify;
  final Duration timeout;
  final int concurrency;

  final Map<String, FoundHost> _found = <String, FoundHost>{};

  /// Everything found so far, most services first.
  List<FoundHost> get found {
    final list = _found.values.toList()
      ..sort((a, b) {
        final byServices = b.services.length.compareTo(a.services.length);
        return byServices != 0 ? byServices : a.label.compareTo(b.label);
      });
    return list;
  }

  FoundHost _host(String address) =>
      _found.putIfAbsent(address, () => FoundHost(address));

  /// Knocks on [ports] at every address given, calling [onChange] as hosts
  /// turn up.
  Future<void> sweep(
    Iterable<String> addresses, {
    VoidCallback? onChange,
  }) async {
    final jobs = <(String, int)>[
      for (final a in addresses)
        for (final p in ports) (a, p),
    ];
    var next = 0;
    Future<void> worker() async {
      while (next < jobs.length) {
        final (address, port) = jobs[next++];
        Socket? s;
        try {
          s = await Socket.connect(address, port, timeout: timeout);
          final protocol = classify(port);
          if (protocol != null) {
            _host(address).services.add(FoundService(protocol, port));
            onChange?.call();
          }
        } catch (_) {
          // Closed, filtered or nobody there.
        } finally {
          s?.destroy();
        }
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < concurrency; i++) worker(),
    ]);
  }

  /// Sweeps every local /24.
  Future<void> sweepLocal({VoidCallback? onChange}) async {
    if (offline) {
      final finds = offlineFinds();
      for (final f in finds) {
        _host(f.address)
          ..name ??= f.name
          ..mac ??= f.mac
          ..services.addAll(f.services);
      }
      if (finds.isNotEmpty) onChange?.call();
      return;
    }
    final prefixes = await localPrefixes();
    await sweep(<String>[
      for (final p in prefixes)
        for (var i = 1; i < 255; i++) '$p.$i',
    ], onChange: onChange);
  }

  static const Map<String, Protocol> _mdnsTypes = <String, Protocol>{
    '_ssh._tcp.local': Protocol.ssh,
    '_rfb._tcp.local': Protocol.vnc,
    '_rdp._tcp.local': Protocol.rdp,
  };

  /// Asks the network over mDNS for advertised services and workstations.
  Future<void> browse({VoidCallback? onChange}) async {
    if (offline) return;
    final client = MDnsClient(
      rawDatagramSocketFactory:
          (
            host,
            int port, {
            bool reuseAddress = true,
            bool reusePort = false,
            int ttl = 1,
          }) =>
              // reusePort lets this share 5353 with Avahi on Linux, which already
              // holds it.
              RawDatagramSocket.bind(
                host,
                port,
                reuseAddress: true,
                reusePort: !Platform.isWindows && !Platform.isAndroid,
                ttl: ttl,
              ),
    );
    try {
      await client.start();
    } catch (_) {
      return;
    }
    try {
      for (final entry in _mdnsTypes.entries) {
        await for (final ptr in client.lookup<PtrResourceRecord>(
          ResourceRecordQuery.serverPointer(entry.key),
          timeout: const Duration(seconds: 2),
        )) {
          await for (final srv in client.lookup<SrvResourceRecord>(
            ResourceRecordQuery.service(ptr.domainName),
            timeout: const Duration(seconds: 1),
          )) {
            await for (final ip in client.lookup<IPAddressResourceRecord>(
              ResourceRecordQuery.addressIPv4(srv.target),
              timeout: const Duration(seconds: 1),
            )) {
              final host = _host(ip.address.address)
                ..services.add(FoundService(entry.value, srv.port));
              host.name ??= _shortName(srv.target);
              onChange?.call();
            }
          }
        }
      }
      // Avahi's workstation records: "desk [aa:bb:cc:dd:ee:ff]._workstation".
      await for (final ptr in client.lookup<PtrResourceRecord>(
        ResourceRecordQuery.serverPointer('_workstation._tcp.local'),
        timeout: const Duration(seconds: 2),
      )) {
        final parsed = parseWorkstation(ptr.domainName);
        if (parsed == null) continue;
        await for (final srv in client.lookup<SrvResourceRecord>(
          ResourceRecordQuery.service(ptr.domainName),
          timeout: const Duration(seconds: 1),
        )) {
          await for (final ip in client.lookup<IPAddressResourceRecord>(
            ResourceRecordQuery.addressIPv4(srv.target),
            timeout: const Duration(seconds: 1),
          )) {
            final host = _host(ip.address.address);
            host.name ??= parsed.$1;
            host.mac ??= parsed.$2;
            onChange?.call();
          }
        }
      }
    } finally {
      client.stop();
    }
  }

  /// Fills in names for hosts that only have an address, from reverse DNS.
  Future<void> resolveNames({VoidCallback? onChange}) async {
    if (offline) return;
    await Future.wait(<Future<void>>[
      for (final h in _found.values.where(
        (h) => h.name == null && h.services.isNotEmpty,
      ))
        () async {
          try {
            final r = await InternetAddress(h.address)
                .reverse()
                .timeout(const Duration(seconds: 2));
            if (r.host != h.address) {
              h.name = _shortName(r.host);
              onChange?.call();
            }
          } catch (_) {}
        }(),
    ]);
  }

  static String _shortName(String fqdn) {
    final trimmed = fqdn.endsWith('.')
        ? fqdn.substring(0, fqdn.length - 1)
        : fqdn;
    return trimmed.endsWith('.local')
        ? trimmed.substring(0, trimmed.length - 6)
        : trimmed;
  }
}

/// Splits an Avahi workstation name into host name and MAC address.
(String, String)? parseWorkstation(String domainName) {
  final m = RegExp(r'^(.+?) \[([0-9a-fA-F:]{17})\]\._workstation\._tcp')
      .firstMatch(domainName);
  if (m == null) return null;
  final mac = normalizeMac(m.group(2)!);
  return mac == null ? null : (m.group(1)!, mac);
}

/// Android drops multicast packets unless an app holds a multicast lock,
/// which makes mDNS silently find nothing. No-op elsewhere.
Future<T> withMulticastLock<T>(Future<T> Function() body) async {
  if (!Platform.isAndroid) return body();
  const channel = MethodChannel('app.periscope/multicast');
  try {
    await channel.invokeMethod<void>('acquire');
  } catch (_) {}
  try {
    return await body();
  } finally {
    try {
      await channel.invokeMethod<void>('release');
    } catch (_) {}
  }
}
