import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:multicast_dns/multicast_dns.dart';

import '../discovery/network_scan.dart';
import '../hosts/model/host.dart';
import 'mac_lookup.dart';
import '../terminal/ssh_run.dart';

/// Finds a host's MAC address without asking the user for it.
///
/// Android keeps the network's address table from apps, so a phone cannot
/// simply read the MAC of a machine it is talking to the way a computer can.
/// Instead this asks around, in order of cost:
///
/// 1. this computer's ARP table (desktop only; see [macFromArpTable]),
/// 2. the machine itself, with a NetBIOS name query, which Windows answers
///    with its network card's address,
/// 3. mDNS, where many Linux machines (Avahi) announce their address,
/// 4. an SSH host on the machine's network, such as its router, which can
///    read its own table after pinging the machine.
///
/// Each step is a convenience: any failure just moves on to the next, and
/// null means none of them knew.
class MacFinder {
  const MacFinder({
    this.arp = macFromArpTable,
    this.netbios = macFromNetbios,
    this.mdns = macFromMdns,
  });

  final Future<String?> Function(String address) arp;
  final Future<String?> Function(String address) netbios;
  final Future<String?> Function(String address) mdns;

  /// Tries every way that needs nothing from the user. [relay], an open SSH
  /// connection to a machine on [host]'s network, is tried last.
  Future<String?> find(Host host, {SSHClient? relay}) async {
    // A host reached through an SSH tunnel is not on this network, so only
    // the relay can see it.
    final local = host.jumpHostId == null;
    final ip = await _ipv4(host.address);
    if (local && ip != null) {
      for (final (name, step) in <(String, Future<String?> Function(String))>[
        ('ARP', arp),
        if (isLanAddress(ip)) ('NetBIOS', netbios),
        ('mDNS', mdns),
      ]) {
        final mac = await _quietly(() => step(ip));
        debugPrint('MAC ${host.label} ($ip) by $name: ${mac ?? 'none'}');
        if (mac != null) return mac;
      }
    } else {
      debugPrint(
        'MAC ${host.label}: not looked up here '
        '(${ip == null ? 'no IPv4 address' : 'tunneled'})',
      );
    }
    if (relay != null) return through(host, relay);
    return null;
  }

  /// Asks [relay], an SSH connection to another machine on [host]'s
  /// network, to look [host] up in its address table.
  Future<String?> through(Host host, SSHClient relay) async {
    final ip = await _ipv4(host.address);
    if (ip == null) return null;
    final mac = await _quietly(() => macThroughRelay(relay, ip));
    debugPrint('MAC ${host.label} ($ip) through SSH: ${mac ?? 'none'}');
    return mac;
  }

  static Future<String?> _quietly(Future<String?> Function() step) async {
    try {
      final mac = normalizeMac(await step() ?? '');
      if (mac == null ||
          mac == '00:00:00:00:00:00' ||
          mac == 'ff:ff:ff:ff:ff:ff') {
        return null;
      }
      return mac;
    } catch (e) {
      debugPrint('MAC lookup failed: $e');
      return null;
    }
  }
}

Future<String?> _ipv4(String address) async {
  final literal = InternetAddress.tryParse(address);
  if (literal != null) {
    return literal.type == InternetAddressType.IPv4 ? literal.address : null;
  }
  try {
    final found = await InternetAddress.lookup(
      address,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 2));
    return found.firstOrNull?.address;
  } catch (_) {
    return null;
  }
}

/// A private network address: 10/8, 172.16/12 or 192.168/16. Not Tailscale's
/// 100.64/10, where a machine answers from a virtual network card whose
/// address is no use for waking it.
bool isLanAddress(String ip) {
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((x) => x == null)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

// NetBIOS -------------------------------------------------------------------

/// A NetBIOS node status request (RFC 1002, 4.2.17) for the wildcard name.
@visibleForTesting
Uint8List netbiosStatusRequest(int id) {
  final b = BytesBuilder()
    ..add(<int>[id >> 8 & 0xff, id & 0xff]) // transaction id
    ..add(<int>[0, 0]) // flags: a plain query
    ..add(<int>[0, 1, 0, 0, 0, 0, 0, 0]) // one question
    // "*" padded with zeros to 16 bytes, each byte as two letters A to P.
    ..addByte(32)
    ..add('CK'.codeUnits)
    ..add(List<int>.filled(30, 0x41))
    ..addByte(0)
    ..add(<int>[0, 0x21, 0, 1]); // NBSTAT, IN
  return b.toBytes();
}

/// The unit ID (the MAC address) from a node status response, or null.
/// Samba answers with zeros there, which the caller discards.
@visibleForTesting
String? parseNetbiosStatus(Uint8List r) {
  try {
    var i = 12;
    // The answer's name: a pointer, or labels up to a zero byte.
    if (r[i] & 0xc0 == 0xc0) {
      i += 2;
    } else {
      while (r[i] != 0) {
        i += r[i] + 1;
      }
      i += 1;
    }
    // Type, class, TTL and data length.
    if (r[i] != 0 || r[i + 1] != 0x21) return null;
    i += 10;
    final names = r[i];
    i += 1 + names * 18;
    if (i + 6 > r.length) return null;
    return <int>[for (var k = 0; k < 6; k++) r[i + k]]
        .map((x) => x.toRadixString(16).padLeft(2, '0'))
        .join(':');
  } on RangeError {
    return null;
  }
}

/// Asks [ip] for its NetBIOS node status on UDP 137. Windows answers with
/// the MAC of the network card the question arrived on.
Future<String?> macFromNetbios(
  String ip, {
  Duration timeout = const Duration(milliseconds: 1500),
  @visibleForTesting int port = 137,
}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final done = Completer<String?>();
  final id = DateTime.now().microsecondsSinceEpoch & 0xffff;
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final d = socket.receive();
    if (d == null || d.address.address != ip || d.data.length < 14) return;
    if ((d.data[0] << 8 | d.data[1]) != id) return;
    if (!done.isCompleted) done.complete(parseNetbiosStatus(d.data));
  });
  try {
    final request = netbiosStatusRequest(id);
    final target = InternetAddress(ip);
    // UDP may drop one; ask twice.
    socket.send(request, target, port);
    Timer(const Duration(milliseconds: 500), () {
      if (!done.isCompleted) socket.send(request, target, port);
    });
    return await done.future.timeout(timeout, onTimeout: () => null);
  } finally {
    await sub.cancel();
    socket.close();
  }
}

// mDNS ------------------------------------------------------------------------

/// Looks for an Avahi workstation record ("desk [aa:bb:..]") whose host has
/// address [ip].
Future<String?> macFromMdns(String ip) => withMulticastLock(() async {
  final client = MDnsClient(
    rawDatagramSocketFactory:
        (
          host,
          int port, {
          bool reuseAddress = true,
          bool reusePort = false,
          int ttl = 1,
        }) => RawDatagramSocket.bind(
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
    return null;
  }
  try {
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
        await for (final a in client.lookup<IPAddressResourceRecord>(
          ResourceRecordQuery.addressIPv4(srv.target),
          timeout: const Duration(seconds: 1),
        )) {
          if (a.address.address == ip) return parsed.$2;
        }
      }
    }
    return null;
  } finally {
    client.stop();
  }
});

// Relay -----------------------------------------------------------------------

/// Pings [ip] from the relay, so the relay learns its address, then reads
/// the relay's table. A relay that reaches [ip] through a router says
/// `routed` instead: its table would hold the router's address, not the
/// host's. [ip] must be a literal IPv4 address, which is what keeps it safe
/// to put in a command.
@visibleForTesting
String relayArpCommand(String ip) {
  assert(InternetAddress.tryParse(ip)?.type == InternetAddressType.IPv4);
  return 'if ip route get $ip 2>/dev/null | grep -q " via "; then '
      'echo routed; exit 0; fi; '
      'ping -c 1 -W 1 $ip >/dev/null 2>&1; '
      'cat /proc/net/arp 2>/dev/null || ip neigh show $ip 2>/dev/null';
}

/// Reads `ip neigh` output: "192.168.1.5 dev br0 lladdr aa:bb:.. REACHABLE".
@visibleForTesting
String? parseIpNeigh(String output, String ip) {
  for (final line in output.split('\n')) {
    final f = line.trim().split(RegExp(r'\s+'));
    final at = f.indexOf('lladdr');
    if (f.isEmpty || f[0] != ip || at < 0 || at + 1 >= f.length) continue;
    return normalizeMac(f[at + 1]);
  }
  return null;
}

Future<String?> macThroughRelay(SSHClient relay, String ip) async {
  final out = String.fromCharCodes(
    await relay.runWithin(relayArpCommand(ip), const Duration(seconds: 8)),
  );
  return parseRelayArp(out, ip);
}

@visibleForTesting
String? parseRelayArp(String out, String ip) {
  if (out.trim() == 'routed') return null;
  return parseLinuxArp(out, ip) ?? parseIpNeigh(out, ip);
}
