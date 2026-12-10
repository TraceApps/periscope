import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../core/platform/save_file.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import '../periscope_server.dart';
import 'manage_common.dart';
import '../strength_meter.dart';
import '../../backup/recovery_key.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';
import '../../lock/app_lock.dart' show leavingBriefly;
import '../../../core/theme/theme.dart' show monoFont;
import '../../../core/widgets/loading_bar.dart';
import '../../../core/widgets/dialog_motion.dart';

/// The server's backups, as the web console's Settings > Backups has them: a
/// schedule, the last few kept (download, restore, delete), a backup now, and
/// a restore from a file. Admins only.

/// The shortest passphrase a downloaded backup may be locked with (the server
/// and the web console ask for the same).
const bkMinPassphrase = 12;

class BackupsScreen extends StatefulWidget {
  const BackupsScreen({this.embedded = false, super.key});

  /// Under Server's tabs (a wide page): the content alone, with no bar of
  /// its own.
  final bool embedded;

  @override
  State<BackupsScreen> createState() => _BackupsScreenState();
}

class _BackupsScreenState extends State<BackupsScreen>
    with ServerLoader<BackupsScreen, Map<String, Object?>> {
  PeriscopeServer get _server => AppScope.of(context).server!;
  bool _busy = false;

  /// What's shown while the server restores and restarts.
  String? _phase;

  @override
  Future<Map<String, Object?>> fetch() async =>
      ((await _server.api('GET', '/backups')) as Map).cast<String, Object?>();

  List<Map<String, Object?>> get _backups => <Map<String, Object?>>[
    for (final b in (data!['backups'] as List? ?? const <Object?>[]))
      (b as Map).cast<String, Object?>(),
  ];

  Future<void> _save({String? schedule, String? time, int? keep}) async {
    final ok = await attempt(
      context,
      () => _server.api(
        'PUT',
        '/backups/schedule',
        body: <String, Object?>{
          'schedule': ?schedule,
          'time': ?time,
          'retention': ?keep,
        },
      ),
    );
    if (ok) await reload();
  }

  Future<void> _pickTime() async {
    final parts = '${data!['time']}'.split(':');
    final at = await showTimePicker(
      context: context,
      helpText: context.l10n.bkTime('${data!['zone'] ?? 'UTC'}'),
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 3,
        minute: int.tryParse(parts.last) ?? 0,
      ),
    );
    if (at == null) return;
    final t =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    await _save(time: t);
  }

  Future<void> _pickKeep() async {
    final l = context.l10n;
    final answer = await askText(
      context,
      title: l.bkKeep,
      label: l.bkKeepAsk,
      initial: '${data!['retention']}',
      keyboard: TextInputType.number,
    );
    final n = int.tryParse(answer ?? '');
    if (n == null) return;
    await _save(keep: n.clamp(1, 99));
  }

  Future<void> _now() async {
    final l = context.l10n;
    setState(() => _busy = true);
    await attempt(
      context,
      () => _server.api('POST', '/backups', body: const <String, Object?>{}),
      done: l.bkNowDone,
    );
    await reload();
    if (mounted) setState(() => _busy = false);
  }

  /// Download: as it is, or locked with a passphrase on the way (asked for
  /// first, twice, at least [bkMinPassphrase] characters, with a strength
  /// meter and Generate; empty downloads it as it is). Null when canceled.
  Future<String?> _askLock() {
    final l = context.l10n;
    final pass = TextEditingController();
    final again = TextEditingController();
    String? generated;
    return showPsDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) {
          final mismatch = pass.text.isNotEmpty && again.text.isNotEmpty && pass.text != again.text;
          final short = pass.text.isNotEmpty && pass.text.characters.length < bkMinPassphrase;
          final ready = pass.text.isEmpty || (!short && pass.text == again.text);
          return AlertDialog(
            title: DialogTitle(l.bkDownloadTitle),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(l.bkDownloadBody),
                  const SizedBox(height: 12),
                  LabeledField(label: l.bkPassphraseOptional, child: TextField(
                    controller: pass,
                    obscureText: generated == null || generated != pass.text,
                    autofocus: true,
                    decoration: InputDecoration(
                      helperText: pass.text.isEmpty ? null : l.bkPassphraseShort(bkMinPassphrase),
                      helperMaxLines: 3,
                    ),
                    onChanged: (_) => setInner(() {}),
                  )),
                  if (pass.text.isNotEmpty)
                    StrengthMeter(
                      password: pass,
                      judge: (pw) => _server.passwordStrength(_server.url ?? '', pw, asMe: true),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setInner(() {
                        generated = generateRecoveryKey();
                        pass.text = generated!;
                        again.text = generated!;
                      }),
                      icon: const Icon(PsIcons.sparkle, size: 18),
                      label: Text(l.syncGenerate),
                    ),
                  ),
                  if (generated != null && generated == pass.text) ...<Widget>[
                    SelectableText(generated!, style: const TextStyle(fontFamily: monoFont, letterSpacing: 1)),
                    const SizedBox(height: 4),
                    Text(l.bkGeneratedNote, style: Theme.of(ctx).textTheme.bodySmall),
                  ],
                  if (pass.text.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    LabeledField(label: l.bkPassphraseAgain, child: TextField(
                      controller: again,
                      obscureText: true,
                      decoration: InputDecoration(
                        errorText: mismatch ? l.bkPassphraseMismatch : null,
                      ),
                      onChanged: (_) => setInner(() {}),
                    )),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.commonCancel)),
              FilledButton(
                onPressed: ready ? () => Navigator.pop(ctx, pass.text) : null,
                child: Text(l.bkDownload),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _download(Map<String, Object?> b) async {
    final l = context.l10n;
    final pass = await _askLock();
    if (pass == null || !mounted) return;
    String? saved;
    await attempt(context, () async {
      final bytes = await _server.apiBytes(
        '/backups/${b['name']}/download',
        body: pass.isEmpty ? null : <String, Object?>{'passphrase': pass},
      );
      saved = await saveFileAs(
        Uint8List.fromList(bytes),
        pass.isEmpty ? '${b['name']}' : '${b['name']}.age',
        mime: pass.isEmpty ? 'application/gzip' : 'application/octet-stream',
        typeLabel: l.bkFileType,
        extension: pass.isEmpty ? 'gz' : 'age',
      );
    });
    if (!mounted || saved == null) return;
    ScaffoldMessenger.of(context)
        .toast(l.bkSaved(saved!));
  }

  Future<void> _delete(Map<String, Object?> b) async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.bkDeleteTitle,
      body: l.bkDeleteBody(whenText(context, (b['at'] as num?)?.toInt())),
      action: l.bkDelete,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('DELETE', '/backups/${b['name']}'),
    )) {
      await reload();
    }
  }

  /// After a restore the server restarts: waits until it answers again.
  Future<bool> _whenBack() async {
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    for (var i = 0; i < 90; i++) {
      try {
        await _server.api('GET', '/setup');
        return true;
      } on ServerException {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    return false;
  }

  /// [refused] handles a refusal itself (true) instead of it being said.
  Future<void> _finish(Future<void> Function() work, {bool Function(ServerException)? refused}) async {
    final l = context.l10n;
    setState(() => _phase = l.bkRestoring);
    try {
      await work();
      if (!mounted) return;
      setState(() => _phase = l.bkRestarting);
      final back = await _whenBack();
      if (!mounted) return;
      ScaffoldMessenger.of(context).toast(back ? l.bkRestored : l.bkNotBack);
      if (back) Navigator.of(context).pop();
    } on ServerException catch (e) {
      if (mounted && !(refused?.call(e) ?? false)) {
        ScaffoldMessenger.of(context)
            .toast(e.message, error: true);
      }
    }
    if (mounted) setState(() => _phase = null);
  }

  Future<void> _restore(Map<String, Object?> b) async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.bkRestoreTitle,
      body: l.bkRestoreBody(whenText(context, (b['at'] as num?)?.toInt())),
      action: l.bkRestore,
    )) {
      return;
    }
    await _finish(
      () async => _server.api(
        'POST',
        '/backups/${b['name']}/restore',
        body: const <String, Object?>{},
      ),
    );
  }

  Future<void> _fromFile() async {
    final l = context.l10n;
    final file = await leavingBriefly(() => openFile());
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    if (!await confirmAction(
      context,
      title: l.bkRestoreFileTitle,
      body: l.bkRestoreFileBody(file.name, formatBytes(bytes.length)),
      action: l.bkRestore,
    )) {
      return;
    }
    await _restoreFile(bytes);
  }

  /// Restores a file in hand; a locked one asks for its passphrase and is
  /// sent again with it.
  Future<void> _restoreFile(Uint8List bytes, [String? passphrase]) async {
    var locked = false;
    String? why;
    await _finish(
      () => _server.apiFile(
        'PUT',
        '/backups/upload-restore',
        bytes,
        headers: passphrase == null ? null : <String, String>{'x-backup-passphrase': base64Encode(utf8.encode(passphrase))},
      ),
      // Asked for, or asked again (saying why) when it didn't open it.
      refused: (e) {
        locked = e.status == 428;
        if (locked && passphrase != null) why = e.message;
        return locked;
      },
    );
    if (!locked || !mounted) return;
    final typed = await askBackupPassphrase(context, why: why);
    if (typed != null && typed.isNotEmpty && mounted) await _restoreFile(bytes, typed);
  }

  /// The scheduled [time] (in the server's time zone, [offset] seconds
  /// from UTC now) as this device's clock says it, or null when the two
  /// zones agree.
  String? _localTime(String time, int offset) {
    if (offset == DateTime.now().timeZoneOffset.inSeconds) return null;
    final parts = time.split(':');
    final now = DateTime.now().toUtc();
    final at = DateTime.utc(
      now.year,
      now.month,
      now.day,
      int.tryParse(parts.first) ?? 3,
      int.tryParse(parts.last) ?? 0,
    ).subtract(Duration(seconds: offset)).toLocal();
    return DateFormat.jm(Localizations.localeOf(context).toString()).format(at);
  }

  /// Copies elsewhere: makes the token (replacing any before it, after
  /// asking), and shows it this once with the command that fetches.
  Future<void> _makeToken({required bool again}) async {
    final l = context.l10n;
    if (again &&
        !await confirmAction(
          context,
          title: l.bkPullRemakeTitle,
          body: l.bkPullRemakeBody,
          action: l.bkPullRemake,
          danger: false,
        )) {
      return;
    }
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    Object? token;
    final ok = await attempt(context, () async {
      token = ((await _server.api('POST', '/backups/token', body: const <String, Object?>{})) as Map)['token'];
    });
    await reload();
    if (mounted) setState(() => _busy = false);
    if (!ok || !mounted) return;
    final command = 'curl -fsS -H "Authorization: Bearer $token" -o periscope-\$(date +\\%F).db.gz ${_server.url}/api/backups/pull';
    await showPsDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(l.bkPullMadeTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l.bkPullMadeBody),
            const SizedBox(height: 12),
            Text(l.bkPullCommand, style: Theme.of(ctx).textTheme.labelLarge),
            const SizedBox(height: 4),
            SelectableText(command, style: const TextStyle(fontFamily: 'monospace')),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => unawaited(copyText(ctx, command)), child: Text(l.manageCopy)),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(l.manageDone)),
        ],
      ),
    );
  }

  Future<void> _tokenOff() async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.bkPullOffTitle,
      body: l.bkPullOffBody,
      action: l.bkPullOff,
    )) {
      return;
    }
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    await attempt(context, () => _server.api('DELETE', '/backups/token'));
    await reload();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (widget.embedded) {
      return AdaptivePage(
        header: const SizedBox.shrink(),
        intro: Text(l.bkIntro),
        children: data == null
            ? <Widget>[
                FullWidth(
                  child: LoadState(
                    error: loadError,
                    padded: false,
                    onRetry: () => unawaited(reload()),
                  ),
                ),
              ]
            : _groups(l),
      );
    }
    // A page further in from Server: its back link above the title, as
    // every sub-page has it.
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(
          back: BackLink(
            label: l.manageServerSettings,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          title: l.manageBackups,
          intro: l.bkIntro,
        ),
        children: data == null
            ? <Widget>[
                FullWidth(
                  child: LoadState(
                    error: loadError,
                    padded: false,
                    onRetry: () => unawaited(reload()),
                  ),
                ),
              ]
            : _groups(l),
      ),
    );
  }

  List<Widget> _groups(AppLocalizations l) {
    final d = data!;
    final locked = d['locked'] == true;
    final schedule = '${d['schedule']}';
    final busy = _busy || _phase != null;
    final next = (d['next'] as num?)?.toInt();
    final zone = '${d['zone'] ?? 'UTC'}';
    final pull = (d['pull'] as Map?)?.cast<String, Object?>();
    return <Widget>[
      if (_phase != null)
        SettingsGroup(
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.boxArrowUp,
              title: _phase!,
              below: const PsLoadingBar(),
            ),
          ],
        ),
      SettingsGroup(
        title: l.bkSchedule,
        footer: locked
            ? l.bkLocked
            : schedule != 'off'
            ? _scheduleHint(l, d, schedule, next)
            : null,
        children: <Widget>[
          SettingsRow(
            icon: PsIcons.calendarDots,
            title: l.bkSchedule,
            below: PillChoice<String>(
              options: <PillOption<String>>[
                PillOption<String>('off', l.bkOff),
                PillOption<String>('daily', l.bkDaily),
                PillOption<String>('weekly', l.bkWeekly),
                PillOption<String>('monthly', l.bkMonthly),
              ],
              value: schedule,
              onChanged: locked
                  ? null
                  : (v) => unawaited(_save(schedule: v)),
            ),
          ),
          if (schedule != 'off') ...<Widget>[
            SettingsLink(
              icon: PsIcons.calendarDots,
              title: l.bkTime(zone),
              value: _at(l, d),
              onTap: locked ? null : () => unawaited(_pickTime()),
            ),
            SettingsLink(
              icon: PsIcons.listNumbers,
              title: l.bkKeep,
              subtitle: l.bkKeepHint,
              value: l.bkKeepValue('${d['retention']}'),
              onTap: locked ? null : () => unawaited(_pickKeep()),
            ),
          ],
        ],
      ),
      if (d['last_error'] != null)
        SettingsGroup(
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.warningCircle,
              iconColor: Theme.of(context).colorScheme.error,
              title: l.bkFailed('${d['last_error']}'),
            ),
          ],
        ),
      SettingsGroup(
        children: <Widget>[
          SettingsLink(
            icon: PsIcons.archive,
            title: l.bkNow,
            subtitle: l.bkNowBody,
            onTap: busy ? null : () => unawaited(_now()),
          ),
          SettingsLink(
            icon: PsIcons.boxArrowUp,
            title: l.bkFromFile,
            subtitle: l.bkFromFileBody,
            onTap: busy ? null : () => unawaited(_fromFile()),
          ),
        ],
      ),
      SettingsGroup(
        title: l.bkKept,
        // Where they are, as the web says it.
        footer: switch ('${d['folder'] ?? ''}') {
          '' => null,
          final f when f.startsWith('/data') => l.backupServerFolderInData(f),
          final f => l.backupServerFolder(f),
        },
        children: <Widget>[
          if (_backups.isEmpty)
            SettingsRow(icon: PsIcons.archive, title: l.bkNone)
          else
            for (final b in _backups)
              SettingsRow(
                icon: PsIcons.archive,
                title: whenText(context, (b['at'] as num?)?.toInt()),
                subtitle: <String>[
                  l.bkRowInfo(
                    _ago(context, (b['at'] as num?)?.toInt() ?? 0),
                    formatBytes((b['size'] as num?)?.toInt() ?? 0),
                  ),
                  ?switch (b['made']) {
                    'manual' => l.bkMadeManual,
                    'before_restore' => l.bkMadeRestore,
                    _ => null,
                  },
                ].join(', '),
                trailing: PopupMenuButton<String>(
                  popUpAnimationStyle: AnimationStyle.noAnimation,
                  icon: const Icon(PsIcons.dotsThreeVertical),
                  enabled: !busy,
                  onSelected: (v) => unawaited(switch (v) {
                    'download' => _download(b),
                    'restore' => _restore(b),
                    _ => _delete(b),
                  }),
                  itemBuilder: (_) => <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'download',
                      child: Text(l.bkDownload),
                    ),
                    PopupMenuItem<String>(
                      value: 'restore',
                      child: Text(l.bkRestore),
                    ),
                    PopupMenuItem<String>(
                      value: 'delete',
                      child: Text(l.bkDelete, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  ],
                ),
              ),
        ],
      ),
      SettingsGroup(
        title: l.bkPull,
        footer: l.bkPullIntro,
        children: <Widget>[
          if (pull != null)
            SettingsRow(
              icon: PsIcons.archive,
              title: pull['last'] != null
                  ? l.bkPullUsed(whenText(context, (pull['since'] as num?)?.toInt()), agoText(context, (pull['last'] as num?)?.toInt()))
                  : l.bkPullUnused(whenText(context, (pull['since'] as num?)?.toInt())),
            ),
          SettingsLink(
            icon: PsIcons.archive,
            title: pull == null ? l.bkPullMake : l.bkPullRemake,
            onTap: busy ? null : () => unawaited(_makeToken(again: pull != null)),
          ),
          if (pull != null)
            SettingsLink(
              icon: PsIcons.trash,
              title: l.bkPullOff,
              onTap: busy ? null : () => unawaited(_tokenOff()),
            ),
        ],
      ),
    ];
  }

  // The time a backup is made: "03:00 Europe/Berlin (9:00 PM here)".
  String _at(AppLocalizations l, Map<String, Object?> d) {
    final zone = '${d['zone'] ?? 'UTC'}';
    return switch (_localTime('${d['time']}', (d['offset'] as num?)?.toInt() ?? 0)) {
      final local? => l.bkTimeValue('${d['time']}', zone, local),
      null => l.backupServerTimeIn('${d['time']}', zone),
    };
  }

  // When backups are made, in the web's sentence: "A backup every Sunday at
  // 03:00 UTC. Next: Oct 12, 2026, 3:00 AM."
  String _scheduleHint(AppLocalizations l, Map<String, Object?> d, String schedule, int? next) {
    final at = _at(l, d);
    final every = switch (schedule) {
      'daily' => l.backupServerEveryDay(at),
      'weekly' => l.backupServerEverySunday(at),
      _ => l.backupServerEveryMonth(at),
    };
    return next == null ? every : '$every ${l.backupServerNext(whenText(context, next))}';
  }

  String _ago(BuildContext context, int at) {
    final s = DateTime.now().millisecondsSinceEpoch ~/ 1000 - at;
    final l = context.l10n;
    if (s < 60) return l.timeJustNow;
    if (s < 3600) return l.timeMinutesAgo(s ~/ 60);
    if (s < 86400) return l.timeHoursAgo(s ~/ 3600);
    return l.timeDaysAgo(s ~/ 86400);
  }
}

/// Asks for a locked backup's passphrase before it's restored (Server
/// Backups' Restore from File, and a new server's Restore from a Backup
/// Instead), as the web's PassphrasePrompt. [why]: why the last one didn't
/// open it (asked again). Null when it's canceled.
Future<String?> askBackupPassphrase(BuildContext context, {String? why}) {
  final l = context.l10n;
  final pass = TextEditingController();
  return showPsDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setInner) => AlertDialog(
        title: DialogTitle(l.bkLockedTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l.bkLockedBody),
            const SizedBox(height: 12),
            LabeledField(label: l.bkPassphrase, child: TextField(
              controller: pass,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(errorText: why),
              onChanged: (_) => setInner(() {}),
              onSubmitted: (v) {
                if (v.isNotEmpty) Navigator.pop(ctx, v);
              },
            )),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.commonCancel)),
          FilledButton(
            onPressed: pass.text.isEmpty ? null : () => Navigator.pop(ctx, pass.text),
            child: Text(l.bkRestore),
          ),
        ],
      ),
    ),
  );
}
