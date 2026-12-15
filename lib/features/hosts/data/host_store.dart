import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/settings/settings_store.dart';
import '../../../core/storage/json_file.dart';
import '../../session/keyboard_layouts.dart';
import '../model/host.dart';
import 'tags.dart';

/// Persists the host list as a single JSON file.
///
/// Deliberately not a database. The list is small, humans may want to read or
/// hand-edit it, and a flat file is trivial to back up or sync. Writes go to a
/// temporary file and are then renamed, so a crash mid-write cannot leave a
/// truncated list behind.
class HostStore extends ChangeNotifier {
  HostStore({@visibleForTesting this.directoryOverride});

  static const _fileName = 'hosts.json';
  static const _uuid = Uuid();

  @visibleForTesting
  final Directory? directoryOverride;

  List<Host> _hosts = const <Host>[];
  bool _loaded = false;
  Object? _loadError;

  List<Host> get hosts => List.unmodifiable(_hosts);
  bool get isLoaded => _loaded;
  Object? get loadError => _loadError;

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  late final JsonFile _json = JsonFile(_file);

  /// Hosts deleted here on purpose that the synced copy hasn't been told of
  /// yet, by id and when (milliseconds). Kept in a file beside the hosts, so
  /// a delete the app closed on (or made offline, or while syncing was off)
  /// still reaches the other devices as a delete, not as hosts gone missing.
  late final JsonFile _removedJson = JsonFile(() async {
    final f = await _file();
    return File('${f.parent.path}${Platform.pathSeparator}hosts_removed.json');
  });
  Map<String, int> _removed = const <String, int>{};

  /// The hosts deleted here on purpose, not yet sent (see [forgetRemoved]).
  Map<String, int> get removedIds => Map<String, int>.unmodifiable(_removed);

  /// Marks [ids] as deleted on purpose here, now or at the times in [at].
  Future<void> markRemoved(Iterable<String> ids, {Map<String, int>? at}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _removed = <String, int>{
      ..._removed,
      for (final id in ids) id: at?[id] ?? now,
    };
    await _removedJson.write(() => _removed);
  }

  /// [ids] reached the server marked as deleted: no need to keep them.
  Future<void> forgetRemoved(Iterable<String> ids) async {
    final drop = ids.toSet();
    if (!_removed.keys.any(drop.contains)) return;
    _removed = <String, int>{
      for (final e in _removed.entries)
        if (!drop.contains(e.key)) e.key: e.value,
    };
    await _removedJson.write(() => _removed);
  }

  Future<void> load() async {
    try {
      final raw = await _removedJson.read();
      _removed = <String, int>{
        if (raw is Map)
          for (final e in raw.entries)
            if (e.value is num) '${e.key}': (e.value as num).toInt(),
      };
    } catch (_) {
      _removed = const <String, int>{};
    }
    try {
      final raw = await _json.read();
      // No file is no hosts: a fresh install, or after everything was erased.
      final read = raw is List
          ? raw
                .whereType<Map<String, Object?>>()
                .map(Host.fromJson)
                .toList(growable: false)
          : const <Host>[];
      // Tags from before the one tag rule ("Home Lab", kept as typed) made
      // what a computer's are ("home-lab"), once: the Tags filter then has
      // one chip for both. Not an edit of the person's: its time stays.
      _hosts = read.map(_tidy).toList(growable: false);
      _loadError = null;
      if (!listEquals(
        <List<String>>[for (final h in read) h.tags].expand((t) => t).toList(),
        <List<String>>[for (final h in _hosts) h.tags].expand((t) => t).toList(),
      )) {
        await _persist();
      }
    } catch (e) {
      // A corrupt file must not brick the app. Surface it and start empty
      // rather than throwing on launch, and move the file aside first: the
      // next save would otherwise overwrite the only copy of the hosts.
      _loadError = e;
      _hosts = const <Host>[];
      await _json.setAside();
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  /// [h] with its tags as they're kept (tags.dart), whoever wrote them: the
  /// editor, an import, a backup, the server's copy.
  static Host _tidy(Host h) {
    final tags = cleanTags(h.tags);
    return listEquals(tags, h.tags) ? h : h.copyWith(tags: tags);
  }

  Future<void> _persist() =>
      _json.write(() => _hosts.map((h) => h.toJson()).toList(growable: false));

  Future<Host> add({
    required String label,
    required String address,
    required Protocol protocol,
    int? port,
    String? username,
    String? macAddress,
    AuthMode authMode = AuthMode.auto,
    List<String> tags = const <String>[],
    String? sshKeyId,
    Resolution? resolution,
    String? jumpHostId,
    String? wakeViaId,
    QualityPreset? quality,
    bool? playAudio,
    bool? shareClipboard,
    RemoteLayout? keyboardLayout,
  }) async {
    final host = Host(
      id: _uuid.v4(),
      label: label.trim(),
      address: address.trim(),
      protocol: protocol,
      port: port ?? protocol.defaultPort,
      username: (username ?? '').trim().isEmpty ? null : username!.trim(),
      macAddress: macAddress == null ? null : normalizeMac(macAddress),
      authMode: authMode,
      tags: cleanTags(tags),
      sshKeyId: sshKeyId,
      resolution: resolution,
      jumpHostId: jumpHostId,
      wakeViaId: wakeViaId,
      quality: quality,
      playAudio: playAudio,
      shareClipboard: shareClipboard,
      keyboardLayout: keyboardLayout,
      modified: DateTime.now(),
    );
    _hosts = <Host>[..._hosts, host];
    notifyListeners();
    await _persist();
    return host;
  }

  /// Saves [host]. An edit (anything but when it was connected to or what
  /// it runs, which change by themselves) is stamped with the time, so the
  /// newer of two copies can be told; [stamp] false keeps the host's own
  /// time, for one that came in from the server.
  Future<void> update(Host host, {bool stamp = true}) async {
    final i = _hosts.indexWhere((h) => h.id == host.id);
    if (i < 0) return;
    host = _tidy(host);
    if (stamp && _editKey(_hosts[i]) != _editKey(host)) {
      host = host.copyWith(modified: DateTime.now());
    }
    _hosts = <Host>[..._hosts]..[i] = host;
    notifyListeners();
    await _persist();
  }

  /// What counts as an edit of a host, for telling which of two copies is the
  /// newer: what a person chooses and what is kept in step with the web console
  /// (its name, place, sign-in and display choices, notes and tags, star).
  /// Not what the app works out or does for itself (a MAC address learned, the
  /// system found out, a tunnel, a key, a jump host, when it was connected to),
  /// which would otherwise make this device's copy look newer than the web's.
  static const _chosen = <String>{
    'label',
    'address',
    'protocol',
    'port',
    'username',
    'authMode',
    'tags',
    'group',
    'quality',
    'keyboardLayout',
    'resolution',
    'playAudio',
    'shareClipboard',
    'shareFolder',
    'microphone',
    'gateway',
    'gatewayUsername',
    'favorite',
    'notes',
    'viewOnly',
    'wallpaper',
    'animations',
    'visualStyles',
    'fontSmoothing',
  };

  static String _editKey(Host h) {
    final json = h.toJson();
    return jsonEncode(<String, Object?>{for (final k in _chosen) k: json[k]});
  }

  /// Adds a copy of [host] under a new id, right after the original, with
  /// " Copy" on the name and no connection history.
  Future<Host> duplicate(Host host) async {
    final json = <String, Object?>{
      ...host.toJson(),
      'id': _uuid.v4(),
      'label': '${host.label} Copy',
      // As the web console's Duplicate: the copy isn't a favorite.
      'favorite': false,
      'lastConnected': null,
      'modified': DateTime.now().toUtc().toIso8601String(),
    };
    final copy = Host.fromJson(json);
    final i = _hosts.indexWhere((h) => h.id == host.id);
    _hosts = <Host>[..._hosts]..insert(i < 0 ? _hosts.length : i + 1, copy);
    notifyListeners();
    await _persist();
    return copy;
  }

  Future<void> remove(String id) async {
    // Marked first (its file written alongside the hosts'), so a host gone
    // from the file is never one the next sync doesn't know was deleted.
    // Both writes are awaited, so nothing is still writing once this returns.
    final marked = markRemoved(<String>[id]);
    _hosts = _hosts.where((h) => h.id != id).toList(growable: false);
    notifyListeners();
    await Future.wait(<Future<void>>[marked, _persist()]);
  }

  Future<void> markConnected(String id) async {
    final i = _hosts.indexWhere((h) => h.id == id);
    if (i < 0) return;
    _hosts = <Host>[..._hosts]
      ..[i] = _hosts[i].copyWith(lastConnected: DateTime.now());
    notifyListeners();
    await _persist();
  }

  /// Brings in hosts from a backup: [incoming] replaces a host with the same
  /// id and adds the rest, or with [replace] becomes the whole list. With
  /// [markRemoved] (a person's Restore that replaces), the hosts it drops
  /// count as deleted on purpose, for syncing.
  Future<void> restore(
    List<Host> incoming, {
    bool replace = false,
    bool markRemoved = false,
  }) async {
    incoming = incoming.map(_tidy).toList(growable: false);
    if (replace && markRemoved) {
      final keep = <String>{for (final h in incoming) h.id};
      final gone = <String>[
        for (final h in _hosts)
          if (!keep.contains(h.id)) h.id,
      ];
      if (gone.isNotEmpty) await this.markRemoved(gone);
    }
    if (replace) {
      _hosts = List<Host>.unmodifiable(incoming);
    } else {
      final byId = <String, Host>{for (final h in incoming) h.id: h};
      _hosts = <Host>[
        for (final h in _hosts) byId.remove(h.id) ?? h,
        ...byId.values,
      ];
    }
    notifyListeners();
    await _persist();
  }

  /// Every distinct tag in use, sorted, for the filter bar.
  List<String> get allTags {
    final set = <String>{for (final h in _hosts) ...h.tags};
    return set.toList()..sort();
  }

  /// The groups in use, in the order the host list shows them.
  List<String> get allGroups {
    final set = <String>{for (final h in _hosts) ?h.group};
    return set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Renames group [from] to [to] on every host in it, or takes them out of
  /// any group when [to] is null.
  Future<void> renameGroup(String from, String? to) async {
    final name = to?.trim();
    _hosts = <Host>[
      for (final h in _hosts)
        h.group == from
            ? h.copyWith(group: name, clearGroup: name == null || name.isEmpty)
            : h,
    ];
    notifyListeners();
    await _persist();
  }
}
