import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores per-host secrets in the platform keychain.
///
/// Passwords never go in `hosts.json`. That file is plain text by design so it
/// can be read, diffed and backed up; secrets live in KWallet, libsecret,
/// Windows Credential Manager or the Android Keystore instead, keyed by host id.
class Vault {
  // flutter_secure_storage 11's default AndroidOptions already uses AES-GCM
  // with RSA-OAEP key wrapping, so no explicit options are needed. The old
  // `encryptedSharedPreferences` flag was removed in that release.
  Vault({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static String _passwordKey(String hostId) => 'host.$hostId.password';
  static String _passphraseKey(String hostId) => 'host.$hostId.passphrase';
  static String _sshKeyKey(String keyId) => 'sshkey.$keyId.private';
  static String _gatewayKey(String hostId) => 'host.$hostId.gatewayPassword';

  Future<String?> password(String hostId) => _readOrNull(_passwordKey(hostId));

  Future<void> setPassword(String hostId, String? value) =>
      _writeOrDelete(_passwordKey(hostId), value);

  Future<String?> keyPassphrase(String hostId) =>
      _readOrNull(_passphraseKey(hostId));

  Future<void> setKeyPassphrase(String hostId, String? value) =>
      _writeOrDelete(_passphraseKey(hostId), value);

  /// The password for a host's Remote Desktop Gateway, when it has its own.
  Future<String?> gatewayPassword(String hostId) =>
      _readOrNull(_gatewayKey(hostId));

  Future<void> setGatewayPassword(String hostId, String? value) =>
      _writeOrDelete(_gatewayKey(hostId), value);

  /// An SSH private key in OpenSSH PEM form.
  Future<String?> sshKey(String keyId) => _readOrNull(_sshKeyKey(keyId));

  Future<void> setSshKey(String keyId, String? pem) =>
      _writeOrDelete(_sshKeyKey(keyId), pem);

  /// An app-wide secret, such as an API token, under [name].
  Future<String?> secret(String name) => _readOrNull('app.$name');

  Future<void> setSecret(String name, String? value) =>
      _writeOrDelete('app.$name', value);

  /// Removes every secret Periscope has stored: the app lock's last resort.
  Future<void> eraseAll() async {
    try {
      await _storage.deleteAll();
    } catch (_) {}
  }

  /// Called when a host is deleted so secrets do not outlive their host.
  ///
  /// Best effort: a locked keychain must not stop the host itself from being
  /// deleted.
  Future<void> forget(String hostId) async {
    for (final key in <String>[
      _passwordKey(hostId),
      _passphraseKey(hostId),
      _gatewayKey(hostId),
    ]) {
      try {
        await _storage.delete(key: key);
      } catch (_) {}
    }
  }

  /// A locked or unavailable keychain must not crash the app; the caller is
  /// expected to prompt for the secret instead. This mirrors a real failure we
  /// hit with krdp, where an empty password read produced an unexplained
  /// authentication rejection rather than a prompt.
  Future<String?> _readOrNull(String key) async {
    try {
      final v = await _storage.read(key: key);
      return (v == null || v.isEmpty) ? null : v;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeOrDelete(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _storage.delete(key: key);
    } else {
      await _storage.write(key: key, value: value);
    }
  }
}
