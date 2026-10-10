import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/password_prompt.dart';
import '../../core/widgets/sign_in_prompt.dart';
import '../../core/widgets/trust_dialog.dart';
import '../hosts/model/host.dart';
import 'known_hosts.dart';
import 'ssh_client_service.dart';
import '../../l10n/l10n.dart';

/// Connects to an SSH host for something other than a terminal (file
/// browsing, installing a key), walking the user through host key checks and
/// a password prompt the same way the terminal does. Resolves null when the
/// user backs out or the connection fails; failures are shown as a snackbar.
///
/// A host reached through another SSH host (its Connect Through) is
/// connected through it, signing in there first; that one may have its own,
/// as a chain of jump hosts. The jump host's connection closes with the
/// returned client's.
Future<SSHClient?> openSshClient(
  BuildContext context,
  Host host, {
  String? passwordMessage,
  bool useKey = true,
  Set<String> through = const <String>{},
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final username = host.username;
  if (username == null || username.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(tr.sshSetUsername)));
    return null;
  }
  final (reached, jump) = await openJumpFor(context, host, through: through);
  if (!reached || !context.mounted) {
    jump?.close();
    return null;
  }
  final client = await _signIn(
    context,
    host,
    username,
    jump,
    passwordMessage: passwordMessage,
    useKey: useKey,
  );
  if (client == null) {
    jump?.close();
  } else if (jump != null) {
    unawaited(client.done.whenComplete(jump.close));
  }
  return client;
}

/// Signs in to the host [host] is reached through, if it has one. Returns
/// whether [host] can be reached (false: the jump host is gone, loops back,
/// or couldn't be signed in to, and the user has been told), and the jump
/// host's client, null when [host] is reached directly.
Future<(bool, SSHClient?)> openJumpFor(
  BuildContext context,
  Host host, {
  Set<String> through = const <String>{},
}) async {
  final jumpId = host.jumpHostId;
  if (jumpId == null) return (true, null);
  final messenger = ScaffoldMessenger.of(context);
  final jump = AppScope.of(context).hosts.hosts
      .where((h) => h.id == jumpId)
      .firstOrNull;
  if (jump == null) {
    messenger.showSnackBar(SnackBar(content: Text(tr.sessionTunnelHostGone)));
    return (false, null);
  }
  // A chain that comes back to a host already in it would never end.
  if (through.contains(jump.id) || jump.id == host.id) {
    messenger.showSnackBar(SnackBar(content: Text(tr.sshJumpLoop(jump.label))));
    return (false, null);
  }
  final client = await openSshClient(
    context,
    jump,
    through: <String>{...through, host.id},
  );
  return (client != null, client);
}

Future<SSHClient?> _signIn(
  BuildContext context,
  Host host,
  String username,
  SSHClient? via, {
  String? passwordMessage,
  bool useKey = true,
}) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);

  const ssh = SshClientService();
  final known = KnownHosts();
  var password = await scope.vault.password(host.id);
  final identities = useKey ? await scope.keys.identities(host.sshKeyId) : null;

  while (context.mounted) {
    final result = await ssh.openClient(
      host: host.address,
      port: host.port,
      username: username,
      knownHosts: known,
      password: password,
      identities: identities,
      via: via,
      onPrompt: (request) async => context.mounted
          ? promptSignIn(context, host: host.label, request: request)
          : null,
    );
    if (!context.mounted) {
      if (result is SshClientOpen) result.client.close();
      return null;
    }
    switch (result) {
      case SshClientOpen(:final client):
        return client;
      case SshConnected(:final client):
        return client;
      case SshHostKeyUnknown(:final endpoint, :final fingerprint):
        final ok = await showTrustDialog(
          context,
          title: tr.sshUnknownKeyTitle,
          body: tr.sshUnknownKeyBody(endpoint),
          details: <(String, String)>[(tr.sshFingerprint, formatFingerprint(fingerprint))],
          acceptLabel: tr.sshAccept,
        );
        if (!ok) return null;
        await known.trust(endpoint, fingerprint);
      case SshHostKeyChanged(:final endpoint, :final expected, :final actual):
        final ok = await showTrustDialog(
          context,
          title: tr.sshChangedKeyTitle,
          body: tr.sshChangedKeyShort(endpoint),
          details: <(String, String)>[
            (tr.sshPrevious, formatFingerprint(expected)),
            (tr.sshNow, formatFingerprint(actual)),
          ],
          acceptLabel: tr.sshAcceptNew,
          danger: true,
        );
        if (!ok) return null;
        await known.trust(endpoint, actual);
      case SshNeedsPassword():
        if (!context.mounted) return null;
        password = await promptPassword(
          context,
          title: tr.sshPasswordFor(username),
          message: passwordMessage,
        );
        if (password == null) return null;
      case SshCanceled():
        return null;
      case SshFailed(:final message):
        messenger.showSnackBar(
          SnackBar(content: Text(tr.sshConnectFailed(message))),
        );
        return null;
    }
  }
  return null;
}
