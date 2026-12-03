import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/settings/settings_store.dart';
import '../../src/rust/api/secrets.dart' as secrets;
import '../hosts/data/host_store.dart';
import '../hosts/model/host.dart';
import '../keys/key_store.dart';
import '../terminal/known_hosts.dart';
import '../terminal/snippets.dart';
import '../vault/vault.dart';

/// Everything a backup file holds.
///
/// On disk it is this as JSON, encrypted under the user's backup password
/// (Argon2id and XChaCha20-Poly1305, in the Rust core's secrets module).
/// Always encrypted, even without saved passwords in it: a host list is a
/// map of someone's machines.
@immutable
class Backup {
  const Backup({
    required this.created,
    required this.hosts,
    this.keys = const <SshKey>[],
    this.keyPems = const <String, String>{},
    this.passwords = const <String, String>{},
    this.passphrases = const <String, String>{},
    this.gatewayPasswords = const <String, String>{},
    this.knownHosts = const <String, String>{},
    this.knownCertificates = const <String, String>{},
    this.settings,
    this.snippets = const <Snippet>[],
    this.removed = const <String, int>{},
  });

  static const format = 'periscope-backup';
  static const version = 1;

  final DateTime created;
  final List<Host> hosts;
  final List<SshKey> keys;

  /// Private keys by key id; empty in a backup made without secrets.
  final Map<String, String> keyPems;

  /// Saved passwords and key passphrases by host id.
  final Map<String, String> passwords;
  final Map<String, String> passphrases;

  /// Remote Desktop Gateway passwords by host id.
  final Map<String, String> gatewayPasswords;

  /// Accepted SSH host keys and RDP certificates, by endpoint.
  final Map<String, String> knownHosts;
  final Map<String, String> knownCertificates;

  /// App settings, when they were included.
  final Map<String, Object?>? settings;

  /// Saved terminal commands.
  final List<Snippet> snippets;

  /// Hosts deleted on purpose on some device (by id, when, in milliseconds),
  /// for syncing: a device told a host was deleted deletes it too, where one
  /// that is just missing may be kept (see mergeBackups).
  final Map<String, int> removed;

  bool get hasSecrets =>
      keyPems.isNotEmpty ||
      passwords.isNotEmpty ||
      passphrases.isNotEmpty ||
      gatewayPasswords.isNotEmpty;

  Map<String, Object?> toJson() => <String, Object?>{
    'format': format,
    'version': version,
    'created': created.toUtc().toIso8601String(),
    'hosts': <Object?>[for (final h in hosts) h.toJson()],
    'keys': <Object?>[for (final k in keys) k.toJson()],
    'keyPems': keyPems,
    'passwords': passwords,
    'passphrases': passphrases,
    'gatewayPasswords': gatewayPasswords,
    'knownHosts': knownHosts,
    'knownCertificates': knownCertificates,
    'settings': ?settings,
    'snippets': <Object?>[for (final s in snippets) s.toJson()],
    if (removed.isNotEmpty) 'removed': removed,
  };

  /// Reads a decrypted backup. Throws [BackupException] for anything that is
  /// not one, or comes from a newer Periscope.
  factory Backup.fromJson(Object? json) {
    if (json is! Map<String, Object?> || json['format'] != format) {
      throw const BackupException(BackupProblem.notABackup);
    }
    final v = json['version'];
    if (v is! int || v > version) {
      throw const BackupException(BackupProblem.tooNew);
    }
    Map<String, String> strings(String key) => <String, String>{
      for (final e
          in ((json[key] as Map?) ?? const <String, Object?>{}).entries)
        if (e.value is String) '${e.key}': e.value as String,
    };
    try {
      return Backup(
        created:
            DateTime.tryParse('${json['created']}')?.toLocal() ??
            DateTime.fromMillisecondsSinceEpoch(0),
        hosts: <Host>[
          for (final h in (json['hosts'] as List?) ?? const <Object?>[])
            if (h is Map<String, Object?>) Host.fromJson(h),
        ],
        keys: <SshKey>[
          for (final k in (json['keys'] as List?) ?? const <Object?>[])
            if (k is Map<String, Object?>) SshKey.fromJson(k),
        ],
        keyPems: strings('keyPems'),
        passwords: strings('passwords'),
        passphrases: strings('passphrases'),
        gatewayPasswords: strings('gatewayPasswords'),
        knownHosts: strings('knownHosts'),
        knownCertificates: strings('knownCertificates'),
        settings: (json['settings'] as Map?)?.cast<String, Object?>(),
        snippets: <Snippet>[
          for (final s in (json['snippets'] as List?) ?? const <Object?>[])
            ?Snippet.fromJson(s),
        ],
        removed: <String, int>{
          for (final e
              in ((json['removed'] as Map?) ?? const <String, Object?>{})
                  .entries)
            if (e.value is num) '${e.key}': (e.value as num).toInt(),
        },
      );
    } catch (_) {
      throw const BackupException(BackupProblem.damaged);
    }
  }
}

enum BackupProblem { notABackup, tooNew, wrongPassword, damaged }

class BackupException implements Exception {
  const BackupException(this.problem);
  final BackupProblem problem;

  @override
  String toString() => 'BackupException(${problem.name})';
}

/// Encrypts and decrypts backup files. The Rust core does the work in the
/// app; tests pass something that needs no native library.
class BackupCodec {
  const BackupCodec({
    Future<Uint8List> Function(String password, Uint8List plain)? seal,
    Future<Uint8List> Function(String password, Uint8List sealed)? open,
    bool Function(Uint8List data)? isSealed,
    bool Function(Uint8List data)? isTooNew,
  }) : _seal = seal ?? _rustSeal,
       _open = open ?? _rustOpen,
       _isSealed = isSealed ?? _rustIsSealed,
       _isTooNew = isTooNew ?? (isSealed == null ? formatTooNew : _never);

  final Future<Uint8List> Function(String, Uint8List) _seal;
  final Future<Uint8List> Function(String, Uint8List) _open;
  final bool Function(Uint8List) _isSealed;
  final bool Function(Uint8List) _isTooNew;

  /// The Rust core's file format (secrets.rs FORMAT), the byte after "PSCB".
  static const _format = 1;
  static bool formatTooNew(Uint8List data) =>
      data.length > 4 && data[4] > _format;
  static bool _never(Uint8List _) => false;

  /// Whether [data] is a backup from a newer Periscope, which this one can't
  /// open whatever the password: said before a password is asked for.
  bool isTooNew(Uint8List data) => _isSealed(data) && _isTooNew(data);

  static Future<Uint8List> _rustSeal(String password, Uint8List plain) =>
      secrets.sealBackup(password: password, plaintext: plain);
  static Future<Uint8List> _rustOpen(String password, Uint8List sealed) =>
      secrets.openBackup(password: password, data: sealed);
  static bool _rustIsSealed(Uint8List data) =>
      secrets.isSealedBackup(data: data);

  Future<Uint8List> encode(Backup backup, String password) => _seal(
    password,
    Uint8List.fromList(utf8.encode(jsonEncode(backup.toJson()))),
  );

  /// Whether [data] is a Periscope backup at all, before asking for its
  /// password.
  bool looksLikeBackup(Uint8List data) => _isSealed(data);

  Future<Backup> decode(Uint8List data, String password) async {
    if (!_isSealed(data)) {
      throw const BackupException(BackupProblem.notABackup);
    }
    if (_isTooNew(data)) throw const BackupException(BackupProblem.tooNew);
    final Uint8List plain;
    try {
      plain = await _open(password, data);
    } catch (_) {
      throw const BackupException(BackupProblem.wrongPassword);
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(plain));
    } catch (_) {
      throw const BackupException(BackupProblem.damaged);
    }
    return Backup.fromJson(json);
  }
}

/// Gathers a backup from the app's stores.
Future<Backup> collectBackup({
  required HostStore hosts,
  required KeyStore keys,
  required Vault vault,
  required SettingsStore settings,
  required bool includeSecrets,
  required bool includeSettings,
  bool syncSettings = false,
  KnownHosts? knownHosts,
  KnownHosts? knownCertificates,
  SnippetStore? snippets,
  DateTime? now,
}) async {
  final sshHosts = knownHosts ?? KnownHosts();
  final certs = knownCertificates ?? KnownHosts.certificates();
  await sshHosts.load();
  await certs.load();

  final keyPems = <String, String>{};
  final passwords = <String, String>{};
  final passphrases = <String, String>{};
  final gatewayPasswords = <String, String>{};
  if (includeSecrets) {
    for (final k in keys.keys) {
      final pem = await vault.sshKey(k.id);
      if (pem != null) keyPems[k.id] = pem;
    }
    for (final h in hosts.hosts) {
      final pw = await vault.password(h.id);
      if (pw != null) passwords[h.id] = pw;
      final pp = await vault.keyPassphrase(h.id);
      if (pp != null) passphrases[h.id] = pp;
      final gp = await vault.gatewayPassword(h.id);
      if (gp != null) gatewayPasswords[h.id] = gp;
    }
  }
  return Backup(
    created: now ?? DateTime.now(),
    hosts: hosts.hosts,
    // Keys without their private half are of no use on another device.
    keys: includeSecrets ? keys.keys : const <SshKey>[],
    keyPems: keyPems,
    passwords: passwords,
    passphrases: passphrases,
    gatewayPasswords: gatewayPasswords,
    knownHosts: sshHosts.entries,
    knownCertificates: certs.entries,
    settings: includeSettings
        ? settings.exportable()
        : syncSettings
        ? settings.syncExport()
        : null,
    snippets: snippets?.snippets ?? const <Snippet>[],
  );
}

/// Puts [backup] into the app. [replace] swaps the host and key lists for
/// the backup's; otherwise the backup's hosts and keys join what is here,
/// replacing any with the same id.
Future<void> restoreBackup(
  Backup backup, {
  required HostStore hosts,
  required KeyStore keys,
  required Vault vault,
  required SettingsStore settings,
  required bool replace,
  required bool includeSettings,
  KnownHosts? knownHosts,
  KnownHosts? knownCertificates,
  SnippetStore? snippets,
}) async {
  if (replace) {
    final keep = <String>{for (final h in backup.hosts) h.id};
    for (final h in hosts.hosts) {
      if (!keep.contains(h.id)) await vault.forget(h.id);
    }
    for (final k in keys.keys) {
      if (!backup.keyPems.containsKey(k.id)) await vault.setSshKey(k.id, null);
    }
  }
  await keys.restore(backup.keys, backup.keyPems, replace: replace);
  for (final e in backup.passwords.entries) {
    await vault.setPassword(e.key, e.value);
  }
  for (final e in backup.passphrases.entries) {
    await vault.setKeyPassphrase(e.key, e.value);
  }
  for (final e in backup.gatewayPasswords.entries) {
    await vault.setGatewayPassword(e.key, e.value);
  }
  await (knownHosts ?? KnownHosts()).trustAll(backup.knownHosts);
  await (knownCertificates ?? KnownHosts.certificates()).trustAll(
    backup.knownCertificates,
  );
  // A host pointing at a key that did not come along would fail to sign in
  // with no hint why; it falls back to a password instead.
  final keyIds = <String>{for (final k in keys.keys) k.id};
  await hosts.restore(<Host>[
    for (final h in backup.hosts)
      if (h.sshKeyId != null && !keyIds.contains(h.sshKeyId))
        h.copyWith(clearSshKey: true)
      else
        h,
  ], replace: replace, markRemoved: replace);
  final s = backup.settings;
  if (includeSettings && s != null) await settings.restore(s);
  if (backup.snippets.isNotEmpty || replace) {
    await snippets?.restore(backup.snippets, replace: replace);
  }
}
