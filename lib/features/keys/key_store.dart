import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pinenacl/digests.dart';
import 'package:pinenacl/ed25519.dart' as ed25519;
import 'package:uuid/uuid.dart';

import '../vault/vault.dart';
import '../../l10n/l10n.dart';
import '../../core/storage/json_file.dart';

/// The public half of an SSH key, safe to keep in plain text.
@immutable
class SshKey {
  const SshKey({
    required this.id,
    required this.label,
    required this.type,
    required this.publicKey,
    required this.fingerprint,
    required this.created,
  });

  final String id;
  final String label;

  /// e.g. `ssh-ed25519`, `ssh-rsa`, `ecdsa-sha2-nistp256`.
  final String type;

  /// A line for `authorized_keys`: type, base64 blob, comment.
  final String publicKey;

  /// `SHA256:...`, as `ssh-keygen -l` prints it.
  final String fingerprint;

  final DateTime created;

  SshKey copyWith({String? label}) => SshKey(
    id: id,
    label: label ?? this.label,
    type: type,
    publicKey: publicKey,
    fingerprint: fingerprint,
    created: created,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'label': label,
    'type': type,
    'publicKey': publicKey,
    'fingerprint': fingerprint,
    'created': created.toIso8601String(),
  };

  factory SshKey.fromJson(Map<String, Object?> json) => SshKey(
    id: json['id']! as String,
    label: json['label']! as String,
    type: json['type']! as String,
    publicKey: json['publicKey']! as String,
    fingerprint: json['fingerprint']! as String,
    created:
        DateTime.tryParse(json['created'] as String? ?? '') ?? DateTime(2026),
  );
}

/// Why an import failed, worded for the person importing.
class KeyImportException implements Exception {
  const KeyImportException(this.message, {this.needsPassphrase = false});

  final String message;
  final bool needsPassphrase;

  @override
  String toString() => message;
}

/// SSH keys: public details in `keys.json`, private keys in the keychain.
///
/// Mirrors how hosts and passwords are split. An encrypted key is unlocked
/// once, at import, and kept in the keychain decrypted, so connecting never
/// stops to ask for a passphrase; the keychain is what protects it at rest,
/// exactly as it protects saved passwords.
class KeyStore extends ChangeNotifier {
  KeyStore({required this._vault, @visibleForTesting this.directoryOverride});

  static const _fileName = 'keys.json';
  static const _uuid = Uuid();

  final Vault _vault;

  @visibleForTesting
  final Directory? directoryOverride;

  List<SshKey> _keys = const <SshKey>[];

  List<SshKey> get keys => _keys;

  SshKey? byId(String? id) {
    if (id == null) return null;
    for (final k in _keys) {
      if (k.id == id) return k;
    }
    return null;
  }

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  late final JsonFile _json = JsonFile(_file);

  Future<void> load() async {
    try {
      final raw = await _json.read();
      // No file is no keys: a fresh install, or after everything was erased.
      _keys = raw is List
          ? raw
                .whereType<Map<String, Object?>>()
                .map(SshKey.fromJson)
                .toList(growable: false)
          : const <SshKey>[];
    } catch (_) {
      // Leave the list empty rather than crash; the private keys are still
      // in the keychain and a re-import restores the entry. The file is kept
      // aside so the next save does not erase what it listed.
      _keys = const <SshKey>[];
      await _json.setAside();
    }
    notifyListeners();
  }

  Future<void> _persist() =>
      _json.write(() => _keys.map((k) => k.toJson()).toList());

  /// Makes a new Ed25519 key. Ed25519 because it is small, fast, and accepted
  /// by every OpenSSH release of the last decade.
  Future<SshKey> generate(String label) async {
    final signing = ed25519.SigningKey.generate();
    final pair = OpenSSHEd25519KeyPair(
      Uint8List.fromList(signing.verifyKey.asTypedList),
      // NaCl's 64-byte form, seed then public key, is the layout OpenSSH
      // stores for Ed25519.
      Uint8List.fromList(signing.asTypedList),
      label,
    );
    return _add(label, pair);
  }

  /// Imports a private key in OpenSSH or PEM form.
  Future<SshKey> import(String label, String pem, {String? passphrase}) async {
    final text = pem.trim();
    if (!text.contains('PRIVATE KEY')) {
      throw KeyImportException(tr.keyErrorNotPrivate);
    }
    final encrypted = SSHKeyPair.isEncryptedPem(text);
    if (encrypted && (passphrase == null || passphrase.isEmpty)) {
      throw KeyImportException(
        tr.keyErrorNeedsPassphrase,
        needsPassphrase: true,
      );
    }
    final List<SSHKeyPair> pairs;
    try {
      pairs = SSHKeyPair.fromPem(text, encrypted ? passphrase : null);
    } catch (e) {
      throw KeyImportException(
        encrypted ? tr.keyErrorWrongPassphrase : tr.keyErrorUnreadable('$e'),
        needsPassphrase: encrypted,
      );
    }
    if (pairs.isEmpty) {
      throw KeyImportException(tr.keyErrorEmpty);
    }
    return _add(label, pairs.first);
  }

  Future<SshKey> _add(String label, SSHKeyPair pair) async {
    final blob = pair.toPublicKey().encode();
    final key = SshKey(
      id: _uuid.v4(),
      label: label,
      type: pair.type,
      publicKey: '${pair.type} ${base64.encode(blob)} ${_comment(label)}',
      fingerprint: fingerprintOf(blob),
      created: DateTime.now(),
    );
    // Private key first: an entry whose secret failed to save would be a key
    // that silently cannot sign.
    await _vault.setSshKey(key.id, pair.toPem());
    _keys = <SshKey>[..._keys, key];
    notifyListeners();
    await _persist();
    return key;
  }

  /// authorized_keys comments end at the first space, so keep it one token,
  /// and keep it to characters that need no quoting in a shell command.
  static String _comment(String label) {
    final cleaned = label
        .trim()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'[^A-Za-z0-9._@+-]'), '');
    return cleaned.isEmpty ? 'periscope' : cleaned;
  }

  /// OpenSSH's fingerprint: unpadded base64 of the SHA-256 of the key blob.
  static String fingerprintOf(Uint8List blob) =>
      'SHA256:${base64.encode(Hash.sha256(blob)).replaceAll('=', '')}';

  /// Brings in keys from a backup, each with its private key when [pems]
  /// has it. A key without one is left out: it could never sign.
  Future<void> restore(
    List<SshKey> incoming,
    Map<String, String> pems, {
    bool replace = false,
  }) async {
    final usable = <SshKey>[];
    for (final k in incoming) {
      final pem = pems[k.id];
      if (pem == null) continue;
      await _vault.setSshKey(k.id, pem);
      usable.add(k);
    }
    final byId = <String, SshKey>{for (final k in usable) k.id: k};
    _keys = replace
        ? usable
        : <SshKey>[
            for (final k in _keys) byId.remove(k.id) ?? k,
            ...byId.values,
          ];
    notifyListeners();
    await _persist();
  }

  Future<void> rename(String id, String label) async {
    _keys = <SshKey>[
      for (final k in _keys)
        if (k.id == id) k.copyWith(label: label) else k,
    ];
    notifyListeners();
    await _persist();
  }

  Future<void> delete(String id) async {
    _keys = _keys.where((k) => k.id != id).toList(growable: false);
    notifyListeners();
    await _persist();
    await _vault.setSshKey(id, null);
  }

  /// The signing identities for [id], or null when the key is gone or the
  /// keychain cannot be read.
  Future<List<SSHKeyPair>?> identities(String? id) async {
    // The host's chosen key first, then the other saved ones, as ssh offers
    // its IdentityFile and then ~/.ssh: a key-only server would otherwise
    // be asked for a password it refuses whatever it is, when the right key
    // is saved but not chosen (or another was). At most [_maxOffered], since
    // servers give up after a handful of attempts (OpenSSH's MaxAuthTries is
    // 6) and a password still has to fit.
    final ids = <String>[
      if (id != null && _keys.any((k) => k.id == id)) id,
      for (final k in _keys)
        if (k.id != id) k.id,
    ].take(_maxOffered);
    final pairs = <SSHKeyPair>[];
    for (final i in ids) {
      final pem = await _vault.sshKey(i);
      if (pem == null) continue;
      try {
        pairs.addAll(SSHKeyPair.fromPem(pem));
      } catch (_) {
        // A key that no longer reads is skipped, not fatal.
      }
    }
    return pairs.isEmpty ? null : pairs;
  }

  static const int _maxOffered = 5;

  /// Every saved key that can sign, with its name, for an SSH agent lent to
  /// a host (see ssh_agent.dart). Keys the keychain won't give up are left
  /// out.
  Future<List<(String, SSHKeyPair)>> agentKeys() async {
    final out = <(String, SSHKeyPair)>[];
    for (final k in _keys) {
      final pem = await _vault.sshKey(k.id);
      if (pem == null) continue;
      try {
        for (final pair in SSHKeyPair.fromPem(pem)) {
          out.add((k.label, pair));
        }
      } catch (_) {
        // A key that no longer reads is skipped, not fatal.
      }
    }
    return out;
  }
}
