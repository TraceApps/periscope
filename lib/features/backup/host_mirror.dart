import 'dart:convert';
import 'dart:io';

import '../hosts/data/host_store.dart';
import '../hosts/model/host.dart';
import '../hosts/model/host_os.dart';
import '../session/keyboard_layouts.dart';
import '../server/periscope_server.dart';
import '../terminal/known_hosts.dart';
import 'mirror_merge.dart';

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
    this.modified = 0,
    this.trust,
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

  /// When the host was last edited (Unix seconds, 0 if not known), on this
  /// side or the server's: how a clash is settled (see mirror_merge.dart).
  final int modified;

  /// The fingerprint of the SSH key or certificate trusted for it, on the web
  /// console's side or this device's. Not part of what makes two copies
  /// different: it comes across where the other side has none, and a
  /// difference is told, never taken over.
  final String? trust;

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
    // As the server keeps them (it trims), so a trailing space can't read as a
    // difference on every sync.
    label: _clip(h.label.trim(), 60),
    protocol: h.protocol.name,
    address: h.address.trim(),
    port: h.port,
    username: _clip((h.username ?? '').trim(), 64),
    group: _clip((h.group ?? '').trim(), 60),
    auth: h.protocol == Protocol.rdp ? authToWire(h.authMode) : 'auto',
    options: optionsOf(h),
    modified: (h.modified?.millisecondsSinceEpoch ?? 0) ~/ 1000,
  );

  factory MirrorHost.fromJson(Map<String, Object?> j) => MirrorHost(
    id: '${j['client_id'] ?? j['id']}',
    label: '${j['label']}',
    protocol: '${j['protocol']}',
    address: '${j['address']}',
    port: _int(j['port']),
    username: '${j['username'] ?? ''}',
    group: '${j['group'] ?? ''}',
    auth: (j['auth'] as String?)?.isNotEmpty == true
        ? j['auth']! as String
        : 'auto',
    options: _appOptions(j['options']),
    modified: _int(j['modified']),
    trust: switch (j['trust']) {
      final String t when t.isNotEmpty => t,
      _ => null,
    },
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
    'modified': modified,
    'trust': ?trust,
    // Sends the longer list of options (see the server's APP_OPTIONS).
    'rev': 3,
  };

  MirrorHost copy({
    String? label,
    String? protocol,
    String? address,
    int? port,
    String? username,
    String? group,
    String? auth,
    Map<String, Object?>? options,
    int? modified,
    String? trust,
  }) => MirrorHost(
    id: id,
    label: label ?? this.label,
    protocol: protocol ?? this.protocol,
    address: address ?? this.address,
    port: port ?? this.port,
    username: username ?? this.username,
    group: group ?? this.group,
    auth: auth ?? this.auth,
    options: options ?? this.options,
    modified: modified ?? this.modified,
    trust: trust ?? this.trust,
  );

  MirrorHost inFolder(String folder) => copy(group: folder);

  MirrorHost withAuth(String a) => copy(auth: a);

  MirrorHost withOptions(Map<String, Object?> o) => copy(options: o);

  /// What the app found the machine runs ({id, name}): carried along so the
  /// web console can show its logo, but never a reason to call two copies
  /// different (each device finds it out for itself).
  Object? get os => options['os'];

  MirrorHost withOs(Object? os) => withOptions(
    <String, Object?>{...options, 'os': ?os}
      ..removeWhere((k, v) => k == 'os' && os == null),
  );

  bool sameAs(MirrorHost o) =>
      label == o.label &&
      protocol == o.protocol &&
      address == o.address &&
      port == o.port &&
      username == o.username &&
      group == o.group &&
      auth == o.auth &&
      jsonEncode(_sorted(_without(options, 'os'))) ==
          jsonEncode(_sorted(_without(o.options, 'os')));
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
  'gateway',
  'gateway_user',
  'sound',
  'drive',
  'microphone',
  'view_only',
  'mac',
  'favorite',
  'notes',
  'tags',
  'os',
  'wake_via',
};

Map<String, Object?> _without(Map<String, Object?> m, String key) =>
    <String, Object?>{
      for (final e in m.entries)
        if (e.key != key) e.key: e.value,
    };

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Whether [v] is the kind of value option [key] holds: a wrong one from the
/// server is left out, rather than stopping every sync after it.
bool _optionFits(String key, Object? v) => switch (key) {
  'quality' ||
  'size' ||
  'gateway' ||
  'gateway_user' ||
  'mac' ||
  'wake_via' ||
  'notes' => v is String,
  'layout' => v is num,
  'wallpaper' ||
  'animations' ||
  'visual_styles' ||
  'font_smoothing' ||
  'sound' ||
  'drive' ||
  'microphone' ||
  'view_only' ||
  'favorite' => v is bool,
  'tags' => v is List && v.every((t) => t is String),
  'os' => v is Map && v['id'] is String && v['name'] is String,
  _ => false,
};

Map<String, Object?> _appOptions(Object? raw) => <String, Object?>{
  if (raw is Map)
    for (final e in raw.entries)
      if (_appKeys.contains(e.key) && _optionFits('${e.key}', e.value))
        '${e.key}': e.value,
};

/// The options in [raw] the app has settings for, each of the kind it holds
/// (as from the server, or a host list the web console exported).
Map<String, Object?> appOptionsOf(Object? raw) => _appOptions(raw);

Map<String, Object?> _sorted(Map<String, Object?> m) => <String, Object?>{
  for (final k in (m.keys.toList()..sort())) k: m[k],
};

/// Cut to what the server keeps, as for names (see [MirrorHost._clip]), but
/// notes keep their line breaks and tabs.
String _clipText(String v, int max) {
  final clean = v.replaceAll(RegExp(r'[\u0000-\u0008\u000b-\u001f\u007f]'), '');
  return clean.runes.length <= max
      ? clean
      : String.fromCharCodes(clean.runes.take(max));
}

/// What a host carries to the web console besides where it is: its display
/// choices, how it connects (gateway, sound, session folder, view only), its
/// MAC address for Wake-on-LAN, and the star, notes, tags and system the app
/// keeps, and the SSH host it is woken through. Left out on purpose: passwords,
/// keys, jump hosts and tunnels, which belong to this device.
Map<String, Object?> optionsOf(Host h) {
  final size = h.resolution;
  final rdp = h.protocol == Protocol.rdp;
  final desktop = rdp || h.protocol == Protocol.vnc;
  final mac = h.macAddress == null ? null : normalizeMac(h.macAddress!);
  final notes = _clipText(h.notes ?? '', 1000);
  final tags = <String>[
    for (final t in h.tags)
      if (MirrorHost._clip(t.trim(), 40).isNotEmpty)
        MirrorHost._clip(t.trim(), 40),
  ].take(20).toList();
  final gateway = MirrorHost._clip(h.gateway ?? '', 255);
  final gatewayUser = MirrorHost._clip(h.gatewayUsername ?? '', 255);
  final os = h.os;
  final osId = os?.id;
  final via = h.wakeViaId;
  final wakeVia =
      via != null && RegExp(r'^[A-Za-z0-9._-]{1,64}$').hasMatch(via)
      ? via
      : null;
  return <String, Object?>{
    if (desktop && h.quality != null) 'quality': h.quality!.name,
    if (desktop && h.keyboardLayout != null) 'layout': h.keyboardLayout!.lcid,
    if (desktop && size != null && size != Resolution.server)
      'size': '${size.width}x${size.height}',
    if (desktop && h.wallpaper != null) 'wallpaper': h.wallpaper,
    if (desktop && h.animations != null) 'animations': h.animations,
    if (desktop && h.visualStyles != null) 'visual_styles': h.visualStyles,
    if (desktop && h.fontSmoothing != null) 'font_smoothing': h.fontSmoothing,
    if (rdp && gateway.isNotEmpty) 'gateway': gateway,
    if (rdp && gatewayUser.isNotEmpty) 'gateway_user': gatewayUser,
    if (rdp && h.playAudio != null) 'sound': h.playAudio,
    if (rdp && h.shareFolder != null) 'drive': h.shareFolder,
    if (rdp && h.microphone != null) 'microphone': h.microphone,
    if (desktop && h.viewOnly) 'view_only': true,
    'mac': ?mac,
    'wake_via': ?wakeVia,
    if (h.favorite) 'favorite': true,
    if (notes.isNotEmpty) 'notes': notes,
    if (tags.isNotEmpty) 'tags': tags,
    if (os != null &&
        osId != null &&
        RegExp(r'^[a-z0-9._-]{1,40}$').hasMatch(osId))
      'os': <String, Object?>{
        'id': osId,
        'name': _clipText(os.name.replaceAll('\n', ' '), 80),
      },
  };
}

/// [h]'s JSON with the choices from the web console put in: what the options
/// leave out is cleared, the rest set. With [only], just those options (the
/// ones that differ), so what this device holds beyond what the server keeps
/// (notes cut to its limit, say) is left as it is. A system the web console
/// knows is taken only when this device hasn't found it out.
Map<String, Object?> hostJsonWithOptions(
  Host h,
  Map<String, Object?> o, {
  Set<String>? only,
}) {
  bool use(String k) => only == null || only.contains(k);
  final json = Map<String, Object?>.of(h.toJson());
  if (use('quality')) json['quality'] = o['quality'];
  if (use('layout')) {
    json['keyboardLayout'] = RemoteLayout.values
        .where((l) => l.lcid == o['layout'])
        .firstOrNull
        ?.name;
  }
  if (use('size')) {
    json['resolution'] =
        o['size'] ?? (h.resolution == Resolution.server ? 'server' : null);
  }
  if (use('wallpaper')) json['wallpaper'] = o['wallpaper'];
  if (use('animations')) json['animations'] = o['animations'];
  if (use('visual_styles')) json['visualStyles'] = o['visual_styles'];
  if (use('font_smoothing')) json['fontSmoothing'] = o['font_smoothing'];
  if (h.protocol == Protocol.rdp) {
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    if (use('gateway')) json['gateway'] = text(o['gateway']);
    if (use('gateway_user')) json['gatewayUsername'] = text(o['gateway_user']);
    if (use('sound')) json['playAudio'] = o['sound'] as bool?;
    if (use('drive')) json['shareFolder'] = o['drive'] as bool?;
    if (use('microphone')) json['microphone'] = o['microphone'] as bool?;
  }
  if ((h.protocol == Protocol.rdp || h.protocol == Protocol.vnc) &&
      use('view_only')) {
    json['viewOnly'] = o['view_only'] == true;
  }
  if (use('mac')) {
    json['macAddress'] = o['mac'] is String
        ? normalizeMac(o['mac']! as String)
        : null;
  }
  if (use('wake_via')) {
    final via = o['wake_via'];
    json['wakeViaId'] = via is String && via.isNotEmpty ? via : null;
  }
  if (use('favorite')) json['favorite'] = o['favorite'] == true;
  if (use('notes')) {
    final notes = o['notes'];
    json['notes'] = notes is String && notes.isNotEmpty ? notes : null;
  }
  if (use('tags')) {
    json['tags'] = <String>[
      if (o['tags'] is List)
        for (final t in o['tags']! as List)
          if (t is String && t.isNotEmpty) t,
    ];
  }
  if (h.os == null && o['os'] is Map) {
    final os = (o['os']! as Map).cast<String, Object?>();
    if (os['id'] is String && os['name'] is String) {
      json['os'] = HostOs(
        id: os['id']! as String,
        name: os['name']! as String,
        source: OsSource.hint,
        checked: DateTime.now(),
      ).toJson();
    }
  }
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
/// edited on both keeps the server's version. Returns the ids of the hosts the
/// server holds afterwards (the ones that can be shared from here).
Future<Set<String>> mirrorHosts({
  required PeriscopeServer server,
  required HostStore hosts,
  required File baseFile,
  MirrorLog? log,
  KnownHosts? knownHosts,
  KnownHosts? knownCertificates,
  String? serverKey,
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
  // What the two sides last agreed on, for this server only: another server's
  // (or an older file's, which doesn't say) would read every host that isn't
  // there as deleted, and delete it here.
  // The server's data epoch: a restore from a backup changes it, and then what
  // was last agreed isn't what's there (the hosts added since would read as
  // deleted on the web): no base, so every host on either side stays.
  final epoch = remoteAnswer['epoch'] as String?;
  var base = <String, MirrorHost>{};
  String? baseEpoch;
  if (baseFile.existsSync()) {
    try {
      final raw = jsonDecode(await baseFile.readAsString());
      if (raw is Map && raw['server'] == serverKey) {
        base = read(raw['hosts']);
        baseEpoch = raw['epoch'] as String?;
      }
    } on Object {
      base = <String, MirrorHost>{};
    }
  }
  if (epoch != null && baseEpoch != null && baseEpoch != epoch) {
    base = <String, MirrorHost>{};
  }
  final local = <String, MirrorHost>{
    for (final h in hosts.hosts)
      if (MirrorHost.mirrors(h)) h.id: MirrorHost.of(h),
  };
  // A server that says its epoch, and a base that knows it: what's gone from
  // the web was deleted there (a restore shows as a new epoch instead).
  final decided = mergeMirror(
    base,
    local,
    remote,
    guard: epoch == null || baseEpoch == null || baseEpoch != epoch,
  );
  final settled = decided.hosts;
  var notes = decided.notes;
  // The system a host runs travels with whichever copy is kept: this device's
  // finding, else the server's.
  final merged = <String, MirrorHost>{
    for (final e in settled.entries)
      e.key: e.value.withOs(local[e.key]?.os ?? remote[e.key]?.os),
  };

  // This device: what the web console added or changed comes in, and what it
  // removed goes.
  for (final h in hosts.hosts.where(MirrorHost.mirrors).toList()) {
    final want = merged[h.id];
    if (want == null) {
      await hosts.remove(h.id);
    } else if (!want.sameAs(MirrorHost.of(h)) ||
        (h.os == null && want.os != null)) {
      await hosts.update(hostWith(h, want), stamp: false);
    }
  }
  final have = <String>{for (final h in hosts.hosts) h.id};
  final incoming = <Host>[
    for (final e in merged.values)
      if (!have.contains(e.id))
        hostWith(
          Host(
            id: e.id,
            label: e.label,
            address: e.address,
            protocol: Protocol.fromName(e.protocol),
            port: e.port,
          ),
          e,
          fresh: true,
        ),
  ];
  if (incoming.isNotEmpty) await hosts.restore(incoming);

  // Trust: a key or certificate trusted on one side only is trusted on the
  // other too (a fingerprint isn't a secret). Two different ones are never
  // taken over either way: each side keeps its own, and it's said in the
  // history, since the next connection to the host will ask on one of them.
  if (knownHosts != null || knownCertificates != null) {
    await knownHosts?.load();
    await knownCertificates?.load();
    final said = <String>{
      for (final n in log?.read() ?? const <MirrorNote>[])
        if (n.kind == 'trust_differs') n.hostId,
    };
    final saidOut = <String>{
      for (final n in log?.read() ?? const <MirrorNote>[])
        if (n.kind == 'trusted_out') n.hostId,
    };
    for (final id in merged.keys.toList()) {
      final e = merged[id]!;
      final store = e.protocol == 'ssh' ? knownHosts : knownCertificates;
      if (store == null) continue;
      final endpoint = '${e.address}:${e.port}';
      final there = remote[id];
      // Their key is for where they have the host.
      final sameEndpoint =
          there != null &&
          there.address == e.address &&
          there.port == e.port &&
          there.protocol == e.protocol;
      final theirs = sameEndpoint ? there.trust : null;
      final mine = store.fingerprintFor(endpoint);
      MirrorNote note(String kind) =>
          MirrorNote(at: DateTime.now(), kind: kind, hostId: id, host: e.label);
      if (mine == null && theirs != null) {
        await store.trust(endpoint, theirs);
        notes = <MirrorNote>[...notes, note('trusted_in')];
      } else if (mine != null && theirs == null) {
        merged[id] = e.copy(trust: mine);
        // Said once: a server that doesn't keep it would otherwise add a note
        // every sync and push real history out.
        if (!saidOut.contains(id)) {
          notes = <MirrorNote>[...notes, note('trusted_out')];
        }
      } else if (mine != null && theirs != null && mine != theirs) {
        if (!said.contains(id)) {
          notes = <MirrorNote>[...notes, note('trust_differs')];
        }
      }
    }
  }

  // The server: what this device added or changed goes up, and what it removed.
  final up = <MirrorHost>[
    for (final e in merged.values)
      if (remote[e.id] == null ||
          !remote[e.id]!.sameAs(e) ||
          (e.os != null && remote[e.id]!.os == null) ||
          (e.trust != null && remote[e.id]!.trust == null))
        e,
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
    Object? answer;
    try {
      answer = await server.api(
        'PUT',
        '/hosts/mirror',
        body: <String, Object?>{
          'hosts': <Object?>[
            for (final h in up)
              <String, Object?>{
                ...h.toJson(),
                // The server's copy this was merged against: if it has
                // changed since, it keeps its own and this is merged again
                // next time.
                if ((remote[h.id]?.modified ?? 0) > 0)
                  'expected': remote[h.id]!.modified,
              },
          ],
          'deleted': gone,
        },
      );
    } on Object {
      // Nothing reached the server: what was to be sent is not reported as
      // sent (it is decided again next time).
      final unsent = <String>{for (final h in up) h.id, ...gone};
      await log?.add(<MirrorNote>[
        for (final n in notes)
          if (!(unsent.contains(n.hostId) && !_stays(n))) n,
      ]);
      rethrow;
    }
    final list = (answer as Map?)?['hosts'];
    final held = read(list);
    if (list is List) {
      // Only hosts both sides knew of: one the web console gained since it was
      // read (and so is in neither list) is new next time, not a deletion here.
      agreed = <String, MirrorHost>{
        for (final e in held.entries)
          if (merged.containsKey(e.key))
            e.key: _kept(
              e.value,
              merged[e.key],
              noFolders: noFolderServer(list),
              noAuth: noAuthServer(list),
              noOptions: noOptionsServer(list),
            ),
      };
      // A host the server kept as it was (it had changed since) wasn't sent:
      // what was decided about it is decided again next time.
      final skipped = <String>{
        for (final h in up)
          if (agreed[h.id] == null || !agreed[h.id]!.sameAs(h)) h.id,
      };
      notes = <MirrorNote>[
        for (final n in notes)
          if (!(skipped.contains(n.hostId) && !_stays(n))) n,
      ];
      // Both sides agree on nothing new about such a host: its last agreed
      // copy stays the base, so the web's change reads as the web's (and this
      // device's as this device's) next time, not as a deletion here.
      for (final id in skipped) {
        final before = base[id];
        if (before == null) {
          agreed.remove(id);
        } else {
          agreed[id] = before;
        }
      }
    }
  }
  await log?.add(notes);
  await baseFile.writeAsString(
    jsonEncode(<String, Object?>{
      'server': serverKey,
      'epoch': ?epoch,
      'hosts': <Object?>[for (final h in agreed.values) h.toJson()],
    }),
  );
  return agreed.keys.toSet();
}

/// A note about something that happened here, whether or not the server got
/// what was to be sent.
bool _stays(MirrorNote n) =>
    n.kind == 'in' || n.kind == 'trusted_in' || n.kind == 'trust_differs';

/// [h] (a host here, or with [fresh] the start of one that has come in) as
/// [want] says: what differs, and the time it was last edited. What this device
/// holds beyond what the server keeps (notes cut at its limit, a name with a
/// trailing space) is left alone unless that field really changed.
Host hostWith(Host h, MirrorHost want, {bool fresh = false}) {
  final have = MirrorHost.of(h);
  final wantFields = fieldsOf(want);
  final haveFields = fieldsOf(have);
  final changed = <String>{
    for (final k in <String>{...wantFields.keys, ...haveFields.keys})
      if (fresh || jsonEncode(wantFields[k]) != jsonEncode(haveFields[k])) k,
  };
  final json = hostJsonWithOptions(h, want.options, only: changed);
  if (changed.contains('label')) json['label'] = want.label;
  if (changed.contains('address')) json['address'] = want.address;
  if (changed.contains('port')) json['port'] = want.port;
  if (changed.contains('protocol')) json['protocol'] = want.protocol;
  if (changed.contains('username')) {
    json['username'] = want.username.isEmpty ? null : want.username;
  }
  if (changed.contains('group')) {
    json['group'] = want.group.isEmpty ? null : want.group;
  }
  if (changed.contains('auth') &&
      Protocol.fromName(want.protocol) == Protocol.rdp) {
    json['authMode'] = authFromWire(want.auth).name;
  }
  if (want.modified > 0) {
    json['modified'] = DateTime.fromMillisecondsSinceEpoch(
      want.modified * 1000,
      isUtc: true,
    ).toIso8601String();
  }
  return Host.fromJson(json);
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
