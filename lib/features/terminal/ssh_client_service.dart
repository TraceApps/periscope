import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

import '../../core/net_errors.dart';
import '../../core/widgets/sign_in_prompt.dart';
import 'known_hosts.dart';
import '../../l10n/l10n.dart';

/// Outcome of trying to open an SSH shell, so the UI can explain itself rather
/// than surfacing a raw exception.
sealed class SshConnectResult {
  const SshConnectResult();
}

/// Authenticated, with no shell open. What [SshClientService.openClient]
/// returns for one-off commands.
class SshClientOpen extends SshConnectResult {
  const SshClientOpen(this.client);

  final SSHClient client;
}

class SshConnected extends SshConnectResult {
  const SshConnected(this.client, this.shell);

  final SSHClient client;
  final SSHSession shell;
}

/// First time we have seen this endpoint. The user must accept the fingerprint
/// before we will connect.
class SshHostKeyUnknown extends SshConnectResult {
  const SshHostKeyUnknown({required this.endpoint, required this.fingerprint});

  final String endpoint;
  final String fingerprint;
}

/// The key changed since we last connected. This is either a rebuilt server or
/// an attack, and the two are indistinguishable from here, so it is never
/// resolved silently.
class SshHostKeyChanged extends SshConnectResult {
  const SshHostKeyChanged({
    required this.endpoint,
    required this.expected,
    required this.actual,
  });

  final String endpoint;
  final String expected;
  final String actual;
}

class SshNeedsPassword extends SshConnectResult {
  const SshNeedsPassword({this.keyRejected = false});

  /// A key was offered and the server turned it down, which is worth saying:
  /// it usually means the key was never added to authorized_keys.
  final bool keyRejected;
}

/// The user backed out of a sign-in prompt (a verification code, say).
class SshCanceled extends SshConnectResult {
  const SshCanceled();
}

class SshFailed extends SshConnectResult {
  const SshFailed(
    this.message, {
    this.technical,
    this.mayBeAsleep = false,
    this.network = false,
  });

  final String message;

  /// It never got as far as the server's sign-in (refused, no answer, cut
  /// off): a session reconnecting after a drop tries again, as the web's.
  final bool network;

  /// The error as it came, when [message] puts it in plain words.
  final String? technical;

  /// Nothing answered, as a sleeping machine doesn't: waking it may help.
  final bool mayBeAsleep;
}

/// Opens interactive SSH shells with real host key verification.
///
/// `onVerifyHostKey` must answer synchronously, so the trust decision cannot be
/// made mid-handshake. Instead the known-hosts file is consulted synchronously
/// during the handshake; an unknown or changed key aborts the connection and is
/// reported back, and the UI re-attempts once the user has accepted it.
class SshClientService {
  const SshClientService();

  /// Opens an interactive shell.
  Future<SshConnectResult> connect({
    required String host,
    required int port,
    required String username,
    required KnownHosts knownHosts,
    String? password,
    List<SSHKeyPair>? identities,
    SSHAgentHandler? agent,
    SSHClient? via,
    SignInPrompter? onPrompt,
    int columns = 80,
    int rows = 24,
  }) async {
    final opened = await openClient(
      onPrompt: onPrompt,
      host: host,
      port: port,
      username: username,
      knownHosts: knownHosts,
      password: password,
      identities: identities,
      agent: agent,
      via: via,
    );
    if (opened is! SshClientOpen) return opened;
    try {
      final shell = await opened.client.shell(
        pty: SSHPtyConfig(width: columns, height: rows),
      );
      return SshConnected(opened.client, shell);
    } catch (e) {
      opened.client.close();
      return SshFailed(tr.sshShellFailed('$e'));
    }
  }

  /// Appends [publicKey] to the account's authorized_keys, unless it is
  /// already there. Returns null on success, or what went wrong.
  ///
  /// The permissions matter: OpenSSH ignores an authorized_keys file, or a
  /// .ssh directory, that others can write to, and says nothing about why.
  Future<String?> installKey(SSHClient client, String publicKey) async {
    if (publicKey.contains("'") || publicKey.contains('\n')) {
      return tr.keyInstallUnsafe;
    }
    final command =
        "umask 077; mkdir -p ~/.ssh && touch ~/.ssh/authorized_keys && "
        "chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys && "
        "(grep -qxF '$publicKey' ~/.ssh/authorized_keys || "
        "printf '%s\\n' '$publicKey' >> ~/.ssh/authorized_keys)";
    try {
      final session = await client.execute(command);
      final stderr = StringBuffer();
      final errSub = session.stderr.listen(
        (d) => stderr.write(terminalDecoder.convert(d)),
      );
      await session.stdout.drain<void>();
      await session.done;
      await errSub.cancel();
      final code = session.exitCode;
      if (code == 0) return null;
      final detail = stderr.toString().trim();
      return detail.isEmpty ? tr.keyInstallExit('$code') : detail;
    } catch (e) {
      return tr.keyInstallFailed('$e');
    }
  }

  /// Connects and authenticates without opening a shell. With [agent],
  /// sessions opened on the client ask the server to forward it. With
  /// [via], the connection goes through that signed-in SSH host (a jump
  /// host, as OpenSSH's ProxyJump), which stays the caller's to close.
  Future<SshConnectResult> openClient({
    required String host,
    required int port,
    required String username,
    required KnownHosts knownHosts,
    String? password,
    List<SSHKeyPair>? identities,
    SSHAgentHandler? agent,
    SSHClient? via,
    SignInPrompter? onPrompt,
  }) async {
    await knownHosts.load();
    final endpoint = '$host:$port';
    final expected = knownHosts.fingerprintFor(endpoint);
    debugPrint(
      'SSH connect $username@$endpoint: keys ${identities?.length ?? 0}, '
      'password ${password == null || password.isEmpty ? 'no' : 'yes'}, '
      'host key ${expected == null ? 'not yet trusted' : 'trusted'}',
    );

    String? seenFingerprint;
    var rejected = false;
    // The saved password answers a password prompt once; asked again, it
    // was wrong, and the user is asked instead.
    var passwordOffered = false;
    // Backing out of a prompt ends the sign-in there, rather than as a
    // failure that asks for a password next.
    var canceled = false;

    SSHClient? client;
    try {
      final SSHSocket socket = via == null
          ? await SSHSocket.connect(
              host,
              port,
              timeout: const Duration(seconds: 12),
            )
          : await via
                .forwardLocal(host, port)
                .timeout(const Duration(seconds: 12));

      client = SSHClient(
        socket,
        username: username,
        // Keys are tried first; the server moves on to password only if it
        // declines them all.
        identities: identities,
        agentHandler: agent,
        // With no password to offer, decline rather than send an empty one:
        // an empty attempt is still a failed login, which fail2ban and
        // MaxAuthTries count against the user.
        onPasswordRequest: () =>
            (password == null || password.isEmpty) ? null : password,
        // Keyboard-interactive: a server's own questions, a verification
        // code, or its way of asking for the password.
        onUserInfoRequest: (request) async {
          if (request.prompts.isEmpty) return const <String>[];
          if (!passwordOffered) {
            final answers = answerWithPassword(request, password);
            if (answers != null) {
              passwordOffered = true;
              return answers;
            }
          }
          final answers = await onPrompt?.call(request);
          if (answers == null) canceled = true;
          return answers;
        },
        onVerifyHostKey: (type, fingerprint) {
          // dartssh2 hands over the OpenSSH-style fingerprint as UTF-8 bytes
          // of `SHA256:<base64>`, not a String.
          final printable = utf8.decode(fingerprint, allowMalformed: true);
          seenFingerprint = printable;
          if (expected == null || expected != printable) {
            rejected = true;
            return false;
          }
          return true;
        },
      );

      await client.authenticated;
      debugPrint('SSH connect $username@$endpoint: signed in');
      return SshClientOpen(client);
    } catch (e) {
      client?.close();
      debugPrint(
        'SSH connect $username@$endpoint failed: '
        '${rejected ? 'host key not trusted' : e.runtimeType}: $e',
      );

      // A rejected host key surfaces as a generic handshake error, so classify
      // it from what the callback recorded rather than from the exception.
      if (rejected && seenFingerprint != null) {
        if (expected == null) {
          return SshHostKeyUnknown(
            endpoint: endpoint,
            fingerprint: seenFingerprint!,
          );
        }
        return SshHostKeyChanged(
          endpoint: endpoint,
          expected: expected,
          actual: seenFingerprint!,
        );
      }

      if (canceled) return const SshCanceled();
      if (e is SSHAuthFailError || e is SSHAuthAbortError) {
        return (password == null || password.isEmpty)
            ? SshNeedsPassword(keyRejected: identities?.isNotEmpty ?? false)
            : SshFailed(tr.sshAuthFailed);
      }
      final plain = describeNetworkError(e, host, port, tr);
      return SshFailed(
        plain ?? e.toString(),
        technical: plain == null ? null : e.toString(),
        mayBeAsleep: mayBeAsleep(e),
        network: true,
      );
    }
  }
}

/// Asks the user what an SSH server's sign-in prompts want; null cancels.
typedef SignInPrompter = Future<List<String>?> Function(
  SSHUserInfoRequest request,
);

/// The saved [password] as the answer to [request], when the request is
/// only a hidden prompt for a password (the way many servers ask for it
/// over keyboard-interactive); null for anything else, a code included.
List<String>? answerWithPassword(SSHUserInfoRequest request, String? password) {
  if (password == null || password.isEmpty) return null;
  if (request.prompts.length != 1) return null;
  final p = request.prompts.single;
  if (p.echo) return null;
  final text = p.promptText.toLowerCase();
  if (!text.contains('password') || isCodePrompt(text)) return null;
  return <String>[password];
}

/// Decodes shell output without throwing on partial sequences, which happen
/// routinely when a multi-byte character straddles a packet boundary.
const Utf8Decoder terminalDecoder = Utf8Decoder(allowMalformed: true);

/// Decodes one stream of shell output as it arrives: a character whose bytes
/// are split across packets comes out whole with the packet that completes
/// it, where decoding each packet alone turned both halves into U+FFFD. One
/// per stream (standard output and standard error each have their own) and
/// a new one for each shell.
class TerminalStreamDecoder {
  final StringBuffer _decoded = StringBuffer();
  late final ByteConversionSink _sink = terminalDecoder.startChunkedConversion(
    StringConversionSink.fromStringSink(_decoded),
  );

  /// What [data] completes, as text; the bytes of a character still to be
  /// finished are held for the next call.
  String convert(List<int> data) {
    _sink.add(data);
    final text = _decoded.toString();
    _decoded.clear();
    return text;
  }
}
