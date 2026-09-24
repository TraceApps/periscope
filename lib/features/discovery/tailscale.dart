import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../hosts/model/host.dart';

/// A machine on the tailnet.
class TailnetDevice {
  const TailnetDevice({
    required this.name,
    required this.address,
    required this.os,
    required this.online,
  });

  final String name;

  /// The device's Tailscale IPv4 address (100.x.y.z).
  final String address;
  final String os;
  final bool online;

  /// A reasonable first guess at how to reach it: Windows is RDP, a Mac is
  /// screen sharing (VNC), anything else is SSH.
  Protocol get likelyProtocol => switch (os.toLowerCase()) {
    'windows' => Protocol.rdp,
    'macos' => Protocol.vnc,
    _ => Protocol.ssh,
  };
}

String _shortName(String name) {
  final trimmed = name.endsWith('.')
      ? name.substring(0, name.length - 1)
      : name;
  final dot = trimmed.indexOf('.');
  return dot < 0 ? trimmed : trimmed.substring(0, dot);
}

String? _ipv4(Iterable<Object?> addresses) {
  for (final a in addresses) {
    // The API gives bare addresses; nothing gives CIDR here, but be safe.
    final s = '$a'.split('/').first;
    if (RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(s)) return s;
  }
  return null;
}

/// Parses `tailscale status --json`: peers, plus this device.
List<TailnetDevice> parseTailscaleStatus(String json) {
  final root = jsonDecode(json);
  if (root is! Map) return const <TailnetDevice>[];
  final nodes = <Object?>[
    ...((root['Peer'] as Map?)?.values ?? const <Object?>[]),
  ];
  final devices = <TailnetDevice>[];
  for (final n in nodes) {
    if (n is! Map) continue;
    final address = _ipv4((n['TailscaleIPs'] as List?) ?? const <Object?>[]);
    final name = (n['HostName'] as String?) ?? (n['DNSName'] as String?);
    if (address == null || name == null) continue;
    devices.add(
      TailnetDevice(
        name: _shortName(name),
        address: address,
        os: (n['OS'] as String?) ?? '',
        online: n['Online'] == true,
      ),
    );
  }
  devices.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return devices;
}

/// Parses the Tailscale API's `GET /api/v2/tailnet/-/devices`.
List<TailnetDevice> parseTailscaleApiDevices(String json) {
  final root = jsonDecode(json);
  final list = root is Map ? root['devices'] : null;
  if (list is! List) return const <TailnetDevice>[];
  final devices = <TailnetDevice>[];
  for (final d in list) {
    if (d is! Map) continue;
    final address = _ipv4((d['addresses'] as List?) ?? const <Object?>[]);
    final name = (d['hostname'] as String?) ?? (d['name'] as String?);
    if (address == null || name == null) continue;
    devices.add(
      TailnetDevice(
        name: _shortName(name),
        address: address,
        os: (d['os'] as String?) ?? '',
        online: d['connectedToControl'] == true,
      ),
    );
  }
  devices.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return devices;
}

/// Reads the tailnet from the `tailscale` command on this machine, when it
/// has one. Null when it does not, or it is not logged in.
Future<List<TailnetDevice>?> tailnetFromLocalCli() async {
  if (Platform.isAndroid || Platform.isIOS) return null;
  try {
    final r = await Process.run('tailscale', <String>['status', '--json']);
    if (r.exitCode != 0) return null;
    return parseTailscaleStatus(r.stdout as String);
  } on ProcessException {
    return null;
  }
}

class TailscaleApiException implements Exception {
  const TailscaleApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads the tailnet through the Tailscale API with an access token, for
/// devices (a phone, say) where the tailscale command is not available.
Future<List<TailnetDevice>> tailnetFromApi(
  String token, {
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final response = await c
        .get(
          Uri.parse('https://api.tailscale.com/api/v2/tailnet/-/devices'),
          headers: <String, String>{'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));
    switch (response.statusCode) {
      case 200:
        return parseTailscaleApiDevices(response.body);
      case 401:
      case 403:
        throw const TailscaleApiException(
          'Tailscale did not accept the token. It may have expired; access '
          'tokens last at most 90 days.',
        );
      default:
        throw TailscaleApiException(
          'Tailscale answered with status ${response.statusCode}.',
        );
    }
  } finally {
    if (client == null) c.close();
  }
}
