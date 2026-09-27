import 'dart:io';

/// An IPv4 network, as `192.168.1.0/24`.
class Ipv4Net {
  const Ipv4Net(this.address, this.prefix);

  /// The network's first address, as a 32-bit number.
  final int address;
  final int prefix;

  int get _mask => prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;

  /// The network holding [ip] with [prefix] bits.
  factory Ipv4Net.around(int ip, int prefix) {
    final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    return Ipv4Net(ip & mask, prefix);
  }

  /// `192.168.1.0/24`, `192.168.1.7/24` (taken as its network) or a bare
  /// address (a /32); null if it's none of those.
  static Ipv4Net? tryParse(String text) {
    final parts = text.trim().split('/');
    if (parts.length > 2) return null;
    final ip = ipv4ToInt(parts[0]);
    final prefix = parts.length == 2 ? int.tryParse(parts[1]) : 32;
    if (ip == null || prefix == null || prefix < 0 || prefix > 32) return null;
    return Ipv4Net.around(ip, prefix);
  }

  bool contains(int ip) => (ip & _mask) == address;

  /// The network's broadcast address.
  int get broadcast => address | (~_mask & 0xFFFFFFFF);

  @override
  String toString() => '${intToIpv4(address)}/$prefix';

  @override
  bool operator ==(Object other) =>
      other is Ipv4Net && other.address == address && other.prefix == prefix;

  @override
  int get hashCode => Object.hash(address, prefix);
}

/// `192.168.1.7` as a number, or null if [text] isn't a dotted IPv4 address.
int? ipv4ToInt(String text) {
  final p = text.trim().split('.');
  if (p.length != 4) return null;
  var n = 0;
  for (final part in p) {
    final v = int.tryParse(part);
    if (v == null || v < 0 || v > 255 || part.isEmpty) return null;
    n = (n << 8) | v;
  }
  return n;
}

String intToIpv4(int n) =>
    '${(n >> 24) & 255}.${(n >> 16) & 255}.${(n >> 8) & 255}.${n & 255}';

/// A private address, of the kind a home or office network uses (not the
/// internet, loopback, link-local or Tailscale's range).
bool isLanAddress(int ip) =>
    (ip >> 24) == 10 ||
    (ip >> 20) == (172 << 4 | 1) ||
    (ip >> 16) == (192 << 8 | 168);

/// One of a router's network interfaces, and the network it's on.
class RouterInterface {
  const RouterInterface(this.name, this.ip, this.net);

  final String name;
  final int ip;
  final Ipv4Net net;

  @override
  String toString() => '$name ${intToIpv4(ip)} $net';
}

/// Lists a machine's IPv4 interfaces, both ways a router may be able to:
/// iproute2's `ip` (Asuswrt, OpenWrt, most Linux) and `ifconfig` (older
/// firmware, BusyBox builds without `ip`). [parseRouterInterfaces] reads
/// either, or both.
String routerInterfacesCommand({String extraPath = '/usr/sbin:/sbin'}) =>
    '${extraPath.isEmpty ? '' : 'PATH="\$PATH:$extraPath"; export PATH; '}'
    'ip -4 -o addr show 2>/dev/null; echo; ifconfig 2>/dev/null; exit 0';

final RegExp _ipLine = RegExp(
  r'^\s*\d+:\s+(\S+)\s+inet\s+(\d+\.\d+\.\d+\.\d+)/(\d+)',
);
final RegExp _ifconfigOld = RegExp(
  r'inet addr:(\d+\.\d+\.\d+\.\d+).*Mask:(\d+\.\d+\.\d+\.\d+)',
);
final RegExp _ifconfigNew = RegExp(
  r'inet (\d+\.\d+\.\d+\.\d+)\s+netmask\s+(0x[0-9a-fA-F]{8}|\d+\.\d+\.\d+\.\d+)',
);

/// A safe interface name to put in a command.
final RegExp safeInterfaceName = RegExp(r'^[A-Za-z0-9._-]{1,32}$');

/// The IPv4 interfaces in the output of [routerInterfacesCommand], each
/// once, with names that are safe to pass back to the router.
List<RouterInterface> parseRouterInterfaces(String output) {
  final out = <RouterInterface>[];
  void add(String name, String ipText, int? prefix) {
    name = name.split('@').first;
    if (name.endsWith(':')) name = name.substring(0, name.length - 1);
    final ip = ipv4ToInt(ipText);
    if (ip == null || prefix == null || !safeInterfaceName.hasMatch(name)) {
      return;
    }
    final i = RouterInterface(name, ip, Ipv4Net.around(ip, prefix));
    if (!out.any((o) => o.name == i.name && o.ip == i.ip)) out.add(i);
  }

  String? current;
  for (final line in output.split('\n')) {
    final ip = _ipLine.firstMatch(line);
    if (ip != null) {
      add(ip[1]!, ip[2]!, int.tryParse(ip[3]!));
      current = null;
      continue;
    }
    if (line.trim().isEmpty) {
      current = null;
      continue;
    }
    // ifconfig: a block per interface, its name first on an unindented line.
    if (!line.startsWith(' ') && !line.startsWith('\t')) {
      current = line.split(RegExp(r'\s+')).first;
    }
    if (current == null) continue;
    final old = _ifconfigOld.firstMatch(line);
    if (old != null) {
      add(current, old[1]!, _maskBits(old[2]!));
      continue;
    }
    final neu = _ifconfigNew.firstMatch(line);
    if (neu != null) add(current, neu[1]!, _maskBits(neu[2]!));
  }
  return out;
}

int? _maskBits(String mask) {
  final n = mask.startsWith('0x')
      ? int.tryParse(mask.substring(2), radix: 16)
      : ipv4ToInt(mask);
  if (n == null) return null;
  var bits = 0;
  while (bits < 32 && (n >> (31 - bits)) & 1 == 1) {
    bits++;
  }
  return bits;
}

/// Bridges a machine makes for its own containers and virtual machines
/// (Docker, libvirt), which no sleeping computer is on.
final RegExp _virtualBridge = RegExp(
  r'^(docker\d|br-[0-9a-f]{12}$|virbr|veth|lxc|cni|podman)',
);

/// An interface a sleeping machine could be on: a private network, not
/// the internet, loopback, a VPN's single address or a container bridge.
bool _wakeable(RouterInterface i) =>
    isLanAddress(i.ip) && i.net.prefix < 31 && !_virtualBridge.hasMatch(i.name);

/// The networks worth waking on, from a router's interfaces: its LAN sides.
List<Ipv4Net> lanNetworks(List<RouterInterface> interfaces) {
  final nets = <Ipv4Net>[];
  for (final i in interfaces) {
    if (!_wakeable(i)) continue;
    if (!nets.contains(i.net)) nets.add(i.net);
  }
  return nets;
}

/// Where a router should send a machine's magic packet: the interfaces on
/// the machine's network, or, where its address isn't known or none match,
/// every LAN side.
List<RouterInterface> interfacesToWake(
  List<RouterInterface> interfaces,
  int? target,
) {
  final lan = interfaces.where(_wakeable).toList();
  if (target != null) {
    final matched = lan.where((i) => i.net.contains(target)).toList();
    if (matched.isNotEmpty) return matched;
  }
  return lan;
}

/// [address]'s IPv4 address as a number: the address itself, or what the
/// name resolves to. Null if it has none (or doesn't resolve in time).
Future<int?> resolveIpv4(String address) async {
  final literal = ipv4ToInt(address);
  if (literal != null) return literal;
  if (InternetAddress.tryParse(address) != null) return null; // IPv6
  try {
    final found = await InternetAddress.lookup(
      address,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 2));
    return found.isEmpty ? null : ipv4ToInt(found.first.address);
  } catch (_) {
    return null;
  }
}

/// A router machines wake through (Settings, Connections), and the networks
/// it serves: those it has an interface on, read from it over SSH, or set
/// by hand. None known yet means its own address's /24.
class WakeRouterEntry {
  const WakeRouterEntry(
    this.id, {
    this.networks = const <Ipv4Net>[],
    this.manual = false,
  });

  /// The router's saved SSH host.
  final String id;
  final List<Ipv4Net> networks;

  /// Set by hand, so reading the router's interfaces doesn't replace them.
  final bool manual;

  /// The networks it serves, falling back to [routerAddress]'s /24.
  List<Ipv4Net> servedNetworks(String routerAddress) {
    if (networks.isNotEmpty) return networks;
    final ip = ipv4ToInt(routerAddress);
    return ip == null ? const <Ipv4Net>[] : <Ipv4Net>[Ipv4Net.around(ip, 24)];
  }

  WakeRouterEntry copyWith({List<Ipv4Net>? networks, bool? manual}) =>
      WakeRouterEntry(
        id,
        networks: networks ?? this.networks,
        manual: manual ?? this.manual,
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'networks': <String>[for (final n in networks) '$n'],
    if (manual) 'manual': true,
  };

  static WakeRouterEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    final nets = json['networks'];
    return WakeRouterEntry(
      id,
      networks: <Ipv4Net>[
        if (nets is List)
          for (final n in nets)
            if (n is String && Ipv4Net.tryParse(n) != null)
              Ipv4Net.tryParse(n)!,
      ],
      manual: json['manual'] == true,
    );
  }
}
