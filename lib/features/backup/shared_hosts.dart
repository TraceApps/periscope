import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../hosts/model/host.dart';
import '../server/periscope_server.dart';
import 'host_mirror.dart';

/// A host someone else shared with this person, and who.
@immutable
class SharedHost {
  const SharedHost(this.host, this.owner);
  final Host host;

  /// The name of the person who shared it.
  final String owner;
}

/// The hosts other people shared with this person in the server's web
/// console, and which of this person's own hosts the server holds (and has
/// shared). Kept apart from HostStore on purpose: a shared host is the
/// owner's, so it never goes into this device's list, its backups or the
/// mirror back to the server. Refreshed by each mirror pass (SyncService),
/// with a small cache so the list shows before the first one.
class SharedHosts extends ChangeNotifier {
  SharedHosts({@visibleForTesting this.directoryOverride});

  final Directory? directoryOverride;

  List<SharedHost> _shared = const <SharedHost>[];
  Set<String> _mirrored = const <String>{};
  Set<String> _sharedOut = const <String>{};

  /// Who each of [_sharedOut] is shared with: everyone, or how many people
  /// (from a server that says; an older one gives the ids alone).
  Map<String, ({bool everyone, int people})> _shares =
      const <String, ({bool everyone, int people})>{};
  /// The groups of this person's hosts the server shares, and with whom.
  Map<String, ({bool everyone, int people})> _groups =
      const <String, ({bool everyone, int people})>{};
  String? _server;

  /// Others' hosts, by owner and then name.
  List<SharedHost> get shared => _shared;

  /// Whether [hostId] (one of this person's) is on the server, so it can be
  /// shared from here.
  bool isMirrored(String hostId) => _mirrored.contains(hostId);

  /// Whether [hostId] (one of this person's) is shared with anyone.
  bool isSharedOut(String hostId) => _sharedOut.contains(hostId);

  /// Who [hostId] (one of this person's) is shared with, where the server
  /// said: everyone, or how many people.
  ({bool everyone, int people})? shareOf(String hostId) => _shares[hostId];

  /// Who [group] (one of this person's, its hosts on the server) is shared
  /// with, or null when it isn't.
  ({bool everyone, int people})? shareOfGroup(String group) => _groups[group];

  /// [group] was just shared (or stopped being) from here.
  void markGroupShared(String group, ({bool everyone, int people}) now) {
    _groups = <String, ({bool everyone, int people})>{..._groups}
      ..remove(group);
    if (now.everyone || now.people > 0) _groups[group] = now;
    notifyListeners();
    _save();
  }

  /// Reads [folders], as `GET /api/hosts` gives them.
  static Map<String, ({bool everyone, int people})> _groupsFrom(
    Object? folders,
  ) => <String, ({bool everyone, int people})>{
    for (final f in (folders as List? ?? const <Object?>[]))
      if (f is Map && f['name'] is String)
        if (((f['shared_with'] as List?) ?? const <Object?>[])
            case final people when f['shared'] == true || people.isNotEmpty)
          f['name'] as String: (
            everyone: f['shared'] == true,
            people: people.length,
          ),
  };

  /// Who shared [hostId], if it's a shared host.
  String? ownerOf(String hostId) {
    for (final s in _shared) {
      if (s.host.id == hostId) return s.owner;
    }
    return null;
  }

  /// What is held for [serverKey]: another server's is nobody's here.
  bool heldFor(String serverKey) => _server == serverKey;

  /// Sets the list as the server gave it: [answer] is what
  /// `GET /api/hosts/shared` returns.
  @visibleForTesting
  void take(Object? answer, {required String serverKey, Object? folders}) {
    final shared = <SharedHost>[];
    final out = <String>{};
    final shares = <String, ({bool everyone, int people})>{};
    if (answer is Map) {
      for (final j in (answer['hosts'] as List? ?? const <Object?>[])) {
        if (j is! Map) continue;
        final host = hostOf(j.cast<String, Object?>());
        if (host != null) shared.add(SharedHost(host, '${j['owner'] ?? ''}'));
      }
      for (final id in (answer['mine_shared'] as List? ?? const <Object?>[])) {
        if (id is String) out.add(id);
      }
      for (final j in (answer['mine_shares'] as List? ?? const <Object?>[])) {
        if (j is Map && j['id'] is String) {
          out.add(j['id'] as String);
          shares[j['id'] as String] = (
            everyone: j['everyone'] == true,
            people: (j['people'] as num?)?.toInt() ?? 0,
          );
        }
      }
    }
    shared.sort((a, b) {
      final byOwner = a.owner.toLowerCase().compareTo(b.owner.toLowerCase());
      return byOwner != 0
          ? byOwner
          : a.host.label.toLowerCase().compareTo(b.host.label.toLowerCase());
    });
    _shared = List<SharedHost>.unmodifiable(shared);
    _sharedOut = out;
    _shares = shares;
    if (folders != null || !heldFor(serverKey)) _groups = _groupsFrom(folders);
    _server = serverKey;
    notifyListeners();
  }

  /// Which of this person's hosts the server holds after a mirror pass.
  void setMirrored(Iterable<String> ids, {required String serverKey}) {
    _mirrored = ids.toSet();
    _server = serverKey;
    notifyListeners();
  }

  /// [hostId] was just shared (or stopped being) from here: with everyone,
  /// or with [people] people.
  void markSharedOut(
    String hostId,
    bool on, {
    bool everyone = false,
    int people = 0,
  }) {
    _sharedOut = <String>{..._sharedOut}..remove(hostId);
    _shares = <String, ({bool everyone, int people})>{..._shares}
      ..remove(hostId);
    if (on) {
      _sharedOut.add(hostId);
      _shares[hostId] = (everyone: everyone, people: people);
    }
    notifyListeners();
    _save();
  }

  /// A shared host as the app opens it: where it is and who to sign in as,
  /// with the owner's display choices; its group is the owner's, so none.
  static Host? hostOf(Map<String, Object?> j) {
    final id = j['id'];
    if (id is! num) return null;
    final protocol = '${j['protocol']}';
    if (!Protocol.values.any((p) => p.name == protocol)) return null;
    final mirror = MirrorHost.fromJson(<String, Object?>{
      ...j,
      'client_id': '${Host.sharedPrefix}${id.toInt()}',
      'group': '',
      'modified': 0,
    });
    return hostWith(
      Host(
        id: mirror.id,
        label: mirror.label,
        address: mirror.address,
        protocol: Protocol.fromName(mirror.protocol),
        port: mirror.port,
      ),
      mirror,
      fresh: true,
    );
  }

  /// Asks the server for the hosts shared with this person. One it can't
  /// answer (an older server, or a moment offline) leaves the list as it was:
  /// never a reason for the rest of the sync to fail.
  Future<void> fetch(
    PeriscopeServer server, {
    required String serverKey,
  }) async {
    try {
      final answer = await server.api('GET', '/hosts/shared');
      // Which of this person's groups are shared, for their headings.
      Object? folders;
      try {
        folders = (await server.api('GET', '/hosts') as Map)['folders'];
      } on ServerException {
        // As they were.
      }
      take(answer, serverKey: serverKey, folders: folders);
    } on ServerException {
      if (!heldFor(serverKey)) take(null, serverKey: serverKey);
      return;
    }
    await _save();
  }

  /// Forgets everything (signed out, or the web console's hosts turned off).
  Future<void> clear() async {
    if (_shared.isEmpty &&
        _mirrored.isEmpty &&
        _sharedOut.isEmpty &&
        _groups.isEmpty) {
      return;
    }
    _shared = const <SharedHost>[];
    _mirrored = const <String>{};
    _sharedOut = const <String>{};
    _shares = const <String, ({bool everyone, int people})>{};
    _groups = const <String, ({bool everyone, int people})>{};
    _server = null;
    notifyListeners();
    await _save();
  }

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}shared_hosts.json');
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(
        jsonEncode(<String, Object?>{
          'server': _server,
          'hosts': <Object?>[
            for (final s in _shared)
              <String, Object?>{
                ...MirrorHost.of(s.host).toJson(),
                'id': int.tryParse(
                  s.host.id.substring(Host.sharedPrefix.length),
                ),
                'owner': s.owner,
              },
          ],
          'mine_shared': _sharedOut.toList(),
          'mine_shares': <Object?>[
            for (final MapEntry(:key, :value) in _shares.entries)
              <String, Object?>{
                'id': key,
                'everyone': value.everyone,
                'people': value.people,
              },
          ],
          'mirrored': _mirrored.toList(),
          'groups': <String, Object?>{
            for (final MapEntry(:key, :value) in _groups.entries)
              key: <String, Object?>{
                'everyone': value.everyone,
                'people': value.people,
              },
          },
        }),
      );
    } on Object {
      // A cache: the next pass fills it again.
    }
  }

  /// Brings back what the last pass found for [serverKey], until the next.
  Future<void> load({required String serverKey}) async {
    try {
      final f = await _file();
      if (!f.existsSync()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map || raw['server'] != serverKey) return;
      take(raw, serverKey: serverKey);
      _groups = <String, ({bool everyone, int people})>{
        if (raw['groups'] case final Map groups)
          for (final MapEntry(:key, :value) in groups.entries)
            if (value is Map)
              '$key': (
                everyone: value['everyone'] == true,
                people: (value['people'] as num?)?.toInt() ?? 0,
              ),
      };
      _mirrored = <String>{
        for (final id in (raw['mirrored'] as List? ?? const <Object?>[]))
          if (id is String) id,
      };
      notifyListeners();
    } on Object {
      // A damaged cache is no cache.
    }
  }
}
