import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/password_prompt.dart';
import '../../core/widgets/trust_dialog.dart';
import '../hosts/model/host.dart';
import 'known_hosts.dart';
import 'ssh_client_service.dart';
import '../../l10n/l10n.dart';

/// Connects to an SSH host for something other than a terminal (file
/// browsing, installing a key), walking the user through host key checks and
/// a password prompt the same way the terminal does. Resolves null when the
/// user backs out or the connection fails; failures are shown as a snackbar.
Future<SSHClient?> openSshClient(
  BuildContext context,
  Host host, {
  String? passwordMessage,
  bool useKey = true,
}) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final username = host.username;
  if (username == null || username.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(tr.sshSetUsername)));
    return null;
  }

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
          details: <(String, String)>[(tr.sshFingerprint, fingerprint)],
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
            (tr.sshPrevious, expected),
            (tr.sshNow, actual),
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
      case SshFailed(:final message):
        messenger.showSnackBar(
          SnackBar(content: Text(tr.sshConnectFailed(message))),
        );
        return null;
    }
  }
  return null;
}
