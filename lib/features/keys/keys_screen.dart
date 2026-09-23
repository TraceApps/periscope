import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_prompt.dart';
import '../../core/widgets/trust_dialog.dart';
import '../hosts/model/host.dart';
import '../terminal/known_hosts.dart';
import '../terminal/ssh_client_service.dart';
import 'key_store.dart';

/// Lists, creates and imports SSH keys, and installs them on hosts.
class KeysScreen extends StatelessWidget {
  const KeysScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).keys;
    return Scaffold(
      appBar: AppBar(title: const Text('SSH Keys')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final keys = store.keys;
          return ListView(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s4, Tk.s6),
            children: <Widget>[
              _Actions(
                onGenerate: () => _generate(context),
                onImport: () => _import(context),
              ),
              const SizedBox(height: Tk.s4),
              if (keys.isEmpty)
                const _Empty()
              else
                for (final key in keys) ...<Widget>[
                  _KeyCard(sshKey: key),
                  const SizedBox(height: Tk.s3),
                ],
            ],
          );
        },
      ),
    );
  }

  static String _defaultLabel() {
    final platform = Platform.isAndroid
        ? 'Android'
        : Platform.isWindows
        ? 'Windows'
        : Platform.isLinux
        ? 'Linux'
        : 'Device';
    return 'Periscope on $platform';
  }

  Future<void> _generate(BuildContext context) async {
    final store = AppScope.of(context).keys;
    final messenger = ScaffoldMessenger.of(context);
    final label = await _askLabel(
      context,
      title: 'Generate Key',
      initial: _defaultLabel(),
      confirm: 'Generate',
    );
    if (label == null) return;
    final key = await store.generate(label);
    messenger.showSnackBar(SnackBar(content: Text('Created ${key.label}')));
  }

  Future<void> _import(BuildContext context) async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _ImportDialog(),
    );
    if (result == null || !context.mounted) return;
    final (label, pem) = result;
    final store = AppScope.of(context).keys;
    final messenger = ScaffoldMessenger.of(context);

    String? passphrase;
    while (true) {
      try {
        final key = await store.import(label, pem, passphrase: passphrase);
        messenger.showSnackBar(
          SnackBar(content: Text('Imported ${key.label}')),
        );
        return;
      } on KeyImportException catch (e) {
        if (!context.mounted) return;
        if (!e.needsPassphrase) {
          messenger.showSnackBar(SnackBar(content: Text(e.message)));
          return;
        }
        passphrase = await promptPassword(
          context,
          title: 'Unlock Key',
          message: passphrase == null
              ? 'This key is protected by a passphrase. It is needed once, to '
                    'import the key; after that the system keychain protects it.'
              : 'That passphrase did not unlock the key. Try again.',
          fieldLabel: 'Passphrase',
          confirmLabel: 'Unlock',
        );
        if (passphrase == null) return;
      }
    }
  }
}

Future<String?> _askLabel(
  BuildContext context, {
  required String title,
  required String initial,
  required String confirm,
}) async {
  final controller = TextEditingController(text: initial);
  try {
    return await showDialog<String>(
      context: context,
      builder: (ctx) {
        void submit() {
          final v = controller.text.trim();
          if (v.isNotEmpty) Navigator.of(ctx).pop(v);
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name'),
            onSubmitted: (_) => submit(),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: Text(confirm)),
          ],
        );
      },
    );
  } finally {
    controller.dispose();
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.onGenerate, required this.onImport});

  final VoidCallback onGenerate;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: Tk.s2,
      runSpacing: Tk.s2,
      children: <Widget>[
        FilledButton.icon(
          onPressed: onGenerate,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Generate Key'),
        ),
        OutlinedButton.icon(
          onPressed: onImport,
          icon: const Icon(Icons.file_download_outlined, size: 18),
          label: const Text('Import Key'),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Tk.s6),
      child: Column(
        children: <Widget>[
          Icon(Icons.key_outlined, size: 40, color: c.textFaint),
          const SizedBox(height: Tk.s3),
          Text('No keys yet', style: t.titleMedium),
          const SizedBox(height: Tk.s2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              'A key signs you in without a password, and cannot be guessed '
              'or phished. Generate one here, install it on a host, then pick '
              'it in that host\'s settings.',
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

enum _KeyAction { copy, install, rename, delete }

class _KeyCard extends StatelessWidget {
  const _KeyCard({required this.sshKey});

  final SshKey sshKey;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s1, Tk.s3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.vpn_key_outlined, size: 20, color: c.accent),
            ),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(sshKey.label, style: t.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    sshKey.type,
                    style: monoStyle(context, size: 11, color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s1),
                  SelectableText(
                    sshKey.fingerprint,
                    style: monoStyle(context, size: 11, color: c.textFaint),
                  ),
                ],
              ),
            ),
            PopupMenuButton<_KeyAction>(
              tooltip: 'Key Actions',
              onSelected: (a) => _act(context, a),
              itemBuilder: (_) => const <PopupMenuEntry<_KeyAction>>[
                PopupMenuItem(
                  value: _KeyAction.copy,
                  child: Text('Copy Public Key'),
                ),
                PopupMenuItem(
                  value: _KeyAction.install,
                  child: Text('Install on Host'),
                ),
                PopupMenuItem(value: _KeyAction.rename, child: Text('Rename')),
                PopupMenuDivider(),
                PopupMenuItem(value: _KeyAction.delete, child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _act(BuildContext context, _KeyAction action) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case _KeyAction.copy:
        await Clipboard.setData(ClipboardData(text: sshKey.publicKey));
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Public key copied. Add it to ~/.ssh/authorized_keys on the host.',
            ),
          ),
        );
      case _KeyAction.install:
        await _install(context);
      case _KeyAction.rename:
        final label = await _askLabel(
          context,
          title: 'Rename Key',
          initial: sshKey.label,
          confirm: 'Rename',
        );
        if (label != null) await scope.keys.rename(sshKey.id, label);
      case _KeyAction.delete:
        final users = scope.hosts.hosts
            .where((h) => h.sshKeyId == sshKey.id)
            .toList();
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete Key?'),
            content: Text(
              users.isEmpty
                  ? 'The private key is removed from this device. Hosts that '
                        'have the public key keep it until you remove it there.'
                  : '${users.map((h) => h.label).join(', ')} '
                        '${users.length == 1 ? 'uses' : 'use'} this key and will '
                        'fall back to a password.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: PsColors.of(ctx).danger,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (go != true) return;
        for (final h in users) {
          await scope.hosts.update(h.copyWith(clearSshKey: true));
        }
        await scope.keys.delete(sshKey.id);
    }
  }

  Future<void> _install(BuildContext context) async {
    final scope = AppScope.of(context);
    final hosts = scope.hosts.hosts
        .where((h) => h.protocol == Protocol.ssh)
        .toList();
    final messenger = ScaffoldMessenger.of(context);
    if (hosts.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Add an SSH host first.')),
      );
      return;
    }
    final host = await showModalBottomSheet<Host>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s2),
              child: Text(
                'Install on Host',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final h in hosts)
              ListTile(
                leading: const Icon(Icons.terminal),
                title: Text(h.label),
                subtitle: Text(
                  '${h.username ?? '?'}@${h.endpoint}',
                  style: monoStyle(ctx, size: 11.5),
                ),
                onTap: () => Navigator.of(ctx).pop(h),
              ),
          ],
        ),
      ),
    );
    if (host == null || !context.mounted) return;
    final username = host.username;
    if (username == null || username.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Set a username on that host first.')),
      );
      return;
    }

    const ssh = SshClientService();
    final known = KnownHosts();
    var password = await scope.vault.password(host.id);
    while (context.mounted) {
      final result = await ssh.openClient(
        host: host.address,
        port: host.port,
        username: username,
        knownHosts: known,
        password: password,
      );
      if (!context.mounted) {
        if (result is SshClientOpen) result.client.close();
        return;
      }
      switch (result) {
        case SshClientOpen(:final client):
          final problem = await ssh.installKey(client, sshKey.publicKey);
          client.close();
          if (problem != null) {
            messenger.showSnackBar(
              SnackBar(content: Text('Could not install the key: $problem')),
            );
            return;
          }
          if (host.sshKeyId != sshKey.id) {
            await scope.hosts.update(host.copyWith(sshKeyId: sshKey.id));
          }
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Installed on ${host.label}, which now signs in with this key.',
              ),
            ),
          );
          return;
        case SshHostKeyUnknown(:final endpoint, :final fingerprint):
          final ok = await showTrustDialog(
            context,
            title: 'Unknown Host Key',
            body:
                'Periscope has not connected to $endpoint before. Check that '
                'this matches the host\'s key before accepting it.',
            details: <(String, String)>[('Fingerprint', fingerprint)],
            acceptLabel: 'Accept',
          );
          if (!ok) return;
          await known.trust(endpoint, fingerprint);
        case SshHostKeyChanged(:final endpoint, :final expected, :final actual):
          final ok = await showTrustDialog(
            context,
            title: 'Host Key Changed',
            body:
                'The key for $endpoint is not the one previously accepted. '
                'Only continue if you know why it changed.',
            details: <(String, String)>[
              ('Previous', expected),
              ('Now', actual),
            ],
            acceptLabel: 'Accept New Key',
            danger: true,
          );
          if (!ok) return;
          await known.trust(endpoint, actual);
        case SshNeedsPassword():
          password = await promptPassword(
            context,
            title: 'Password for $username',
            message: 'Needed once, to add the key to ${host.label}.',
            confirmLabel: 'Install',
          );
          if (password == null) return;
        case SshConnected(:final client):
          client.close();
          return;
        case SshFailed(:final message):
          messenger.showSnackBar(
            SnackBar(content: Text('Could not connect: $message')),
          );
          return;
      }
    }
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog();

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final TextEditingController _label = TextEditingController(
    text: 'Imported Key',
  );
  final TextEditingController _pem = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    _pem.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await openFile();
    if (file == null) return;
    final text = await file.readAsString();
    setState(() {
      _pem.text = text;
      if (_label.text == 'Imported Key') _label.text = file.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = _pem.text.trim().isNotEmpty && _label.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Import Key'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TextField(
                controller: _label,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Tk.s3),
              TextField(
                controller: _pem,
                minLines: 6,
                maxLines: 10,
                autocorrect: false,
                enableSuggestions: false,
                style: monoStyle(context, size: 11),
                decoration: const InputDecoration(
                  labelText: 'Private Key',
                  hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Tk.s2),
              TextButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: const Text('Choose File'),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: ready
              ? () => Navigator.of(context).pop((_label.text.trim(), _pem.text))
              : null,
          child: const Text('Import'),
        ),
      ],
    );
  }
}
