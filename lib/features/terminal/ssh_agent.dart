import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

/// Periscope's keys, lent to an SSH host the way `ssh -A` lends an agent's:
/// programs there (git, ssh to the next machine) can ask for them to be
/// listed and to sign with them, and never see the private keys.
///
/// Only listing and signing are answered; adding, removing and locking keys
/// are refused, so a host can't change what it's lent. Each signature is
/// reported through [onSigned], with the key's name, so the user can see
/// when their keys are used.
class PeriscopeAgent implements SSHAgentHandler {
  PeriscopeAgent(List<(String, SSHKeyPair)> keys, {this.onSigned})
    : _keys = keys,
      _signer = SSHKeyPairAgent(<SSHKeyPair>[for (final (_, k) in keys) k]);

  final List<(String, SSHKeyPair)> _keys;
  final SSHKeyPairAgent _signer;

  /// Called with a key's name after the host has signed with it.
  final void Function(String keyName)? onSigned;

  // SSH agent protocol message numbers (draft-miller-ssh-agent).
  static const int _failure = 5;
  static const int _requestIdentities = 11;
  static const int _identitiesAnswer = 12;
  static const int _signRequest = 13;
  static const int _signResponse = 14;

  @override
  Future<Uint8List> handleRequest(Uint8List request) async {
    if (request.isEmpty) return _fail();
    switch (request[0]) {
      case _requestIdentities:
        return _identities();
      case _signRequest:
        final reply = await _signer.handleRequest(request);
        if (reply.isNotEmpty && reply[0] == _signResponse) {
          final name = _nameFor(request);
          if (name != null) onSigned?.call(name);
        }
        return reply;
      default:
        return _fail();
    }
  }

  /// The keys, each named as Periscope names it, as `ssh-add -l` shows.
  Uint8List _identities() {
    final out = BytesBuilder(copy: false)
      ..addByte(_identitiesAnswer)
      ..add(_uint32(_keys.length));
    for (final (name, key) in _keys) {
      out
        ..add(_string(key.toPublicKey().encode()))
        ..add(_string(utf8.encode(name)));
    }
    return out.takeBytes();
  }

  /// The name of the key a sign request is for: the request starts with the
  /// key's public blob, as an SSH string.
  String? _nameFor(Uint8List request) {
    if (request.length < 5) return null;
    final length = ByteData.sublistView(request, 1, 5).getUint32(0);
    if (5 + length > request.length) return null;
    final blob = Uint8List.sublistView(request, 5, 5 + length);
    for (final (name, key) in _keys) {
      final mine = key.toPublicKey().encode();
      if (mine.length == blob.length && _same(mine, blob)) return name;
    }
    return null;
  }

  static Uint8List _uint32(int n) =>
      (ByteData(4)..setUint32(0, n)).buffer.asUint8List();

  /// An SSH string: its length, then its bytes.
  static Uint8List _string(List<int> bytes) =>
      (BytesBuilder(copy: false)
            ..add(_uint32(bytes.length))
            ..add(bytes))
          .takeBytes();

  static bool _same(Uint8List a, Uint8List b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Uint8List _fail() => Uint8List.fromList(<int>[_failure]);
}
