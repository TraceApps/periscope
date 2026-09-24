import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/settings/settings_store.dart';
import '../model/host.dart';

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

  Future<void> load() async {
    try {
      final file = await _file();
      if (file.existsSync()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is List) {
          _hosts = raw
              .whereType<Map<String, Object?>>()
              .map(Host.fromJson)
              .toList(growable: false);
        }
      }
      _loadError = null;
    } catch (e) {
      // A corrupt file must not brick the app. Surface it and start empty
      // rather than throwing on launch; the file is left alone so it can be
      // inspected rather than silently overwritten.
      _loadError = e;
      _hosts = const <Host>[];
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> _persist() async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert(_hosts.map((h) => h.toJson()).toList(growable: false)),
      flush: true,
    );
    await tmp.rename(file.path);
  }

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
    QualityPreset? quality,
    bool? playAudio,
    bool? shareClipboard,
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
      tags: tags,
      sshKeyId: sshKeyId,
      resolution: resolution,
      jumpHostId: jumpHostId,
      quality: quality,
      playAudio: playAudio,
      shareClipboard: shareClipboard,
    );
    _hosts = <Host>[..._hosts, host];
    notifyListeners();
    await _persist();
    return host;
  }

  Future<void> update(Host host) async {
    final i = _hosts.indexWhere((h) => h.id == host.id);
    if (i < 0) return;
    _hosts = <Host>[..._hosts]..[i] = host;
    notifyListeners();
    await _persist();
  }

  /// Adds a copy of [host] under a new id, right after the original, with
  /// " Copy" on the name and no connection history.
  Future<Host> duplicate(Host host) async {
    final json = <String, Object?>{
      ...host.toJson(),
      'id': _uuid.v4(),
      'label': '${host.label} Copy',
      'lastConnected': null,
    };
    final copy = Host.fromJson(json);
    final i = _hosts.indexWhere((h) => h.id == host.id);
    _hosts = <Host>[..._hosts]..insert(i < 0 ? _hosts.length : i + 1, copy);
    notifyListeners();
    await _persist();
    return copy;
  }

  Future<void> remove(String id) async {
    _hosts = _hosts.where((h) => h.id != id).toList(growable: false);
    notifyListeners();
    await _persist();
  }

  Future<void> markConnected(String id) async {
    final i = _hosts.indexWhere((h) => h.id == id);
    if (i < 0) return;
    _hosts = <Host>[..._hosts]
      ..[i] = _hosts[i].copyWith(lastConnected: DateTime.now());
    notifyListeners();
    await _persist();
  }

  /// Every distinct tag in use, sorted, for the filter bar.
  List<String> get allTags {
    final set = <String>{for (final h in _hosts) ...h.tags};
    return set.toList()..sort();
  }
}
