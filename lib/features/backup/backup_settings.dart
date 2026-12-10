import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/platform/save_file.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../lock/app_lock.dart';
import '../import/import_flow.dart';
import '../import/host_export.dart';
import '../files/downloads.dart' show formatBytes;
import '../server/periscope_server.dart';
import 'backup.dart';
import 'sync_merge.dart';
import 'sync_service.dart';
import 'host_mirror.dart';
import 'mirror_history.dart';
import 'recovery_key.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/dialog_motion.dart';

/// Restores from a backup file: picks it, asks for its password, shows what
/// it holds and brings it in. For places other than Settings (the Hosts
/// screen's first-run Import).
Future<void> restoreFromBackup(BuildContext context) =>
    const BackupSettings()._restore(context);

/// Turns automatic sync on (asking for the sync passphrase first, with what
/// to include) or off.
Future<void> turnServerSync(BuildContext context, bool on) async {
  final scope = AppScope.of(context);
  final l = context.l10n;
  if (!on) {
    await scope.settings.setSyncAuto(false);
    return;
  }
  final remembered = await scope.vault.secret(_syncSecret);
  if (!context.mounted) return;
  final choice = await showPsDialog<_BackupChoice>(
    context: context,
    builder: (_) => _BackupDialog(
      title: l.syncAuto,
      passwordLabel: l.syncPassphrase,
      saveLabel: l.syncTurnOn,
      initialPassword: remembered,
      initialSecrets: scope.settings.syncSecrets,
      initialSettings: false,
      showSettings: false,
      canGenerate: remembered == null || remembered.isEmpty,
    ),
  );
  if (choice == null) return;
  await scope.vault.setSecret(_syncSecret, choice.password);
  await scope.settings.setSyncSecrets(choice.secrets);
  await scope.settings.setSyncAuto(true);
}

/// Right after signing in: when the server keeps connections and this device
/// has none and isn't syncing, offers to bring them in.
Future<void> offerServerRestore(BuildContext context) async {
  final scope = AppScope.of(context);
  final server = scope.server;
  if (server == null ||
      scope.settings.syncAuto ||
      scope.hosts.hosts.isNotEmpty) {
    return;
  }
  final SyncStatus? status;
  try {
    status = await server.syncStatus();
  } on Object {
    return;
  }
  final latest = status?.latest;
  if (latest == null || !context.mounted) return;
  final l = context.l10n;
  final yes = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(PsIcons.cloudArrowDown),
      title: DialogTitle(l.syncOfferTitle),
      content: Text(
        l.syncOfferBody(
          latest.device,
          DateFormat.yMMMd().add_jm().format(latest.at),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.syncOfferNo),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.syncOfferYes),
        ),
      ],
    ),
  );
  if (yes == true && context.mounted) await turnServerSync(context, true);
}

/// Whether Account offers to show this device's hosts in the web console:
/// signed in to a server that has the web terminal and desktops on, with
/// hosts the web console could open, and not answered yet (either answer
/// is kept: it isn't offered again).
Future<bool> webHostsOffered(AppScope scope) async {
  final server = scope.server;
  if (server == null ||
      !server.signedIn ||
      server.needsSignIn ||
      scope.settings.syncWeb ||
      scope.settings.webHostsAsked ||
      !scope.hosts.hosts.any(MirrorHost.mirrors)) {
    return false;
  }
  try {
    final r = await server.api('GET', '/hosts') as Map;
    return r['enabled'] == true;
  } on Object {
    return false;
  }
}

/// The answer to [webHostsOffered]: kept, and yes shows them there now.
Future<void> answerWebHosts(AppScope scope, {required bool yes}) async {
  await scope.settings.setWebHostsAsked(true);
  if (yes) {
    await scope.settings.setSyncWeb(true);
    unawaited(scope.sync?.syncNow());
  }
}

/// "Show Your Hosts in the Web Console?", as a card at the top of Account
/// (not a dialog in the way): Show My Hosts, or Not Now, which puts it
/// away for good. Nothing while it isn't offered.
class WebHostsOffer extends StatefulWidget {
  const WebHostsOffer({super.key});

  @override
  State<WebHostsOffer> createState() => _WebHostsOfferState();
}

class _WebHostsOfferState extends State<WebHostsOffer> {
  bool _shown = false;
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    final scope = AppScope.of(context);
    unawaited(
      webHostsOffered(scope).then((yes) {
        if (mounted && yes) setState(() => _shown = true);
      }),
    );
  }

  Future<void> _answer(bool yes) async {
    final scope = AppScope.of(context);
    setState(() => _shown = false);
    await answerWebHosts(scope, yes: yes);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Tk.quick,
      curve: Tk.ease,
      alignment: Alignment.topCenter,
      child: !_shown
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: Tk.s5),
              child: Container(
                padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s4, Tk.s2, Tk.s3),
                decoration: BoxDecoration(
                  color: c.accentMuted,
                  borderRadius: BorderRadius.circular(Tk.radius),
                  border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(PsIcons.browser, size: 22, color: c.accent),
                    ),
                    const SizedBox(width: Tk.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Semantics(
                            header: true,
                            child: Text(
                              l.syncWebOfferTitle,
                              style: TypeRoles.name.style(c.textPrimary),
                            ),
                          ),
                          const SizedBox(height: Tk.s1),
                          Padding(
                            padding: const EdgeInsets.only(right: Tk.s2),
                            child: Text(
                              l.syncWebOfferBody,
                              style: TypeRoles.meta.style(c.textSecondary),
                            ),
                          ),
                          const SizedBox(height: Tk.s2),
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: Tk.s2,
                            children: <Widget>[
                              TextButton(
                                onPressed: () => unawaited(_answer(false)),
                                child: Text(l.syncWebOfferNo),
                              ),
                              FilledButton(
                                onPressed: () => unawaited(_answer(true)),
                                child: Text(l.syncWebOfferYes),
                              ),
                            ],
                          ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Where the sync passphrase is kept on this device.
const _syncSecret = 'sync.passphrase';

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
              icon: PsIcons.trayArrowDown,
              title: l.importFiles,
              subtitle: l.importFilesBody,
              onTap: () => importFromFiles(context),
            ),
            if (remmina)
              SettingsLink(
                icon: PsIcons.trayArrowDown,
                title: l.importRemmina,
                subtitle: l.importRemminaBody,
                onTap: () => importFromRemmina(context),
              ),
            if (sshConfig)
              SettingsLink(
                icon: PsIcons.trayArrowDown,
                title: l.importSshConfig,
                subtitle: l.importSshConfigBody,
                onTap: () => importFromSshConfig(context),
              ),
            SettingsLink(
              icon: PsIcons.trayArrowUp,
              title: l.exportHosts,
              subtitle: l.exportHostsSubtitle,
              onTap: () => exportHostsToFile(context),
            ),
          ],
        ),
        SettingsGroup(
          footer: l.backupFooter,
          children: <Widget>[
            SettingsLink(
              icon: PsIcons.archive,
              title: l.backupCreate,
              subtitle: l.backupCreateBody,
              onTap: () => _backUp(context),
            ),
            SettingsLink(
              icon: PsIcons.boxArrowUp,
              title: l.backupRestore,
              subtitle: l.backupRestoreBody,
              onTap: () => _restore(context),
            ),
          ],
        ),
      ],
    );
  }

  /// "Sync": keeping connections on the server and in step between devices
  /// (shown in Settings > Account).
  SettingsGroup serverSyncGroup(BuildContext context, PeriscopeServer server) {
    final l = context.l10n;
    final scope = AppScope.of(context);
    final sync = scope.sync;
    return SettingsGroup(
      title: l.syncTitle,
      footer: l.syncFooter,
      children: <Widget>[
        if (sync != null)
          ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[sync, scope.settings]),
            builder: (context, _) => SettingsSwitch(
              icon: PsIcons.arrowsClockwise,
              title: l.syncAuto,
              subtitle: sync.busy
                  ? l.syncStatusBusy
                  : sync.error != null
                  ? l.syncStatusFailed(sync.error!)
                  : sync.lastSynced != null
                  ? l.syncStatusAt(DateFormat.jm().format(sync.lastSynced!))
                  : l.syncAutoBody,
              value: scope.settings.syncAuto,
              onChanged: (on) => unawaited(_serverAuto(context, on)),
            ),
          ),
        if (sync != null)
          ListenableBuilder(
            listenable: scope.settings,
            builder: (context, _) => SettingsSwitch(
              icon: PsIcons.faders,
              title: l.syncAppSettings,
              subtitle: l.syncAppSettingsBody,
              value: scope.settings.syncAppSettings,
              onChanged: (on) async {
                await scope.settings.setSyncAppSettings(on);
                if (on) unawaited(sync.syncNow());
              },
            ),
          ),
        if (sync != null)
          ListenableBuilder(
            listenable: scope.settings,
            builder: (context, _) => SettingsSwitch(
              icon: PsIcons.browser,
              title: l.syncWeb,
              subtitle: l.syncWebBody,
              value: scope.settings.syncWeb,
              onChanged: (on) async {
                await scope.settings.setSyncWeb(on);
                if (on) {
                  unawaited(sync.syncNow());
                } else {
                  // The web console stops saying its hosts are this app's.
                  unawaited(scope.server?.stopHostSync());
                }
              },
            ),
          ),
        if (sync != null)
          ListenableBuilder(
            listenable: sync,
            builder: (context, _) => sync.conflicts.isEmpty
                ? const SizedBox.shrink()
                : SettingsLink(
                    icon: PsIcons.gitMerge,
                    title: l.syncConflicts(sync.conflicts.length),
                    subtitle: l.syncConflictsBody,
                    onTap: () => showPsDialog<void>(
                      context: context,
                      builder: (_) => _ConflictsDialog(sync),
                    ),
                  ),
          ),
        if (sync != null)
          ListenableBuilder(
            listenable: scope.settings,
            builder: (context, _) => scope.settings.syncWeb
                ? SettingsLink(
                    icon: PsIcons.gitDiff,
                    title: l.mhLink,
                    subtitle: l.mhLinkBody,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MirrorHistoryScreen(sync: sync),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        if (sync != null)
          ListenableBuilder(
            listenable: sync,
            builder: (context, _) => sync.held.isEmpty
                ? const SizedBox.shrink()
                : SettingsLink(
                    icon: PsIcons.warning,
                    title: l.syncHeld(sync.held.length),
                    subtitle: l.syncHeldBody(sync.held.join(', ')),
                  ),
          ),
        if (sync != null)
          SettingsLink(
            icon: PsIcons.keyhole,
            title: l.syncChangePassphrase,
            subtitle: l.syncChangePassphraseBody,
            onTap: () => _changePassphrase(context),
          ),
        if (sync != null)
          SettingsLink(
            icon: PsIcons.keyhole,
            title: l.syncKeyLink,
            subtitle: l.syncKeyLinkBody,
            onTap: () => showPsDialog<void>(
              context: context,
              builder: (_) => const _SyncKeyDialog(),
            ),
          ),
        SettingsLink(
          icon: PsIcons.cloudArrowUp,
          title: l.syncBackUp,
          subtitle: l.syncBackUpBody,
          onTap: () => _serverBackUp(context, server),
        ),
        SettingsLink(
          icon: PsIcons.cloudArrowDown,
          title: l.syncRestore,
          subtitle: l.syncRestoreBody,
          onTap: () => _serverRestore(context, server),
        ),
        SettingsLink(
          icon: PsIcons.trash,
          title: l.syncDelete,
          subtitle: l.syncDeleteBody,
          onTap: () => _serverDelete(context, server),
        ),
      ],
    );
  }

  Future<void> _backUp(BuildContext context) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final choice = await showPsDialog<_BackupChoice>(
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
      messenger.toast(l.backupFailed, error: true);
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
      messenger.toast(l.backupSaved(saved));
    } catch (_) {
      messenger.toast(l.backupFailed, error: true);
    }
  }

  /// This device's name in the server's list of versions.
  String get _deviceName => 'Periscope on ${Platform.operatingSystem}';

  /// Encrypts the connections under the sync passphrase and keeps them on the
  /// server as the next version. With automatic sync on, that is a sync pass
  /// (merged, never replacing what other devices sent). The passphrase is the
  /// one the server's copy is under: a different one is never taken silently
  /// (Change Sync Passphrase does that, telling the other devices).
  Future<void> _serverBackUp(
    BuildContext context,
    PeriscopeServer server,
  ) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final sync = scope.sync;
    if (sync != null && scope.settings.syncAuto) {
      await sync.syncNow();
      final why = sync.error;
      messenger.toast(why != null
                ? l.syncStatusFailed(why)
                : l.syncBackedUp(scope.settings.syncVersion), error: why != null);
      return;
    }
    final remembered = await scope.vault.secret(_syncSecret);
    final SyncStatus? status;
    try {
      status = await server.syncStatus();
    } on ServerException catch (e) {
      messenger.toast(e.message, error: true);
      return;
    }
    if (status == null) {
      messenger.toast(l.syncOff);
      return;
    }
    if (!context.mounted) return;
    final known = remembered != null && remembered.isNotEmpty;
    final choice = await showPsDialog<_BackupChoice>(
      context: context,
      builder: (_) => _BackupDialog(
        title: l.syncBackUp,
        passwordLabel: l.syncPassphrase,
        saveLabel: l.syncBackUpNow,
        initialPassword: remembered,
        initialSecrets: scope.settings.syncSecrets,
        initialSettings: scope.settings.syncSettings,
        canGenerate: !known && status!.latest == null,
        passwordLocked: known,
      ),
    );
    if (choice == null || !context.mounted) return;
    // What's there now, opened with the passphrase: one that doesn't open it
    // would leave the other devices unable to.
    Backup? there;
    final latest = status.latest;
    if (latest != null) {
      try {
        there = await codec.decode(
          await server.syncPull(latest.version),
          choice.password,
        );
      } on BackupException catch (e) {
        if (!context.mounted) return;
        if (e.problem == BackupProblem.wrongPassword) {
          await _explain(context, l.syncBackUp, l.syncBackUpNotOpened);
        } else {
          messenger.toast(l.syncDamaged, error: true);
        }
        return;
      } on ServerException catch (e) {
        messenger.toast(e.message, error: true);
        return;
      }
      if (!context.mounted) return;
    }
    final removedHere = scope.hosts.removedIds.keys.toSet();
    final sealed = await _withProgress(context, l.backupWorking, () async {
      final mine = await collectBackup(
        hosts: scope.hosts,
        keys: scope.keys,
        vault: scope.vault,
        settings: scope.settings,
        includeSecrets: choice.secrets,
        includeSettings: choice.settings,
        snippets: scope.snippets,
      );
      // Passwords and keys (or settings) left out here stay as the server
      // has them, for the devices that sync them, and so do its marks of
      // hosts deleted on purpose, with this device's own deletes added.
      return codec.encode(
        carryThrough(
          mine,
          there ?? Backup(created: mine.created, hosts: const []),
          withSecrets: choice.secrets || there == null,
          withSettings: choice.settings || there == null,
          removedHere: removedHere,
        ),
        choice.password,
      );
    });
    if (sealed == null || !context.mounted) {
      messenger.toast(l.backupFailed, error: true);
      return;
    }
    var base = latest?.version ?? 0;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final version = await server.syncPush(
          sealed,
          base: base,
          device: _deviceName,
          mark: status.mark,
          epoch: status.epoch,
        );
        await scope.settings.setSyncSecrets(choice.secrets);
        await scope.settings.setSyncSettings(choice.settings);
        await scope.vault.setSecret(_syncSecret, choice.password);
        await sync?.rememberPushed(sealed, version, status);
        await scope.hosts.forgetRemoved(removedHere);
        if (sync == null) await scope.settings.setSyncVersion(version);
        messenger.toast(l.syncBackedUp(version));
        return;
      } on SyncConflict catch (c) {
        if (!context.mounted) return;
        final latest = c.status.latest;
        final overwrite = await showPsDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: DialogTitle(l.syncConflictTitle),
            content: Text(
              l.syncConflictBody(
                latest?.device ?? '',
                latest == null
                    ? ''
                    : DateFormat.yMMMd().add_jm().format(latest.at),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l.commonCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(l.syncOverwrite),
              ),
            ],
          ),
        );
        if (overwrite != true) return;
        // Made from what's there now, which this replaces (it stays among
        // the kept versions).
        base = latest?.version ?? 0;
      } on SyncDeletedElsewhere {
        messenger.toast(l.syncDeletedElsewhere);
        return;
      } on ServerException catch (e) {
        messenger.toast(e.message, error: true);
        return;
      }
    }
  }

  /// A new sync passphrase for what the server keeps (and this device).
  Future<void> _changePassphrase(BuildContext context) async {
    final scope = AppScope.of(context);
    final sync = scope.sync;
    if (sync == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final remembered = await scope.vault.secret(_syncSecret);
    if (!context.mounted) return;
    final pair = await showPsDialog<(String, String)>(
      context: context,
      builder: (_) => _ChangePassphraseDialog(current: remembered),
    );
    if (pair == null || !context.mounted) return;
    final failed = await _withProgress<Object?>(
      context,
      l.backupWorking,
      () async {
        try {
          await sync.changePassphrase(pair.$1, pair.$2);
          return null;
        } on BackupException catch (e) {
          return e.problem == BackupProblem.wrongPassword
              ? l.syncCurrentWrong
              : l.syncDamaged;
        } on SyncDeletedElsewhere {
          return l.syncDeletedElsewhere;
        } on ServerException catch (e) {
          return e.message;
        }
      },
    );
    messenger.toast(failed == null ? l.syncPassphraseChangedHere : '$failed', error: failed != null);
  }

  Future<void> _serverAuto(BuildContext context, bool on) =>
      turnServerSync(context, on);

  /// Brings a version kept on the server into the app.
  Future<void> _serverRestore(
    BuildContext context,
    PeriscopeServer server,
  ) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final SyncStatus? status;
    try {
      status = await server.syncStatus();
    } on ServerException catch (e) {
      messenger.toast(e.message, error: true);
      return;
    }
    if (!context.mounted) return;
    if (status == null || status.versions.isEmpty) {
      await _explain(context, l.syncNothingTitle, l.syncNothingBody);
      return;
    }
    final version = await showPsDialog<SyncVersion>(
      context: context,
      builder: (_) => _VersionsDialog(status!.versions),
    );
    if (version == null || !context.mounted) return;
    final Uint8List data;
    try {
      data = await server.syncPull(version.version);
    } on ServerException catch (e) {
      messenger.toast(e.message, error: true);
      return;
    }
    if (!context.mounted) return;
    if (codec.isTooNew(data)) {
      await _explain(context, l.syncRestore, l.backupTooNew);
      return;
    }
    final remembered = await scope.vault.secret(_syncSecret);
    if (!context.mounted) return;
    final backup = await showPsDialog<Backup>(
      context: context,
      builder: (_) => _PasswordDialog(
        codec: codec,
        data: data,
        label: l.syncPassphrase,
        initial: remembered,
      ),
    );
    if (backup == null || !context.mounted) return;
    final plan = await showPsDialog<_RestoreChoice>(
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
      await scope.settings.setSyncVersion(version.version);
      return true;
    });
    messenger.toast(done == true ? l.backupRestored(backup.hosts.length) : l.backupFailed, error: done != true);
  }

  Future<void> _serverDelete(
    BuildContext context,
    PeriscopeServer server,
  ) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final sure = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(l.syncDelete),
        content: Text(l.syncDeleteSure),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.commonDelete),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      final mark = await server.syncDelete();
      // This device stops too (it would only put it all back), and holds the
      // new mark, so only the other devices read it as deleted elsewhere.
      await scope.settings.setSyncAuto(false);
      await scope.sync?.forgetBase();
      await scope.settings.setSyncVersion(0);
      await scope.settings.setSyncMark(mark);
      await scope.vault.setSecret(_syncSecret, null);
      messenger.toast(l.syncDeleted);
    } on ServerException catch (e) {
      messenger.toast(e.message, error: true);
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
    if (codec.isTooNew(data)) {
      await _explain(context, l.backupRestore, l.backupTooNew);
      return;
    }
    final backup = await showPsDialog<Backup>(
      context: context,
      builder: (_) => _PasswordDialog(codec: codec, data: data),
    );
    if (backup == null || !context.mounted) return;
    final plan = await showPsDialog<_RestoreChoice>(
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
    messenger.toast(done == true ? l.backupRestored(backup.hosts.length) : l.backupFailed, error: done != true);
  }

  Future<void> _explain(BuildContext context, String title, String body) =>
      showPsDialog<void>(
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
    showPsDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: <Widget>[
              const SizedBox.square(
                dimension: 24,
                child: PsSpinner(strokeWidth: 2.5),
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
  const _BackupDialog({
    this.title,
    this.passwordLabel,
    this.saveLabel,
    this.initialPassword,
    this.initialSecrets = true,
    this.initialSettings = true,
    this.showSettings = true,
    this.canGenerate = false,
    this.passwordLocked = false,
  });

  /// Offers to make a strong passphrase (a sync one that isn't set yet).
  final bool canGenerate;

  /// The passphrase is this device's sync one, not asked for again (it is
  /// changed with Change Sync Passphrase, which tells the other devices).
  final bool passwordLocked;

  /// Whether to offer including the app's settings (a sync keeps to hosts).
  final bool showSettings;

  /// Left out: the file backup's own words.
  final String? title;
  final String? passwordLabel;
  final String? saveLabel;
  final String? initialPassword;
  final bool initialSecrets;
  final bool initialSettings;

  @override
  State<_BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<_BackupDialog> {
  late final _password = TextEditingController(text: widget.initialPassword);
  late final _confirm = TextEditingController(text: widget.initialPassword);
  String? _generated;
  late bool _secrets = widget.initialSecrets;
  late bool _settings = widget.initialSettings;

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
      widget.passwordLocked ||
      (_password.text.length >= _minLength && _password.text == _confirm.text);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final mismatch =
        _confirm.text.isNotEmpty && _password.text != _confirm.text;
    return AlertDialog(
      icon: const Icon(PsIcons.archive),
      title: DialogTitle(widget.title ?? l.backupCreate),
      content: DialogWidth(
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
              if (widget.showSettings)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.backupIncludeSettings),
                  value: _settings,
                  onChanged: (v) => setState(() => _settings = v),
                ),
              const SizedBox(height: Tk.s3),
              if (widget.passwordLocked)
                Text(
                  l.syncBackUpUsesPassphrase,
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                PasswordField(
                  controller: _password,
                  labelText: widget.passwordLabel ?? l.backupPassword,
                  helperText: l.backupPasswordHelp(_minLength),
                  autofocus: true,
                ),
              if (widget.canGenerate && !widget.passwordLocked) ...<Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      final key = generateRecoveryKey();
                      setState(() {
                        _generated = key;
                        _password.text = key;
                        _confirm.text = key;
                      });
                    },
                    icon: const Icon(PsIcons.sparkle, size: 18),
                    label: Text(l.syncGenerate),
                  ),
                ),
                if (_generated != null &&
                    _generated == _password.text) ...<Widget>[
                  SelectableText(
                    _generated!,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontFamily: monoFont, letterSpacing: 1),
                  ),
                  const SizedBox(height: Tk.s1),
                  Text(
                    l.syncGeneratedNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
              if (!widget.passwordLocked) ...<Widget>[
                const SizedBox(height: Tk.s3),
                PasswordField(
                  controller: _confirm,
                  labelText: l.backupPasswordConfirm,
                  helperText: mismatch ? l.backupPasswordMismatch : null,
                  onSubmitted: (_) => _submit(),
                ),
              ],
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
          child: Text(widget.saveLabel ?? l.backupSave),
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

/// Asks for the sync passphrase in use and a new one (or makes one).
class _ChangePassphraseDialog extends StatefulWidget {
  const _ChangePassphraseDialog({this.current});
  final String? current;

  @override
  State<_ChangePassphraseDialog> createState() =>
      _ChangePassphraseDialogState();
}

class _ChangePassphraseDialogState extends State<_ChangePassphraseDialog> {
  late final _current = TextEditingController(text: widget.current);
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _generated;

  static const _minLength = 8;

  @override
  void initState() {
    super.initState();
    for (final c in <TextEditingController>[_current, _next, _confirm]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready =>
      _current.text.isNotEmpty &&
      _next.text.length >= _minLength &&
      _next.text == _confirm.text &&
      _next.text != _current.text;

  void _submit() {
    if (!_ready) return;
    Navigator.of(context).pop((_current.text, _next.text));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final mismatch = _confirm.text.isNotEmpty && _next.text != _confirm.text;
    return AlertDialog(
      icon: const Icon(PsIcons.keyhole),
      title: DialogTitle(l.syncChangePassphrase),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.syncChangePassphraseBody),
              const SizedBox(height: Tk.s3),
              PasswordField(
                controller: _current,
                labelText: l.syncCurrentPassphrase,
              ),
              const SizedBox(height: Tk.s3),
              PasswordField(
                controller: _next,
                labelText: l.syncNewPassphrase,
                helperText: l.backupPasswordHelp(_minLength),
                autofocus: true,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    final key = generateRecoveryKey();
                    setState(() {
                      _generated = key;
                      _next.text = key;
                      _confirm.text = key;
                    });
                  },
                  icon: const Icon(PsIcons.sparkle, size: 18),
                  label: Text(l.syncGenerate),
                ),
              ),
              if (_generated != null && _generated == _next.text) ...<Widget>[
                SelectableText(
                  _generated!,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFamily: monoFont,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: Tk.s1),
                Text(
                  l.syncGeneratedNote,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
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
          child: Text(l.syncChangePassphrase),
        ),
      ],
    );
  }
}

/// The sync passphrase this device holds, to keep a copy somewhere safe or
/// type on another device.
class _SyncKeyDialog extends StatefulWidget {
  const _SyncKeyDialog();

  @override
  State<_SyncKeyDialog> createState() => _SyncKeyDialogState();
}

class _SyncKeyDialogState extends State<_SyncKeyDialog> {
  String? _key;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    unawaited(
      AppScope.of(context).vault.secret(_syncSecret).then((v) {
        if (mounted) setState(() => _key = (v == null || v.isEmpty) ? '' : v);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final key = _key;
    return AlertDialog(
      icon: const Icon(PsIcons.keyhole),
      title: Text(l.syncKeyTitle),
      content: DialogWidth(
        child: key == null
            ? const SizedBox(height: 48)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (key.isEmpty)
                    Text(l.syncKeyNone)
                  else ...<Widget>[
                    Text(l.syncKeyBody),
                    const SizedBox(height: Tk.s3),
                    SelectableText(
                      key,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontFamily: monoFont, letterSpacing: 1),
                    ),
                  ],
                ],
              ),
      ),
      actions: <Widget>[
        if (key != null && key.isNotEmpty) ...<Widget>[
          TextButton(
            onPressed: () async {
              final saved = await saveFileAs(
                Uint8List.fromList(utf8.encode('$key\n')),
                'periscope-sync-passphrase.txt',
                mime: 'text/plain',
                typeLabel: l.syncKeyFileType,
                extension: 'txt',
              );
              if (saved != null && context.mounted) {
                ScaffoldMessenger.of(context)
                    .toast(l.bkSaved(saved));
              }
            },
            child: Text(l.syncKeySave),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: key));
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .toast(l.syncKeyCopied);
              }
            },
            child: Text(l.syncKeyCopy),
          ),
        ],
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonClose),
        ),
      ],
    );
  }
}

/// Asks for a backup's password and opens it; pops with the backup.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.codec,
    required this.data,
    this.label,
    this.initial,
  });

  final BackupCodec codec;
  final Uint8List data;

  /// Left out: "Backup Password".
  final String? label;

  /// A passphrase remembered on this device, tried first.
  final String? initial;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  late final _password = TextEditingController(text: widget.initial);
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
      icon: const Icon(PsIcons.boxArrowUp),
      title: DialogTitle(l.backupOpenTitle),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.backupOpenBody),
            const SizedBox(height: Tk.s4),
            PasswordField(
              controller: _password,
              labelText: widget.label ?? l.backupPassword,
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
                  child: PsSpinner(strokeWidth: 2),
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
      icon: const Icon(PsIcons.boxArrowUp),
      title: DialogTitle(l.backupRestore),
      content: DialogWidth(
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
                        PsIcons.check,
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

/// Which kept version to restore: the newest, or an earlier one.
class _VersionsDialog extends StatefulWidget {
  const _VersionsDialog(this.versions);
  final List<SyncVersion> versions;

  @override
  State<_VersionsDialog> createState() => _VersionsDialogState();
}

class _VersionsDialogState extends State<_VersionsDialog> {
  late int _picked = widget.versions.first.version;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final when = DateFormat.yMMMd().add_jm();
    return AlertDialog(
      icon: const Icon(PsIcons.cloudArrowDown),
      title: DialogTitle(l.syncRestore),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: RadioGroup<int>(
            groupValue: _picked,
            onChanged: (v) => setState(() => _picked = v ?? _picked),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final v in widget.versions)
                  RadioListTile<int>(
                    value: v.version,
                    title: Text(when.format(v.at)),
                    subtitle: Text(
                      // Powers of 1024, as every size (and the web's).
                      '${v.device} · ${formatBytes(v.size)}'
                      '${v == widget.versions.first ? ' · ${l.syncNewest}' : ''}',
                    ),
                  ),
              ],
            ),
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
                  .pop(widget.versions.firstWhere((v) => v.version == _picked)),
          child: Text(l.commonContinue),
        ),
      ],
    );
  }
}

/// Hosts edited here and on the server since they last agreed: what differs,
/// and a choice for each.
class _ConflictsDialog extends StatelessWidget {
  const _ConflictsDialog(this.sync);
  final SyncService sync;

  /// The fields that differ, as "name: this device's value vs the server's".
  static List<(String, String, String)> _differences(HostConflict c) {
    final a = c.local.toJson();
    final b = c.remote.toJson();
    const skip = <String>{'lastConnected'};
    return <(String, String, String)>[
      for (final k in <String>{...a.keys, ...b.keys})
        if (!skip.contains(k) && '${a[k]}' != '${b[k]}')
          (k, '${a[k] ?? '–'}', '${b[k] ?? '–'}'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final list = sync.conflicts.toList();
        return AlertDialog(
          icon: const Icon(PsIcons.gitMerge),
          title: Text(l.syncConflictsTitle),
          content: DialogWidth(
            child: list.isEmpty
                ? Text(l.syncConflictsNone)
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(l.syncConflictsIntro),
                        for (final c in list) ...<Widget>[
                          const Divider(height: Tk.s5),
                          Text(
                            c.remote.label,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: Tk.s2),
                          for (final (field, mine, theirs) in _differences(c))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '$field: ${l.syncConflictThis} “$mine”  ·  ${l.syncConflictServer} “$theirs”',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          const SizedBox(height: Tk.s2),
                          Wrap(
                            spacing: Tk.s2,
                            children: <Widget>[
                              FilledButton.tonal(
                                onPressed: () =>
                                    unawaited(sync.resolve(c, keepMine: true)),
                                child: Text(l.syncKeepMine),
                              ),
                              OutlinedButton(
                                onPressed: () => unawaited(sync.resolve(c)),
                                child: Text(l.syncKeepServer),
                              ),
                              TextButton(
                                onPressed: () =>
                                    unawaited(sync.resolve(c, keepBoth: true)),
                                child: Text(l.syncKeepBoth),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.commonClose),
            ),
          ],
        );
      },
    );
  }
}
