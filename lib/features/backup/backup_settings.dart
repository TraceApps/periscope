import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../core/platform/save_file.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../lock/app_lock.dart';
import '../import/import_flow.dart';
import 'backup.dart';

/// Restores from a backup file: picks it, asks for its password, shows what
/// it holds and brings it in. For places other than Settings (the Hosts
/// screen's first-run Import).
Future<void> restoreFromBackup(BuildContext context) =>
    const BackupSettings()._restore(context);

/// Settings, Backup and Restore.
class BackupSettings extends StatelessWidget {
  const BackupSettings({this.codec = const BackupCodec(), super.key});

  final BackupCodec codec;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final remmina = remminaDirectories().isNotEmpty;
    final sshConfig = sshConfigFile() != null;
    // Its groups side by side on a wide window, as every settings page.
    return BalancedColumns(
      minColumnWidth: pageColumnWidth,
      runSpacing: 0,
      children: <Widget>[
        SettingsGroup(
          title: l.importGroup,
          children: <Widget>[
            SettingsLink(
              icon: Icons.move_to_inbox_rounded,
              title: l.importFiles,
              subtitle: l.importFilesBody,
              onTap: () => importFromFiles(context),
            ),
            if (remmina)
              SettingsLink(
                icon: Icons.input_rounded,
                title: l.importRemmina,
                subtitle: l.importRemminaBody,
                onTap: () => importFromRemmina(context),
              ),
            if (sshConfig)
              SettingsLink(
                icon: Icons.terminal_rounded,
                title: l.importSshConfig,
                subtitle: l.importSshConfigBody,
                onTap: () => importFromSshConfig(context),
              ),
          ],
        ),
        SettingsGroup(
          footer: l.backupFooter,
          children: <Widget>[
            SettingsLink(
              icon: Icons.save_alt_rounded,
              title: l.backupCreate,
              subtitle: l.backupCreateBody,
              onTap: () => _backUp(context),
            ),
            SettingsLink(
              icon: Icons.settings_backup_restore_rounded,
              title: l.backupRestore,
              subtitle: l.backupRestoreBody,
              onTap: () => _restore(context),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _backUp(BuildContext context) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final choice = await showDialog<_BackupChoice>(
      context: context,
      builder: (_) => const _BackupDialog(),
    );
    if (choice == null || !context.mounted) return;

    final bytes = await _withProgress(context, l.backupWorking, () async {
      final backup = await collectBackup(
        hosts: scope.hosts,
        keys: scope.keys,
        vault: scope.vault,
        settings: scope.settings,
        includeSecrets: choice.secrets,
        includeSettings: choice.settings,
        snippets: scope.snippets,
      );
      return codec.encode(backup, choice.password);
    });
    if (bytes == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.backupFailed)));
      return;
    }

    final name =
        'periscope-backup-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.periscope';
    try {
      final saved = await saveFileAs(
        bytes,
        name,
        mime: 'application/octet-stream',
        typeLabel: l.backupFileType,
        extension: 'periscope',
      );
      if (saved == null) return;
      messenger.showSnackBar(SnackBar(content: Text(l.backupSaved(saved))));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.backupFailed)));
    }
  }

  Future<void> _restore(BuildContext context) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final file = await leavingBriefly(() => openFile());
    if (file == null || !context.mounted) return;
    final data = await file.readAsBytes();
    if (!context.mounted) return;
    if (!codec.looksLikeBackup(data)) {
      await _explain(context, l.backupNotABackupTitle, l.backupNotABackupBody);
      return;
    }
    final backup = await showDialog<Backup>(
      context: context,
      builder: (_) => _PasswordDialog(codec: codec, data: data),
    );
    if (backup == null || !context.mounted) return;
    final plan = await showDialog<_RestoreChoice>(
      context: context,
      builder: (_) => _RestoreDialog(backup: backup),
    );
    if (plan == null || !context.mounted) return;
    final done = await _withProgress(context, l.backupRestoring, () async {
      await restoreBackup(
        backup,
        hosts: scope.hosts,
        keys: scope.keys,
        vault: scope.vault,
        settings: scope.settings,
        replace: plan.replace,
        includeSettings: plan.settings,
        snippets: scope.snippets,
      );
      return true;
    });
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          done == true ? l.backupRestored(backup.hosts.length) : l.backupFailed,
        ),
      ),
    );
  }

  Future<void> _explain(BuildContext context, String title, String body) =>
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(ctx.l10n.commonClose),
            ),
          ],
        ),
      );

  /// Runs [work] behind a small progress dialog; the password stretching
  /// takes a second or so. Null when it throws.
  Future<T?> _withProgress<T>(
    BuildContext context,
    String message,
    Future<T> Function() work,
  ) async {
    // The dialog opens on the root navigator, above Settings' own.
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: <Widget>[
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: Tk.s4),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      ),
    );
    try {
      return await work();
    } catch (_) {
      return null;
    } finally {
      navigator.pop();
    }
  }
}

class _BackupChoice {
  const _BackupChoice(
    this.password, {
    required this.secrets,
    required this.settings,
  });
  final String password;
  final bool secrets;
  final bool settings;
}

class _BackupDialog extends StatefulWidget {
  const _BackupDialog();

  @override
  State<_BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<_BackupDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _secrets = true;
  bool _settings = true;

  static const _minLength = 8;

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
    _confirm.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready =>
      _password.text.length >= _minLength && _password.text == _confirm.text;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final mismatch =
        _confirm.text.isNotEmpty && _password.text != _confirm.text;
    return AlertDialog(
      icon: const Icon(Icons.save_alt_rounded),
      title: Text(l.backupCreate),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.backupIncludeSecrets),
                subtitle: Text(l.backupIncludeSecretsBody),
                value: _secrets,
                onChanged: (v) => setState(() => _secrets = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.backupIncludeSettings),
                value: _settings,
                onChanged: (v) => setState(() => _settings = v),
              ),
              const SizedBox(height: Tk.s3),
              PasswordField(
                controller: _password,
                labelText: l.backupPassword,
                helperText: l.backupPasswordHelp(_minLength),
                autofocus: true,
              ),
              const SizedBox(height: Tk.s3),
              PasswordField(
                controller: _confirm,
                labelText: l.backupPasswordConfirm,
                helperText: mismatch ? l.backupPasswordMismatch : null,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _ready ? _submit : null,
          child: Text(l.backupSave),
        ),
      ],
    );
  }

  void _submit() {
    if (!_ready) return;
    Navigator.of(context).pop(
      _BackupChoice(_password.text, secrets: _secrets, settings: _settings),
    );
  }
}

/// Asks for a backup's password and opens it; pops with the backup.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.codec, required this.data});

  final BackupCodec codec;
  final Uint8List data;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_busy || _password.text.isEmpty) return;
    final l = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final backup = await widget.codec.decode(widget.data, _password.text);
      if (mounted) Navigator.of(context).pop(backup);
    } on BackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e.problem) {
          BackupProblem.wrongPassword => l.backupWrongPassword,
          BackupProblem.tooNew => l.backupTooNew,
          BackupProblem.notABackup ||
          BackupProblem.damaged => l.backupNotABackupBody,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      icon: const Icon(Icons.lock_open_rounded),
      title: Text(l.backupOpenTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.backupOpenBody),
            const SizedBox(height: Tk.s4),
            PasswordField(
              controller: _password,
              labelText: l.backupPassword,
              autofocus: true,
              onSubmitted: (_) => _open(),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Text(
                _error!,
                style: TextStyle(color: PsColors.of(context).danger),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _open,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.backupOpen),
        ),
      ],
    );
  }
}

class _RestoreChoice {
  const _RestoreChoice({required this.replace, required this.settings});
  final bool replace;
  final bool settings;
}

/// Shows what a backup holds and how to bring it in.
class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog({required this.backup});

  final Backup backup;

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  bool _replace = false;
  bool _settings = true;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final b = widget.backup;
    final t = Theme.of(context).textTheme;
    final when = DateFormat.yMMMd(Localizations.localeOf(context).toString())
        .add_jm()
        .format(b.created);
    final contents = <String>[
      l.backupHosts(b.hosts.length),
      if (b.keys.isNotEmpty) l.backupKeys(b.keys.length),
      if (b.passwords.isNotEmpty ||
          b.passphrases.isNotEmpty ||
          b.gatewayPasswords.isNotEmpty)
        l.backupHasPasswords,
      if (b.settings != null) l.backupHasSettings,
    ];
    return AlertDialog(
      icon: const Icon(Icons.settings_backup_restore_rounded),
      title: Text(l.backupRestore),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.backupMadeOn(when), style: t.bodyMedium),
              const SizedBox(height: Tk.s2),
              for (final line in contents)
                Padding(
                  padding: const EdgeInsets.only(bottom: Tk.s1),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: PsColors.of(context).reachable,
                      ),
                      const SizedBox(width: Tk.s2),
                      Expanded(child: Text(line)),
                    ],
                  ),
                ),
              const SizedBox(height: Tk.s3),
              RadioGroup<bool>(
                groupValue: _replace,
                onChanged: (v) => setState(() => _replace = v ?? false),
                child: Column(
                  children: <Widget>[
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: Text(l.backupMerge),
                      subtitle: Text(l.backupMergeBody),
                    ),
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text(l.backupReplace),
                      subtitle: Text(l.backupReplaceBody),
                    ),
                  ],
                ),
              ),
              if (b.settings != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.backupRestoreSettings),
                  value: _settings,
                  onChanged: (v) => setState(() => _settings = v),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context)
                  .pop(_RestoreChoice(replace: _replace, settings: _settings)),
          child: Text(l.backupRestoreAction),
        ),
      ],
    );
  }
}
