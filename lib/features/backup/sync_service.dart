import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/settings/settings_store.dart';
import '../../l10n/l10n.dart';
import '../hosts/data/host_store.dart';
import '../hosts/model/host.dart';
import '../keys/key_store.dart';
import '../server/periscope_server.dart';
import '../terminal/known_hosts.dart';
import '../terminal/snippets.dart';
import '../vault/vault.dart';
import 'backup.dart';
import 'host_mirror.dart';
import 'mirror_merge.dart';
import 'shared_hosts.dart';
import 'sync_merge.dart';
import 'web_prefs.dart';

/// Where the sync passphrase is kept on this device (its vault).
const syncPassphraseSecret = 'sync.passphrase';

/// Keeps this person's connections in step with their Periscope Server, when
/// they turned that on: after a change (a few seconds later), when the app
/// opens or comes back, and every ten minutes. What goes up is the app's
/// encrypted backup, so the server only holds what it can't read.
///
/// Each pass pulls what the server has, merges it with what is here and with
/// what was there when this device last synced ([mergeBackups]), applies the
/// result and pushes it. A push made from an out-of-date copy is refused by
/// the server and the pass starts again.
class SyncService extends ChangeNotifier with WidgetsBindingObserver {
  SyncService({
    required this.server,
    required this.hosts,
    required this.keys,
    required this.snippets,
    required this.vault,
    required this.settings,
    this.codec = const BackupCodec(),
    this.knownHosts,
    this.knownCertificates,
    @visibleForTesting this.directoryOverride,
    this.wait = const Duration(seconds: 5),
    this.deviceName = 'Periscope',
    this.shared,
  });

  final PeriscopeServer server;
  final HostStore hosts;
  final KeyStore keys;
  final SnippetStore snippets;
  final Vault vault;
  final SettingsStore settings;
  final BackupCodec codec;
  final KnownHosts? knownHosts;
  final KnownHosts? knownCertificates;
  final Directory? directoryOverride;
  final Duration wait;
  final String deviceName;

  /// The hosts others shared with this person, fetched with each mirror pass;
  /// kept apart from [hosts] and never mirrored back.
  final SharedHosts? shared;

  /// Hosts edited both here and on the server, waiting for someone to choose
  /// (Settings > Backup and Restore > On the Server).
  final List<HostConflict> conflicts = <HostConflict>[];

  Timer? _later;
  Timer? _every;
  bool _running = false;
  bool _again = false;
  bool _applying = false;
  bool _started = false;
  DateTime? _lastSynced;
  String? _error;

  /// Whether it's on and has somewhere to sync to.
  bool get enabled =>
      (settings.syncAuto || settings.syncWeb) && server.signedIn;
  bool get busy => _running;
  DateTime? get lastSynced => _lastSynced;

  /// Why the last pass didn't finish, in words; null when it did.
  String? get error => _error;

  /// Starts watching for changes. Safe to call again.
  void start() {
    if (_started) return;
    _started = true;
    hosts.addListener(_changed);
    keys.addListener(_changed);
    snippets.addListener(_changed);
    server.addListener(_serverChanged);
    settings.addListener(_settingsChanged);
    _settingsSeen = settings.syncedValues();
    WidgetsBinding.instance.addObserver(this);
    _every = Timer.periodic(const Duration(minutes: 10), (_) => syncSoon());
    unawaited(loadConflicts());
    unawaited(shared?.load(serverKey: settings.serverKey));
    if (enabled) syncSoon(after: Duration.zero);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    hosts.removeListener(_changed);
    keys.removeListener(_changed);
    snippets.removeListener(_changed);
    server.removeListener(_serverChanged);
    settings.removeListener(_settingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    _every?.cancel();
    _later?.cancel();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) syncSoon();
  }

  bool _wasSignedIn = false;
  void _serverChanged() {
    // Signed in (or back after a restart): a pass.
    if (server.signedIn && !_wasSignedIn) syncSoon();
    // Signed out: what others shared is theirs to show only while signed in.
    if (!server.signedIn && _wasSignedIn) unawaited(shared?.clear());
    _wasSignedIn = server.signedIn;
  }

  bool _wasOn = false;
  String? _settingsSeen;
  void _settingsChanged() {
    final on = settings.syncAuto || settings.syncWeb;
    if (on && !_wasOn) syncSoon(after: Duration.zero);
    _wasOn = on;
    // A setting that syncs was changed here (not by a pass applying one).
    final now = settings.syncedValues();
    final before = _settingsSeen;
    _settingsSeen = now;
    if (before != null && before != now && !_applying && on) syncSoon();
  }

  void _changed() {
    if (_applying) return;
    syncSoon();
  }

  /// A pass in a few seconds (a burst of changes is one).
  void syncSoon({Duration? after}) {
    if (!enabled) return;
    _later?.cancel();
    _later = Timer(after ?? wait, () => unawaited(syncNow()));
  }

  Future<File> _baseFile() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}sync_base.bin');
  }

  /// One pass. Does nothing when it's off; one already running runs again
  /// when it ends.
  Future<void> syncNow() async {
    if (!enabled) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    notifyListeners();
    try {
      // The web mirror runs whether or not the encrypted sync gets through
      // (a wrong passphrase there mustn't stop the web console's list).
      Object? failed;
      StackTrace? where;
      if (settings.syncAuto) {
        try {
          await _pass();
        } on Object catch (e, st) {
          failed = e;
          where = st;
        }
      }
      if (settings.syncWeb) {
        await _mirror();
      } else {
        await shared?.clear();
      }
      if (failed != null) Error.throwWithStackTrace(failed, where!);
      _error = null;
      _lastSynced = DateTime.now();
    } on ServerException catch (e) {
      _error = e.message;
    } on BackupException catch (e) {
      _error = switch (e.problem) {
        BackupProblem.wrongPassword => tr.syncWrongPassphrase,
        BackupProblem.tooNew => tr.backupTooNew,
        _ => tr.syncDamaged,
      };
    } on SyncNeedsPassphrase {
      _error = tr.syncNeedsPassphrase;
    } on _Stopped {
      _error = tr.syncDeletedElsewhere;
    } on Object catch (e) {
      _error = '$e';
    } finally {
      _running = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      unawaited(syncNow());
    }
  }

  Future<File> _conflictsFile() async {
    final base = await _baseFile();
    return File(
      '${base.parent.path}${Platform.pathSeparator}sync_conflicts.json',
    );
  }

  Future<void> _saveConflicts() async {
    final f = await _conflictsFile();
    await f.writeAsString(
      jsonEncode(<Object?>[
        for (final c in conflicts)
          <String, Object?>{
            'local': c.local.toJson(),
            'remote': c.remote.toJson(),
          },
      ]),
    );
    notifyListeners();
  }

  /// Brings back conflicts waiting from before the app was closed.
  Future<void> loadConflicts() async {
    try {
      final f = await _conflictsFile();
      if (!f.existsSync()) return;
      final list = jsonDecode(await f.readAsString()) as List;
      conflicts
        ..clear()
        ..addAll(<HostConflict>[
          for (final e in list)
            if (e is Map)
              HostConflict(
                Host.fromJson((e['local'] as Map).cast<String, Object?>()),
                Host.fromJson((e['remote'] as Map).cast<String, Object?>()),
              ),
        ]);
      notifyListeners();
    } on Object {
      // A damaged list is no list.
    }
  }

  /// Settles one conflict: [keepMine] puts this device's version back (it
  /// goes to the server at the next sync), [keepBoth] adds this device's as a
  /// copy, and neither leaves the server's.
  Future<void> resolve(
    HostConflict c, {
    bool keepMine = false,
    bool keepBoth = false,
  }) async {
    _applying = true;
    try {
      if (keepMine) {
        await hosts.update(c.local);
      } else if (keepBoth) {
        await hosts.restore(<Host>[
          Host.fromJson(<String, Object?>{
            ...c.local.toJson(),
            'id':
                '${c.local.id}-local-${DateTime.now().millisecondsSinceEpoch}',
            'label': '${c.local.label} (this device)',
          }),
        ]);
      }
    } finally {
      _applying = false;
    }
    conflicts.removeWhere((x) => x.local.id == c.local.id);
    await _saveConflicts();
    if (keepMine || keepBoth) syncSoon(after: Duration.zero);
  }

  /// What the mirror with the web console has done lately (see
  /// mirror_history.dart).
  Future<MirrorLog> mirrorLog() async {
    final base = await _baseFile();
    return MirrorLog(
      File('${base.parent.path}${Platform.pathSeparator}mirror_log.json'),
    );
  }

  /// This device's hosts and the web console's, matched.
  Future<void> _mirror() async {
    final base = await _baseFile();
    _applying = true;
    try {
      final mirrored = await mirrorHosts(
        server: server,
        hosts: hosts,
        baseFile: File(
          '${base.parent.path}${Platform.pathSeparator}mirror_base.json',
        ),
        knownHosts: knownHosts,
        knownCertificates: knownCertificates,
        serverKey: settings.serverKey,
        log: MirrorLog(
          File('${base.parent.path}${Platform.pathSeparator}mirror_log.json'),
        ),
      );
      // What others shared with this person, in the same pass; and which of
      // this person's hosts the server holds, to share from here.
      final key = settings.serverKey;
      shared?.setMirrored(mirrored, serverKey: key);
      await shared?.fetch(server, serverKey: key);
      // The look and the Wake routers follow the web console's too (and it
      // follows these).
      if (settings.syncAppSettings) {
        await mirrorPrefs(server: server, settings: settings);
      }
    } finally {
      _applying = false;
    }
  }

  Future<Backup> _collect(bool withSecrets) => collectBackup(
    hosts: hosts,
    keys: keys,
    vault: vault,
    settings: settings,
    includeSecrets: withSecrets,
    includeSettings: false,
    syncSettings: settings.syncAppSettings,
    knownHosts: knownHosts,
    knownCertificates: knownCertificates,
    snippets: snippets,
  );

  Future<void> _pass() async {
    final passphrase = await vault.secret(syncPassphraseSecret);
    if (passphrase == null || passphrase.isEmpty) throw SyncNeedsPassphrase();
    final withSecrets = settings.syncSecrets;
    final withSettings = settings.syncAppSettings;
    // Another server than the one this state is from: start over.
    final here = settings.serverKey;
    if (settings.syncFor != here) {
      await forgetBase();
      await settings.setSyncFor(here);
    }
    var status = await server.syncStatus();
    if (status == null) throw ServerException(tr.syncOff);

    final baseFile = await _baseFile();
    Backup base = Backup(
      created: DateTime.fromMillisecondsSinceEpoch(0),
      hosts: const <Host>[],
    );
    var known = settings.syncVersion;
    if (baseFile.existsSync()) {
      try {
        base = await codec.decode(await baseFile.readAsBytes(), passphrase);
      } on BackupException {
        known = 0;
      }
    } else {
      known = 0;
    }

    final mark = status.mark;
    final epoch = status.epoch;
    final seenEpoch = settings.syncEpoch;
    // The server's data was restored from a backup: a new epoch.
    final newEpoch = epoch != null && seenEpoch != null && seenEpoch != epoch;
    // Deleted from the server on another device since this one synced (and
    // maybe started afresh there since): this device stops too, rather than
    // putting it all back. Checked first: a new copy after a delete starts at
    // version 1, which is not a restore.
    final seenMark = settings.syncMark;
    if (!newEpoch && mark != null && seenMark != null && seenMark != mark) {
      await _stopDeletedElsewhere();
      return;
    }
    // A restore (or, from a server that doesn't say epochs, versions that went
    // back): what this device last synced with is not what's there. It's set
    // aside (so nothing missing there reads as deleted, and a host held
    // differently is a conflict to review), keeping the deletes it knew of.
    final wentBack =
        known > 0 && status.latest != null && status.latest!.version < known;
    if (newEpoch || wentBack) {
      await hosts.markRemoved(base.removed.keys, at: base.removed);
      await forgetBase();
      base = Backup(
        created: DateTime.fromMillisecondsSinceEpoch(0),
        hosts: const <Host>[],
      );
      known = 0;
      _held.clear();
    }

    for (var attempt = 0; attempt < 4; attempt++) {
      final local = await _collect(withSecrets);
      final removedAt = hosts.removedIds;
      final removedHere = removedAt.keys.toSet();
      final latest = status!.latest;
      Backup next;
      var pushBase = latest?.version ?? 0;
      if (latest == null) {
        if (local.hosts.isEmpty && local.snippets.isEmpty) {
          await _settled(epoch: epoch, mark: mark);
          return;
        }
        next = local;
      } else if (latest.version == known) {
        if (!differs(
          base,
          local,
          withSecrets: withSecrets,
          withSettings: withSettings,
        )) {
          await _settled(epoch: epoch, mark: mark);
          return;
        }
        // Only this device changed: the server's copy is the base, and what
        // this device doesn't sync goes back up as it is there.
        next = carryThrough(
          local,
          base,
          withSecrets: withSecrets,
          withSettings: withSettings,
          removedHere: removedHere,
        );
      } else {
        final sealed = await server.syncPull(latest.version);
        final remote = await _open(sealed, passphrase, status);
        final found = <HostConflict>[];
        final held = <String>[];
        next = mergeBackups(
          base,
          local,
          remote,
          withSecrets: withSecrets,
          withSettings: withSettings,
          conflicts: found,
          held: held,
          removedHere: removedHere,
          removedBefore: removedAt,
        );
        // Until the next merge says otherwise.
        _held
          ..clear()
          ..addAll(held);
        if (found.isNotEmpty) {
          for (final c in found) {
            conflicts.removeWhere((x) => x.local.id == c.local.id);
            conflicts.add(c);
          }
          await _saveConflicts();
        }
        await _apply(next, local, withSecrets, withSettings);
        if (!differs(
              remote,
              next,
              withSecrets: withSecrets,
              withSettings: withSettings,
            ) &&
            jsonEncode(remote.removed) == jsonEncode(next.removed)) {
          // Nothing of this device's to add: it's the server's copy now.
          await baseFile.writeAsBytes(sealed);
          await settings.setSyncVersion(latest.version);
          await hosts.forgetRemoved(removedHere);
          await _settled(epoch: epoch, mark: mark);
          return;
        }
      }
      final sealed = await codec.encode(next, passphrase);
      try {
        final version = await server.syncPush(
          sealed,
          base: pushBase,
          device: deviceName,
          mark: mark,
          epoch: epoch,
        );
        await baseFile.writeAsBytes(sealed);
        await settings.setSyncVersion(version);
        await hosts.forgetRemoved(removedHere);
        await _settled(epoch: epoch, mark: mark);
        return;
      } on SyncDeletedElsewhere {
        await _stopDeletedElsewhere();
        return;
      } on SyncConflict catch (c) {
        // Another device pushed meanwhile: the pass starts again from there
        // (or from scratch, when the server was restored meanwhile).
        if (attempt == 3) rethrow;
        status = c.status;
        if (c.status.epoch != null && c.status.epoch != epoch) {
          // Restored from a backup meanwhile: a fresh pass sees it as such.
          _again = true;
          return;
        }
        known = settings.syncVersion;
        final latestNow = status.latest;
        if (latestNow == null) return;
        pushBase = latestNow.version;
      }
    }
  }

  /// [sealed] opened with [passphrase]; a passphrase changed on another
  /// device since is said as such.
  Future<Backup> _open(
    Uint8List sealed,
    String passphrase,
    SyncStatus status,
  ) async {
    try {
      return await codec.decode(sealed, passphrase);
    } on BackupException catch (e) {
      final rekeyed = status.rekeyed;
      if (e.problem == BackupProblem.wrongPassword && rekeyed != null) {
        throw ServerException(
          tr.syncPassphraseChanged(
            rekeyed.device.isEmpty ? tr.accountSyncSomeDevice : rekeyed.device,
            DateFormat.yMMMd().add_jm().format(rekeyed.at),
          ),
        );
      }
      rethrow;
    }
  }

  /// [sealed] was just pushed from this device by hand as [version] (Sync
  /// Now with automatic sync off): it is what the server has, so the next
  /// pass starts from it.
  Future<void> rememberPushed(
    Uint8List sealed,
    int version,
    SyncStatus? status,
  ) async {
    final f = await _baseFile();
    await f.writeAsBytes(sealed);
    await settings.setSyncVersion(version);
    await settings.setSyncFor(settings.serverKey);
    await _settled(epoch: status?.epoch, mark: status?.mark);
  }

  /// Encrypts what the server keeps with [next] instead of [current], as a new
  /// version the other devices are told about (they ask for the new one at
  /// their next sync), and keeps [next] here. Throws [BackupException] when
  /// [current] doesn't open what's there.
  Future<void> changePassphrase(String current, String next) async {
    var status = await server.syncStatus();
    if (status == null) throw ServerException(tr.syncOff);
    for (var attempt = 0; attempt < 3; attempt++) {
      final latest = status!.latest;
      if (latest == null) break;
      final remote = await codec.decode(
        await server.syncPull(latest.version),
        current,
      );
      final sealed = await codec.encode(remote, next);
      try {
        final version = await server.syncPush(
          sealed,
          base: latest.version,
          device: deviceName,
          mark: status.mark,
          epoch: status.epoch,
          rekey: true,
        );
        await vault.setSecret(syncPassphraseSecret, next);
        await rememberPushed(sealed, version, status);
        _error = null;
        notifyListeners();
        syncSoon(after: Duration.zero);
        return;
      } on SyncConflict catch (c) {
        if (attempt == 2) rethrow;
        status = c.status;
      }
    }
    // Nothing kept yet: the new one is simply this device's from now on.
    await vault.setSecret(syncPassphraseSecret, next);
    await forgetBase();
    notifyListeners();
  }

  /// Hosts gone from the server all at once that were kept here (and sent back
  /// up), by name: the last pass's, until the server's data changes again.
  List<String> get held => List<String>.unmodifiable(_held);
  final List<String> _held = <String>[];

  /// What the server was when this device last finished a pass.
  Future<void> _settled({String? epoch, String? mark}) async {
    if (epoch != null) await settings.setSyncEpoch(epoch);
    if (mark != null) await settings.setSyncMark(mark);
  }

  /// The synced copy was deleted from the server on another device: this
  /// device stops syncing and says why, keeping its own connections.
  Future<void> _stopDeletedElsewhere() async {
    await forgetBase();
    await settings.setSyncMark(null);
    await settings.setSyncAuto(false);
    throw const _Stopped();
  }

  /// Puts [merged] into the stores. Keys and secrets only when they sync.
  Future<void> _apply(
    Backup merged,
    Backup local,
    bool withSecrets,
    bool withSettings,
  ) async {
    _applying = true;
    try {
      final keep = <String>{for (final h in merged.hosts) h.id};
      for (final h in hosts.hosts) {
        if (!keep.contains(h.id)) await vault.forget(h.id);
      }
      if (withSecrets) {
        await keys.restore(merged.keys, merged.keyPems, replace: true);
        for (final e in merged.passwords.entries) {
          await vault.setPassword(e.key, e.value);
        }
        for (final e in merged.passphrases.entries) {
          await vault.setKeyPassphrase(e.key, e.value);
        }
        for (final e in merged.gatewayPasswords.entries) {
          await vault.setGatewayPassword(e.key, e.value);
        }
      }
      await (knownHosts ?? KnownHosts()).trustAll(merged.knownHosts);
      await (knownCertificates ?? KnownHosts.certificates()).trustAll(
        merged.knownCertificates,
      );
      final keyIds = <String>{for (final k in keys.keys) k.id};
      await hosts.restore(<Host>[
        for (final h in merged.hosts)
          if (withSecrets && h.sshKeyId != null && !keyIds.contains(h.sshKeyId))
            h.copyWith(clearSshKey: true)
          else
            h,
      ], replace: true);
      await snippets.restore(merged.snippets, replace: true);
      final s = merged.settings;
      if (withSettings && s != null) await settings.applySync(s);
    } finally {
      _applying = false;
    }
  }

  /// Forgets what was synced before (signing out of the server, deleting it
  /// there): the next time starts from a merge of both sides.
  Future<void> forgetBase() async {
    final f = await _baseFile();
    if (f.existsSync()) await f.delete();
    await settings.setSyncVersion(0);
  }
}

/// The sync passphrase isn't on this device (entered again in Settings).
class SyncNeedsPassphrase implements Exception {}

/// Syncing stopped here because the synced copy was deleted elsewhere.
class _Stopped implements Exception {
  const _Stopped();
}
