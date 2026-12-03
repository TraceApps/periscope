import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_prompt.dart';
import '../hosts/model/host.dart';
import '../terminal/ssh_client_service.dart';
import '../terminal/ssh_connect_flow.dart';
import '../vault/vault.dart';
import 'key_store.dart';
import '../lock/app_lock.dart';

/// Lists, creates and imports SSH keys, and installs them on hosts.
class KeysScreen extends StatelessWidget {
  const KeysScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).keys;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.keysTitle)),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final keys = store.keys;
          // The cards side by side on a wide window.
          return AdaptivePage(
            intro: _Actions(
              onGenerate: () => _generate(context),
              onImport: () => _import(context),
            ),
            runSpacing: Tk.s3,
            children: <Widget>[
              if (keys.isEmpty)
                const FullWidth(child: _Empty())
              else
                for (final key in keys) _KeyCard(sshKey: key),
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
      title: context.l10n.keysGenerateKey,
      initial: _defaultLabel(),
      confirm: context.l10n.keysGenerate,
    );
    if (label == null) return;
    try {
      final key = await store.generate(label);
      messenger.showSnackBar(
        SnackBar(content: Text(tr.keysCreated(key.label))),
      );
    } on VaultUnavailable {
      messenger.showSnackBar(
        SnackBar(content: Text(tr.keysCouldntSave(tr.keychainUnavailableWhy))),
      );
    }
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
          SnackBar(content: Text(tr.keysImported(key.label))),
        );
        return;
      } on VaultUnavailable {
        messenger.showSnackBar(
          SnackBar(content: Text(tr.keysCouldntSave(tr.keychainUnavailableWhy))),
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
          title: context.l10n.keysUnlockTitle,
          message: passphrase == null
              ? context.l10n.keysUnlockBody
              : context.l10n.keysUnlockWrong,
          fieldLabel: context.l10n.keysPassphrase,
          confirmLabel: context.l10n.keysUnlock,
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
            decoration: InputDecoration(labelText: context.l10n.keysName),
            onSubmitted: (_) => submit(),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(context.l10n.commonCancel),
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
          icon: const Icon(PsIcons.sparkle, size: 18),
          label: Text(context.l10n.keysGenerateKey),
        ),
        OutlinedButton.icon(
          onPressed: onImport,
          icon: const Icon(PsIcons.trayArrowDown, size: 18),
          label: Text(context.l10n.keysImportKey),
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
          Icon(PsIcons.key, size: 40, color: c.textFaint),
          const SizedBox(height: Tk.s3),
          Text(context.l10n.keysEmptyTitle, style: t.titleMedium),
          const SizedBox(height: Tk.s2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              context.l10n.keysEmptyBody,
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
              child: Icon(PsIcons.key, size: 20, color: c.accent),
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
                    style: monoStyle(context, size: 12, color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s1),
                  SelectableText(
                    sshKey.fingerprint,
                    style: monoStyle(context, size: 12, color: c.textFaint),
                  ),
                ],
              ),
            ),
            PopupMenuButton<_KeyAction>(
              tooltip: context.l10n.keysActions,
              onSelected: (a) => _act(context, a),
              itemBuilder: (_) => <PopupMenuEntry<_KeyAction>>[
                PopupMenuItem(
                  value: _KeyAction.copy,
                  child: Text(context.l10n.keysCopyPublic),
                ),
                PopupMenuItem(
                  value: _KeyAction.install,
                  child: Text(context.l10n.keysInstall),
                ),
                PopupMenuItem(
                  value: _KeyAction.rename,
                  child: Text(context.l10n.keysRename),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: _KeyAction.delete,
                  child: Text(
                    context.l10n.commonDelete,
                    style: TextStyle(color: PsColors.of(context).danger),
                  ),
                ),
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
        messenger.showSnackBar(SnackBar(content: Text(tr.keysCopied)));
      case _KeyAction.install:
        await _install(context);
      case _KeyAction.rename:
        final label = await _askLabel(
          context,
          title: context.l10n.keysRenameTitle,
          initial: sshKey.label,
          confirm: context.l10n.keysRename,
        );
        if (label != null) await scope.keys.rename(sshKey.id, label);
      case _KeyAction.delete:
        final users = scope.hosts.hosts
            .where((h) => h.sshKeyId == sshKey.id)
            .toList();
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(context.l10n.keysDeleteTitle),
            content: Text(
              users.isEmpty
                  ? context.l10n.keysDeleteBody
                  : '${users.map((h) => h.label).join(', ')} '
                        '${users.length == 1 ? 'uses' : 'use'} this key and will '
                        'fall back to a password.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(context.l10n.commonCancel),
              ),
              FilledButton(
                style: dangerButtonStyle(ctx),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(context.l10n.commonDelete),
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
        SnackBar(content: Text(context.l10n.keysInstallNoHosts)),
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
                context.l10n.keysInstall,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final h in hosts)
              ListTile(
                leading: const Icon(PsIcons.terminalWindow),
                title: Text(h.label),
                subtitle: Text(
                  '${h.username ?? '?'}@${h.endpoint}',
                  style: monoStyle(ctx, size: 12.5),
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
        SnackBar(content: Text(context.l10n.keysInstallNoUser)),
      );
      return;
    }

    // Password sign-in on purpose: the key being installed is not accepted
    // yet, and another key could hide whether this one works.
    final client = await openSshClient(
      context,
      host,
      useKey: false,
      passwordMessage: context.l10n.keysInstallPassword(host.label),
    );
    if (client == null) return;
    const ssh = SshClientService();
    final problem = await ssh.installKey(client, sshKey.publicKey);
    client.close();
    if (problem != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr.keysInstallFailed(problem))),
      );
      return;
    }
    if (host.sshKeyId != sshKey.id) {
      await scope.hosts.update(host.copyWith(sshKeyId: sshKey.id));
    }
    messenger.showSnackBar(
      SnackBar(content: Text(tr.keysInstalled(host.label))),
    );
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog();

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  late final TextEditingController _label = TextEditingController(
    text: tr.keysImportedKey,
  );
  final TextEditingController _pem = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    _pem.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await leavingBriefly(openFile);
    if (file == null) return;
    final text = await file.readAsString();
    setState(() {
      _pem.text = text;
      if (_label.text == tr.keysImportedKey) _label.text = file.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = _pem.text.trim().isNotEmpty && _label.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(context.l10n.keysImportKey),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TextField(
                controller: _label,
                decoration: InputDecoration(labelText: context.l10n.keysName),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Tk.s3),
              TextField(
                controller: _pem,
                minLines: 6,
                maxLines: 10,
                autocorrect: false,
                enableSuggestions: false,
                style: monoStyle(context, size: 12),
                decoration: InputDecoration(
                  labelText: context.l10n.keysPrivateKey,
                  hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Tk.s2),
              TextButton.icon(
                onPressed: _pick,
                icon: const Icon(PsIcons.fileArrowUp, size: 18),
                label: Text(context.l10n.keysChooseFile),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: ready
              ? () => Navigator.of(context).pop((_label.text.trim(), _pem.text))
              : null,
          child: Text(context.l10n.keysImport),
        ),
      ],
    );
  }
}
