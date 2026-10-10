import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// What a wake attempt actually did, so the UI can explain itself rather than
/// showing a spinner and hoping.
class WakeResult {
  const WakeResult({
    required this.targets,
    required this.arpCaveat,
    this.error,
    this.through = const <String>[],
  });

  /// Human-readable list of where packets were sent, e.g. `198.51.100.255:9`.
  final List<String> targets;

  /// The router or computers it went out through, by name, for the wake
  /// dialog's "Sent through ..." line; empty when sent from this device.
  final List<String> through;

  /// True when the only route to this host is unicast across a subnet
  /// boundary, which depends on the last-hop router still holding an ARP entry.
  final bool arpCaveat;

  final Object? error;

  bool get sent => error == null && targets.isNotEmpty;
}

/// Sends Wake-on-LAN magic packets.
///
/// Most WoL tools send one broadcast and call it done, which fails in two very
/// common situations. This sends every form that can work and tells the caller
/// which one carried a caveat.
///
/// What was learned the hard way:
///
/// * **Broadcast cannot cross a router.** If the target is on a different
///   subnet, a broadcast magic packet will never reach it.
/// * **Unicast can.** A NIC armed with `wol g` wakes on the magic payload
///   whether the frame arrived by broadcast or unicast, so a unicast packet
///   addressed to the sleeping host's IP routes normally and works.
/// * **But unicast depends on ARP.** The last-hop router has to turn that IP
///   into a MAC, and a sleeping host cannot answer ARP. It therefore only works
///   while the router's ARP entry is still cached, which is why unicast WoL
///   appears to work right after the machine sleeps and mysteriously stops
///   later. A static ARP entry on that router is the durable fix.
class WakeService {
  const WakeService();

  /// Ports that WoL implementations listen on by convention. Neither is
  /// privileged and the packet is tiny, so sending to both costs nothing.
  static const List<int> _ports = <int>[9, 7];

  /// Builds the 102-byte magic packet: six `0xFF` bytes followed by the target
  /// MAC repeated sixteen times.
  static Uint8List buildMagicPacket(String mac) {
    final hex = mac.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (hex.length != 12) {
      throw ArgumentError.value(mac, 'mac', 'expected 12 hex digits');
    }
    final bytes = Uint8List(6 + 16 * 6);
    for (var i = 0; i < 6; i++) {
      bytes[i] = 0xFF;
    }
    final macBytes = <int>[
      for (var i = 0; i < 12; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
    for (var rep = 0; rep < 16; rep++) {
      for (var b = 0; b < 6; b++) {
        bytes[6 + rep * 6 + b] = macBytes[b];
      }
    }
    return bytes;
  }

  /// Derives the subnet-directed broadcast address for an IPv4 address.
  ///
  /// Assumes a /24, which is right for almost every home and small office
  /// network. It is a heuristic, not a lookup: we cannot know the remote
  /// prefix length, and guessing /24 is far more useful than not trying.
  static String? subnetBroadcastFor(String address) {
    final parts = address.split('.');
    if (parts.length != 4) return null;
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return null;
    }
    return '${parts[0]}.${parts[1]}.${parts[2]}.255';
  }

  static bool _isIpv4(String s) => subnetBroadcastFor(s) != null;

  /// Sends the magic packet by every route that could plausibly reach [mac].
  ///
  /// [address] is the host's IP or hostname, used to derive the subnet
  /// broadcast and the unicast target. [sameSubnet] tells us whether the
  /// caller believes the host shares our broadcast domain; when false, the
  /// unicast route is the only one that can work and the ARP caveat applies.
  Future<WakeResult> wake({
    required String mac,
    String? address,
    bool sameSubnet = true,
  }) async {
    final Uint8List packet;
    try {
      packet = buildMagicPacket(mac);
    } catch (e) {
      return WakeResult(targets: const <String>[], arpCaveat: false, error: e);
    }

    final destinations = <InternetAddress>[];
    final labels = <String>[];

    void addTarget(String ip) {
      final parsed = InternetAddress.tryParse(ip);
      if (parsed == null) return;
      destinations.add(parsed);
      labels.add(ip);
    }

    // Limited broadcast. Reaches our own segment only, never routed.
    addTarget('255.255.255.255');

    var usedUnicast = false;
    if (address != null && _isIpv4(address)) {
      final bcast = subnetBroadcastFor(address);
      if (bcast != null) addTarget(bcast);
      // Unicast is the one that survives a router hop.
      addTarget(address);
      usedUnicast = true;
    }

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final sentLabels = <String>[];
      for (var i = 0; i < destinations.length; i++) {
        for (final port in _ports) {
          socket.send(packet, destinations[i], port);
        }
        sentLabels.add('${labels[i]}:${_ports.join('/')}');
      }
      return WakeResult(
        targets: sentLabels,
        arpCaveat: usedUnicast && !sameSubnet,
      );
    } catch (e) {
      return WakeResult(targets: const <String>[], arpCaveat: false, error: e);
    } finally {
      socket?.close();
    }
  }
}
