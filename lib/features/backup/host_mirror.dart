import 'dart:convert';
import 'dart:io';

import '../hosts/data/host_store.dart';
import '../../core/settings/settings_store.dart' show QualityPreset;
import '../hosts/model/host.dart';
import '../session/keyboard_layouts.dart';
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
    this.auth = 'auto',
    this.options = const <String, Object?>{},
  });

  final String id;
  final String label;
  final String protocol;
  final String address;
  final int port;
  final String username;

  /// The folder it's kept in on the web ("" for none): the app's group.
  final String group;

  /// How an RDP host signs in: auto, tls or nla, as the app's Authentication.
  final String auth;

  /// The host's display choices the app has settings for (quality, layout,
  /// size, wallpaper, animations, visual_styles, font_smoothing), as the web
  /// console keeps them.
  final Map<String, Object?> options;

  /// SSH, VNC and RDP hosts, unless kept off: what the web console opens. A
  /// host marked private is left out of both sides, so marking one that was
  /// shown takes it off the server and keeps it here.
  static bool mirrors(Host h) =>
      !h.webPrivate &&
      (h.protocol == Protocol.ssh ||
          h.protocol == Protocol.vnc ||
          h.protocol == Protocol.rdp);

  /// Cut to what the server keeps (it refuses a host with more, and a host it
  /// refused would read as deleted there): no control characters, a name up
  /// to 60 characters, a user name up to 64.
  static String _clip(String v, int max) {
    final clean = v.replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), '');
    // Code points, as the server counts them.
    return clean.runes.length <= max
        ? clean
        : String.fromCharCodes(clean.runes.take(max));
  }

  factory MirrorHost.of(Host h) => MirrorHost(
    id: h.id,
    label: _clip(h.label, 60),
    protocol: h.protocol.name,
    address: h.address,
    port: h.port,
    username: _clip(h.username ?? '', 64),
    group: _clip(h.group ?? '', 60),
    auth: h.protocol == Protocol.rdp ? authToWire(h.authMode) : 'auto',
    options: h.protocol == Protocol.ssh
        ? const <String, Object?>{}
        : optionsOf(h),
  );

  factory MirrorHost.fromJson(Map<String, Object?> j) => MirrorHost(
    id: '${j['client_id'] ?? j['id']}',
    label: '${j['label']}',
    protocol: '${j['protocol']}',
    address: '${j['address']}',
    port: ((j['port'] as num?) ?? 0).toInt(),
    username: '${j['username'] ?? ''}',
    group: '${j['group'] ?? ''}',
    auth: (j['auth'] as String?)?.isNotEmpty == true
        ? j['auth']! as String
        : 'auto',
    options: _appOptions(j['options']),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'client_id': id,
    'label': label,
    'protocol': protocol,
    'address': address,
    'port': port,
    'username': username,
    'group': group,
    'auth': auth,
    'options': options,
  };

  MirrorHost inFolder(String folder) => MirrorHost(
    id: id,
    label: label,
    protocol: protocol,
    address: address,
    port: port,
    username: username,
    group: folder,
    auth: auth,
    options: options,
  );

  MirrorHost withAuth(String a) => MirrorHost(
    id: id,
    label: label,
    protocol: protocol,
    address: address,
    port: port,
    username: username,
    group: group,
    auth: a,
    options: options,
  );

  MirrorHost withOptions(Map<String, Object?> o) => MirrorHost(
    id: id,
    label: label,
    protocol: protocol,
    address: address,
    port: port,
    username: username,
    group: group,
    auth: auth,
    options: o,
  );

  bool sameAs(MirrorHost o) =>
      label == o.label &&
      protocol == o.protocol &&
      address == o.address &&
      port == o.port &&
      username == o.username &&
      group == o.group &&
      auth == o.auth &&
      jsonEncode(_sorted(options)) == jsonEncode(_sorted(o.options));
}

/// The keys of a host's display options that the app has settings for.
const _appKeys = <String>{
  'quality',
  'layout',
  'size',
  'wallpaper',
  'animations',
  'visual_styles',
  'font_smoothing',
};

Map<String, Object?> _appOptions(Object? raw) => <String, Object?>{
  if (raw is Map)
    for (final e in raw.entries)
      if (_appKeys.contains(e.key) && e.value != null) '${e.key}': e.value,
};

Map<String, Object?> _sorted(Map<String, Object?> m) => <String, Object?>{
  for (final k in (m.keys.toList()..sort())) k: m[k],
};

/// A host's display choices as the web console keeps them.
Map<String, Object?> optionsOf(Host h) {
  final size = h.resolution;
  return <String, Object?>{
    if (h.quality != null) 'quality': h.quality!.name,
    if (h.keyboardLayout != null) 'layout': h.keyboardLayout!.lcid,
    if (size != null && size != Resolution.server)
      'size': '${size.width}x${size.height}',
    if (h.wallpaper != null) 'wallpaper': h.wallpaper,
    if (h.animations != null) 'animations': h.animations,
    if (h.visualStyles != null) 'visual_styles': h.visualStyles,
    if (h.fontSmoothing != null) 'font_smoothing': h.fontSmoothing,
  };
}

/// [h]'s JSON with the display [o]ptions from the web console put in: what
/// the options leave out is cleared, the rest set.
Map<String, Object?> hostJsonWithOptions(Host h, Map<String, Object?> o) {
  final json = Map<String, Object?>.of(h.toJson());
  final layout = RemoteLayout.values
      .where((l) => l.lcid == o['layout'])
      .firstOrNull;
  json['quality'] = o['quality'];
  json['keyboardLayout'] = layout?.name;
  json['resolution'] =
      o['size'] ?? (h.resolution == Resolution.server ? 'server' : null);
  json['wallpaper'] = o['wallpaper'];
  json['animations'] = o['animations'];
  json['visualStyles'] = o['visual_styles'];
  json['fontSmoothing'] = o['font_smoothing'];
  return json;
}

/// Whether the server's [hosts] come from before display options existed
/// (none has `options`): they stay as they are here.
bool noOptionsServer(List<Object?> hosts) =>
    hosts.isNotEmpty &&
    hosts.every((h) => h is Map && !h.containsKey('options'));

/// How an RDP host's sign-in security travels: auto, tls or nla.
String authToWire(AuthMode m) => switch (m) {
  AuthMode.tlsOnly => 'tls',
  AuthMode.nla => 'nla',
  AuthMode.auto => 'auto',
};

AuthMode authFromWire(String w) => switch (w) {
  'tls' => AuthMode.tlsOnly,
  'nla' => AuthMode.nla,
  _ => AuthMode.auto,
};

/// Whether the server's [hosts] come from before sign-in security existed
/// (none has an `auth`): it says nothing of it, so it stays as it is here.
bool noAuthServer(List<Object?> hosts) =>
    hosts.isNotEmpty && hosts.every((h) => h is Map && !h.containsKey('auth'));

/// Whether the server's [hosts] come from before folders existed: some, none
/// with a `group` (a newer server always sends one, even empty).
bool noFolderServer(List<Object?> hosts) =>
    hosts.isNotEmpty && hosts.every((h) => h is Map && !h.containsKey('group'));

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
  var remote = read(remoteAnswer['hosts']);
  if (noFolderServer(remoteAnswer['hosts'] as List? ?? const <Object?>[])) {
    // A server from before folders says nothing of them: they stay as they
    // are here, not cleared on every host.
    final here = <String, String>{
      for (final h in hosts.hosts) h.id: h.group ?? '',
    };
    remote = <String, MirrorHost>{
      for (final e in remote.entries)
        e.key: e.value.inFolder(here[e.key] ?? ''),
    };
  }
  if (noOptionsServer(remoteAnswer['hosts'] as List? ?? const <Object?>[])) {
    final here = <String, Map<String, Object?>>{
      for (final h in hosts.hosts) h.id: optionsOf(h),
    };
    remote = <String, MirrorHost>{
      for (final e in remote.entries)
        e.key: e.value.withOptions(here[e.key] ?? const <String, Object?>{}),
    };
  }
  if (noAuthServer(remoteAnswer['hosts'] as List? ?? const <Object?>[])) {
    final here = <String, String>{
      for (final h in hosts.hosts)
        h.id: h.protocol == Protocol.rdp ? authToWire(h.authMode) : 'auto',
    };
    remote = <String, MirrorHost>{
      for (final e in remote.entries)
        e.key: e.value.withAuth(here[e.key] ?? 'auto'),
    };
  }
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
          ...hostJsonWithOptions(h, want.options),
          'label': want.label,
          'address': want.address,
          'port': want.port,
          'protocol': want.protocol,
          'username': want.username.isEmpty ? null : want.username,
          'group': want.group.isEmpty ? null : want.group,
          if (Protocol.fromName(want.protocol) == Protocol.rdp)
            'authMode': authFromWire(want.auth).name,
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
          authMode: authFromWire(e.auth),
        ).copyWith(
          quality: _quality(e.options['quality']),
          keyboardLayout: _layout(e.options['layout']),
          resolution: Resolution.tryParse(e.options['size'] as String?),
          wallpaper: e.options['wallpaper'] as bool?,
          animations: e.options['animations'] as bool?,
          visualStyles: e.options['visual_styles'] as bool?,
          fontSmoothing: e.options['font_smoothing'] as bool?,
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
  // What the two sides agree on is what the server holds after this, not
  // what was asked of it: a host it refused, or a field it doesn't keep
  // (an older server has no folders), must not read as deleted or cleared
  // there the next time.
  var agreed = merged;
  if (up.isNotEmpty || gone.isNotEmpty) {
    final answer = await server.api(
      'PUT',
      '/hosts/mirror',
      body: <String, Object?>{
        'hosts': <Object?>[for (final h in up) h.toJson()],
        'deleted': gone,
      },
    ) as Map?;
    final held = read(answer?['hosts']);
    if (answer?['hosts'] is List) {
      agreed = <String, MirrorHost>{
        for (final e in held.entries)
          e.key: _kept(
            e.value,
            merged[e.key],
            noFolders: noFolderServer(answer!['hosts'] as List),
            noAuth: noAuthServer(answer['hosts'] as List),
            noOptions: noOptionsServer(answer['hosts'] as List),
          ),
      };
    }
  }
  await baseFile.writeAsString(
    jsonEncode(<Object?>[for (final h in agreed.values) h.toJson()]),
  );
}

/// What the server holds of a host, with what an older server leaves out kept
/// as this side has it.
MirrorHost _kept(
  MirrorHost held,
  MirrorHost? mine, {
  required bool noFolders,
  required bool noAuth,
  required bool noOptions,
}) {
  var h = held;
  if (noFolders) h = h.inFolder(mine?.group ?? '');
  if (noAuth) h = h.withAuth(mine?.auth ?? 'auto');
  if (noOptions) h = h.withOptions(mine?.options ?? const <String, Object?>{});
  return h;
}

QualityPreset? _quality(Object? name) =>
    QualityPreset.values.where((q) => q.name == name).firstOrNull;

RemoteLayout? _layout(Object? lcid) =>
    RemoteLayout.values.where((l) => l.lcid == lcid).firstOrNull;
