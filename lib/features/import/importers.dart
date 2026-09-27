import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import '../hosts/model/host.dart';
import '../tunnels/port_forward.dart';
import 'ssh_config.dart';

/// A host read from another app's file, before it becomes a [Host].
@immutable
class ImportedHost {
  const ImportedHost({
    required this.label,
    required this.address,
    required this.protocol,
    required this.port,
    this.username,
    this.password,
    this.resolution,
    this.playAudio,
    this.shareClipboard,
    this.tags = const <String>[],
    this.group,
    this.gateway,
    this.keyFiles = const <String>[],
    this.forwardAgent = false,
    this.forwards = const <PortForward>[],
    this.jumpVia,
    this.unsupported = const <String>[],
  });

  final String label;
  final String address;
  final Protocol protocol;
  final int port;
  final String? username;

  /// Only aRDP exports keep passwords readable; Remmina's are encrypted with
  /// a key that stays on the machine that made them.
  final String? password;
  final Resolution? resolution;
  final bool? playAudio;
  final bool? shareClipboard;
  final List<String> tags;

  /// The folder the other app kept it in, which becomes its group here.
  final String? group;

  /// The label of the host this one connects through (an SSH config's
  /// ProxyJump), found among the imported hosts or those already saved.
  final String? jumpVia;

  /// The Remote Desktop Gateway the file connects through, if any.
  final String? gateway;

  /// From an SSH config: the key files it signs in with, in the order ssh
  /// tries them (empty for ssh's defaults), whether it forwards the agent,
  /// its port forwards, and settings Periscope can't carry out.
  final List<String> keyFiles;
  final bool forwardAgent;
  final List<PortForward> forwards;
  final List<String> unsupported;

  /// Whether [h] is the same machine and service, so it is not added twice.
  bool sameAs(Host h) =>
      h.address.toLowerCase() == address.toLowerCase() &&
      h.port == port &&
      h.protocol == protocol;
}

/// Where a file came from, for the preview's wording.
enum ImportSource { rdpFile, remmina, ardp, sshConfig }

/// What a file held.
@immutable
class ImportResult {
  const ImportResult(this.source, this.hosts);
  final ImportSource source;
  final List<ImportedHost> hosts;
}

/// Reads any file Periscope can import from, or null when it is none of
/// them. `.rdp` files are often UTF-16, which is handled here too.
ImportResult? readImport(Uint8List bytes) {
  final text = decodeText(bytes);
  final trimmed = text.trimLeft();
  if (trimmed.startsWith('<') && trimmed.contains('CONNECTION_BEAN')) {
    final hosts = parseArdpXml(text);
    return hosts.isEmpty ? null : ImportResult(ImportSource.ardp, hosts);
  }
  if (RegExp(r'^\s*\[remmina\]', multiLine: true).hasMatch(text)) {
    final h = parseRemmina(text);
    return h == null
        ? null
        : ImportResult(ImportSource.remmina, <ImportedHost>[h]);
  }
  if (RegExp(
    r'^\s*full address:s:',
    multiLine: true,
    caseSensitive: false,
  ).hasMatch(text)) {
    final h = parseRdpFile(text);
    return h == null
        ? null
        : ImportResult(ImportSource.rdpFile, <ImportedHost>[h]);
  }
  if (RegExp(
    r'^\s*Host\s*=?\s*\S',
    multiLine: true,
    caseSensitive: false,
  ).hasMatch(text)) {
    final hosts = sshConfigHosts(text);
    return hosts.isEmpty ? null : ImportResult(ImportSource.sshConfig, hosts);
  }
  return null;
}

/// The hosts an OpenSSH config names, as imports. `Include`s are followed
/// when [readInclude] can read them (a config picked from somewhere else
/// can't reach the files it includes).
List<ImportedHost> sshConfigHosts(
  String text, {
  List<String> Function(String pattern)? readInclude,
}) {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
  final user = env['USER'] ?? env['USERNAME'] ?? '';
  final parsed = parseSshConfig(
    text,
    home: home,
    localUser: user,
    readInclude: readInclude,
  );
  return <ImportedHost>[
    for (final h in parsed)
      ImportedHost(
        label: h.alias,
        address: h.hostName,
        protocol: Protocol.ssh,
        port: h.port,
        username: h.user.isEmpty ? null : h.user,
        keyFiles: h.identityFiles,
        forwardAgent: h.forwardAgent,
        forwards: h.forwards,
        jumpVia: h.jumpAlias,
        unsupported: h.unsupported,
      ),
  ];
}

/// UTF-16 (either byte order, with its mark, as Windows writes `.rdp`
/// files) or UTF-8.
String decodeText(Uint8List b) {
  if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
    return String.fromCharCodes(<int>[
      for (var i = 2; i + 1 < b.length; i += 2) b[i] | b[i + 1] << 8,
    ]);
  }
  if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
    return String.fromCharCodes(<int>[
      for (var i = 2; i + 1 < b.length; i += 2) b[i] << 8 | b[i + 1],
    ]);
  }
  final start = b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF
      ? 3
      : 0;
  return utf8.decode(b.sublist(start), allowMalformed: true);
}

/// Splits `host`, `host:port` or `[v6]:port`.
(String, int?) _hostPort(String s) {
  s = s.trim();
  final v6 = RegExp(r'^\[([^\]]+)\](?::(\d+))?$').firstMatch(s);
  if (v6 != null) return (v6.group(1)!, int.tryParse(v6.group(2) ?? ''));
  final colons = ':'.allMatches(s).length;
  if (colons == 1) {
    final i = s.indexOf(':');
    return (s.substring(0, i), int.tryParse(s.substring(i + 1)));
  }
  return (s, null);
}

// .rdp ----------------------------------------------------------------------

/// A Microsoft Remote Desktop file: `name:type:value` lines.
ImportedHost? parseRdpFile(String text, {String? fileName}) {
  final v = <String, String>{};
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    final a = line.indexOf(':');
    if (a <= 0) continue;
    final b = line.indexOf(':', a + 1);
    if (b < 0) continue;
    v[line.substring(0, a).toLowerCase()] = line.substring(b + 1);
  }
  final full = v['full address'] ?? v['alternate full address'];
  if (full == null || full.trim().isEmpty) return null;
  final (address, embeddedPort) = _hostPort(full);
  final port = embeddedPort ?? int.tryParse(v['server port'] ?? '') ?? 3389;
  final w = int.tryParse(v['desktopwidth'] ?? '');
  final h = int.tryParse(v['desktopheight'] ?? '');
  final user = v['username']?.trim();
  final gateway = (v['gatewayhostname'] ?? '').trim();
  final gatewayMode = int.tryParse(v['gatewayusagemethod'] ?? '') ?? 0;
  return ImportedHost(
    label: _label(fileName) ?? address,
    address: address,
    protocol: Protocol.rdp,
    port: port,
    username: (user == null || user.isEmpty) ? null : user,
    // 0x0 is "the window's size", which is also Periscope's default.
    resolution: w != null && h != null && w > 0 && h > 0
        ? Resolution(w, h)
        : null,
    // audiomode: 0 plays here, 1 on the remote, 2 nowhere.
    playAudio: switch (int.tryParse(v['audiomode'] ?? '')) {
      0 => true,
      1 || 2 => false,
      _ => null,
    },
    shareClipboard: switch (int.tryParse(v['redirectclipboard'] ?? '')) {
      0 => false,
      1 => true,
      _ => null,
    },
    // gatewayusagemethod 0 and 4 mean "don't use the gateway".
    gateway: gateway.isNotEmpty && gatewayMode != 0 && gatewayMode != 4
        ? gateway
        : null,
  );
}

String? _label(String? fileName) {
  if (fileName == null) return null;
  final base = fileName.split(RegExp(r'[\\/]')).last;
  final dot = base.lastIndexOf('.');
  final name = (dot > 0 ? base.substring(0, dot) : base).trim();
  return name.isEmpty ? null : name;
}

// Remmina ---------------------------------------------------------------------

/// A Remmina profile: an INI file with a `[remmina]` section.
ImportedHost? parseRemmina(String text) {
  final v = <String, String>{};
  var inSection = false;
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.startsWith('[')) {
      inSection = line.toLowerCase() == '[remmina]';
      continue;
    }
    if (!inSection) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    v[line.substring(0, eq).trim().toLowerCase()] = line
        .substring(eq + 1)
        .trim();
  }
  final protocol = switch ((v['protocol'] ?? '').toUpperCase()) {
    'RDP' => Protocol.rdp,
    'VNC' || 'VNCI' => Protocol.vnc,
    'SSH' => Protocol.ssh,
    'SFTP' => Protocol.sftp,
    _ => null,
  };
  if (protocol == null) return null;
  var server = v['server'] ?? '';
  // SSH profiles sometimes carry the address only in the tunnel fields.
  if (server.isEmpty && protocol.overSsh) {
    server = v['ssh_server'] ?? '';
  }
  if (server.isEmpty) return null;
  final (address, port) = _hostPort(server);
  if (address.isEmpty) return null;
  final user = protocol.overSsh
      ? (v['username'] ?? v['ssh_username'])
      : v['username'];
  final domain = v['domain'] ?? '';
  final w = int.tryParse(v['resolution_width'] ?? '');
  final h = int.tryParse(v['resolution_height'] ?? '');
  final group = (v['group'] ?? '').trim();
  return ImportedHost(
    label: (v['name'] ?? '').isEmpty ? address : v['name']!,
    address: address,
    protocol: protocol,
    port: port ?? protocol.defaultPort,
    username: (user == null || user.isEmpty)
        ? null
        : (domain.isNotEmpty && protocol == Protocol.rdp
              ? '$domain\\$user'
              : user),
    resolution:
        protocol == Protocol.rdp &&
            (v['resolution_mode'] ?? '') == '2' &&
            w != null &&
            h != null &&
            w > 0 &&
            h > 0
        ? Resolution(w, h)
        : null,
    playAudio: switch (v['sound']) {
      'local' => true,
      'off' || 'remote' => false,
      _ => null,
    },
    shareClipboard: v['disableclipboard'] == '1' ? false : null,
    group: group.isEmpty ? null : group,
    gateway: (v['gateway_server'] ?? '').isNotEmpty && v['gateway_usage'] == '1'
        ? v['gateway_server']
        : null,
  );
}

// aRDP -------------------------------------------------------------------------

/// aRDP's (and bVNC's) settings export: its database as XML, one `row` per
/// connection in the `CONNECTION_BEAN` table. The export does not say which
/// app made it, so the port decides between RDP and VNC.
List<ImportedHost> parseArdpXml(String text) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } catch (_) {
    return const <ImportedHost>[];
  }
  final hosts = <ImportedHost>[];
  for (final table in doc.findAllElements('table')) {
    if (table.getAttribute('name') != 'CONNECTION_BEAN') continue;
    for (final row in table.findElements('row')) {
      String? a(String name) {
        final value = row.getAttribute(name)?.trim();
        return value == null || value.isEmpty ? null : value;
      }

      final address = a('ADDRESS');
      if (address == null) continue;
      final port = int.tryParse(a('PORT') ?? '');
      final protocol = port != null && port >= 5900 && port <= 5999
          ? Protocol.vnc
          : Protocol.rdp;
      final user = a('USERNAME');
      final domain = a('RDPDOMAIN');
      final keep = a('KEEPPASSWORD');
      hosts.add(
        ImportedHost(
          label: a('NICKNAME') ?? address,
          address: address,
          protocol: protocol,
          port: port ?? protocol.defaultPort,
          username: user == null
              ? null
              : (domain != null ? '$domain\\$user' : user),
          password: keep == '0' ? null : a('PASSWORD'),
        ),
      );
    }
  }
  return hosts;
}
