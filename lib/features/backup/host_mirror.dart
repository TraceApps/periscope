import 'dart:convert';
import 'dart:io';

import '../hosts/data/host_store.dart';
import '../hosts/model/host.dart';
import '../server/periscope_server.dart';
import 'sync_merge.dart';

/// A host as the server's web console keeps it (no passwords, keys or
/// anything private: where it is, and who to sign in as).
class MirrorHost {
  const MirrorHost({
    required this.id,
    required this.label,
    required this.protocol,
    required this.address,
    required this.port,
    required this.username,
    this.group = '',
  });

  final String id;
  final String label;
  final String protocol;
  final String address;
  final int port;
  final String username;

  /// The folder it's kept in on the web ("" for none): the app's group.
  final String group;

  /// SSH, VNC and RDP hosts: what the web console opens.
  static bool mirrors(Host h) =>
      h.protocol == Protocol.ssh ||
      h.protocol == Protocol.vnc ||
      h.protocol == Protocol.rdp;

  factory MirrorHost.of(Host h) => MirrorHost(
    id: h.id,
    label: h.label,
    protocol: h.protocol.name,
    address: h.address,
    port: h.port,
    username: h.username ?? '',
    group: h.group ?? '',
  );

  factory MirrorHost.fromJson(Map<String, Object?> j) => MirrorHost(
    id: '${j['client_id'] ?? j['id']}',
    label: '${j['label']}',
    protocol: '${j['protocol']}',
    address: '${j['address']}',
    port: ((j['port'] as num?) ?? 0).toInt(),
    username: '${j['username'] ?? ''}',
    group: '${j['group'] ?? ''}',
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'client_id': id,
    'label': label,
    'protocol': protocol,
    'address': address,
    'port': port,
    'username': username,
    'group': group,
  };

  bool sameAs(MirrorHost o) =>
      label == o.label &&
      protocol == o.protocol &&
      address == o.address &&
      port == o.port &&
      username == o.username &&
      group == o.group;
}

/// Keeps this device's SSH, VNC and RDP hosts and the ones saved in the
/// server's web console the same list, by what changed since they were last
/// matched: an add, edit or delete on either side goes to the other, and a host
/// edited on both keeps the server's version.
Future<void> mirrorHosts({
  required PeriscopeServer server,
  required HostStore hosts,
  required File baseFile,
}) async {
  Map<String, MirrorHost> read(Object? list) => <String, MirrorHost>{
    for (final h in (list as List? ?? const <Object?>[]))
      if (h is Map)
        MirrorHost.fromJson(h.cast<String, Object?>()).id: MirrorHost.fromJson(
          h.cast<String, Object?>(),
        ),
  };
  final remoteAnswer = await server.api('GET', '/hosts/mirror') as Map;
  final remote = read(remoteAnswer['hosts']);
  var base = <String, MirrorHost>{};
  if (baseFile.existsSync()) {
    try {
      base = read(jsonDecode(await baseFile.readAsString()));
    } on Object {
      base = <String, MirrorHost>{};
    }
  }
  final local = <String, MirrorHost>{
    for (final h in hosts.hosts)
      if (MirrorHost.mirrors(h)) h.id: MirrorHost.of(h),
  };
  final merged = mergeById<MirrorHost>(
    base,
    local,
    remote,
    same: (a, b) => a.sameAs(b),
  ).items;

  // This device: what the web console added or changed comes in, and what it
  // removed goes.
  for (final h in hosts.hosts.where(MirrorHost.mirrors).toList()) {
    final want = merged[h.id];
    if (want == null) {
      await hosts.remove(h.id);
    } else if (!want.sameAs(MirrorHost.of(h))) {
      await hosts.update(
        Host.fromJson(<String, Object?>{
          ...h.toJson(),
          'label': want.label,
          'address': want.address,
          'port': want.port,
          'protocol': want.protocol,
          'username': want.username.isEmpty ? null : want.username,
          'group': want.group.isEmpty ? null : want.group,
        }),
      );
    }
  }
  final have = <String>{for (final h in hosts.hosts) h.id};
  final incoming = <Host>[
    for (final e in merged.values)
      if (!have.contains(e.id))
        Host(
          id: e.id,
          label: e.label,
          address: e.address,
          protocol: Protocol.fromName(e.protocol),
          port: e.port,
          username: e.username.isEmpty ? null : e.username,
          group: e.group.isEmpty ? null : e.group,
        ),
  ];
  if (incoming.isNotEmpty) await hosts.restore(incoming);

  // The server: what this device added or changed goes up, and what it removed.
  final up = <MirrorHost>[
    for (final e in merged.values)
      if (remote[e.id] == null || !remote[e.id]!.sameAs(e)) e,
  ];
  final gone = <String>[
    for (final id in remote.keys)
      if (!merged.containsKey(id)) id,
  ];
  if (up.isNotEmpty || gone.isNotEmpty) {
    await server.api(
      'PUT',
      '/hosts/mirror',
      body: <String, Object?>{
        'hosts': <Object?>[for (final h in up) h.toJson()],
        'deleted': gone,
      },
    );
  }
  await baseFile.writeAsString(
    jsonEncode(<Object?>[for (final h in merged.values) h.toJson()]),
  );
}
