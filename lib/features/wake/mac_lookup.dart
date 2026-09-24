import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

import '../hosts/model/host.dart';

/// The MAC address this computer's ARP table holds for [address], which it
/// has only for machines on its own network that it has just talked to.
///
/// Desktop only: Android has kept the ARP table from apps since version 10,
/// so there this is always null.
Future<String?> macFromArpTable(String address) async {
  try {
    final ip = await _ipv4(address);
    if (ip == null) return null;
    if (Platform.isLinux) {
      return parseLinuxArp(await File('/proc/net/arp').readAsString(), ip);
    }
    if (Platform.isWindows || Platform.isMacOS) {
      final args = Platform.isWindows ? <String>['-a', ip] : <String>['-n', ip];
      final out = await Process.run('arp', args);
      return parseArpOutput('${out.stdout}', ip);
    }
  } catch (_) {}
  return null;
}

Future<String?> _ipv4(String address) async {
  final literal = InternetAddress.tryParse(address);
  if (literal != null) {
    return literal.type == InternetAddressType.IPv4 ? literal.address : null;
  }
  final found = await InternetAddress.lookup(
    address,
    type: InternetAddressType.IPv4,
  ).timeout(const Duration(seconds: 2));
  return found.firstOrNull?.address;
}

/// Reads `/proc/net/arp`. Incomplete entries (flags 0x0, or an all-zero
/// address) are a lookup that got no answer, not a MAC.
@visibleForTesting
String? parseLinuxArp(String table, String ip) {
  for (final line in table.split('\n').skip(1)) {
    final f = line.trim().split(RegExp(r'\s+'));
    if (f.length < 4 || f[0] != ip || f[2] == '0x0') continue;
    final mac = normalizeMac(f[3]);
    if (mac != null && mac != '00:00:00:00:00:00') return mac;
  }
  return null;
}

/// Reads the output of `arp -a IP` (Windows, dashes) or `arp -n IP`
/// (macOS, colons, sometimes without leading zeros).
@visibleForTesting
String? parseArpOutput(String output, String ip) {
  for (final line in output.split('\n')) {
    if (!line.contains(ip)) continue;
    final m = RegExp(r'([0-9a-fA-F]{1,2}[:-]){5}[0-9a-fA-F]{1,2}')
        .firstMatch(line);
    if (m == null) continue;
    final padded = m
        .group(0)!
        .split(RegExp('[:-]'))
        .map((p) => p.padLeft(2, '0'))
        .join(':');
    final mac = normalizeMac(padded);
    if (mac != null &&
        mac != '00:00:00:00:00:00' &&
        mac != 'ff:ff:ff:ff:ff:ff') {
      return mac;
    }
  }
  return null;
}

/// Asks a Linux machine, over an open SSH connection, for the MAC of the
/// interface it reaches the rest of the network through. Null on anything
/// but Linux, or on any trouble; it is a convenience, never an error.
/// Prints the MAC of the interface holding the default route, on Linux.
@visibleForTesting
const String macCommand =
    "d=\$(ip route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if(\$i==\"dev\"){print \$(i+1);exit}}'); "
    '[ -n "\$d" ] && cat "/sys/class/net/\$d/address"';

Future<String?> macOverSsh(SSHClient client) async {
  try {
    final out = await client
        .run(macCommand)
        .timeout(const Duration(seconds: 5));
    final mac = normalizeMac(String.fromCharCodes(out).trim());
    return mac == '00:00:00:00:00:00' ? null : mac;
  } catch (_) {
    return null;
  }
}
