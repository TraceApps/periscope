import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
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

/// The server's backups, as the web console's Settings > Backups has them: a
/// schedule, the last few kept (download, restore, delete), a backup now, and
/// a restore from a file. Admins only.
class BackupsScreen extends StatefulWidget {
  const BackupsScreen({super.key});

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
      helpText: context.l10n.bkTime,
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

  Future<void> _download(Map<String, Object?> b) async {
    final l = context.l10n;
    String? saved;
    await attempt(context, () async {
      final bytes = await _server.apiBytes('/backups/${b['name']}/download');
      saved = await saveFileAs(
        Uint8List.fromList(bytes),
        '${b['name']}',
        mime: 'application/gzip',
        typeLabel: l.bkFileType,
        extension: 'gz',
      );
    });
    if (!mounted || saved == null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.bkSaved(saved!))));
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

  Future<void> _finish(Future<void> Function() work) async {
    final l = context.l10n;
    setState(() => _phase = l.bkRestoring);
    try {
      await work();
      if (!mounted) return;
      setState(() => _phase = l.bkRestarting);
      final back = await _whenBack();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(back ? l.bkRestored : l.bkNotBack)),
      );
      if (back) Navigator.of(context).pop();
    } on ServerException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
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
    final file = await openFile();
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
    await _finish(
      () => _server.apiFile('PUT', '/backups/upload-restore', bytes),
    );
  }

  String _localTime(String utc) {
    final parts = utc.split(':');
    final now = DateTime.now().toUtc();
    final at = DateTime.utc(
      now.year,
      now.month,
      now.day,
      int.tryParse(parts.first) ?? 3,
      int.tryParse(parts.last) ?? 0,
    ).toLocal();
    return DateFormat.jm(Localizations.localeOf(context).toString()).format(at);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.manageBackups)),
      body: data == null
          ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
          : AdaptivePage(
              intro: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(l.bkIntro),
              ),
              children: _groups(l),
            ),
    );
  }

  List<Widget> _groups(AppLocalizations l) {
    final d = data!;
    final locked = d['locked'] == true;
    final schedule = '${d['schedule']}';
    final busy = _busy || _phase != null;
    final next = (d['next'] as num?)?.toInt();
    return <Widget>[
      if (_phase != null)
        SettingsGroup(
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.boxArrowUp,
              title: _phase!,
              below: const LinearProgressIndicator(),
            ),
          ],
        ),
      SettingsGroup(
        title: l.bkSchedule,
        footer: locked
            ? l.bkLocked
            : schedule != 'off' && next != null
            ? l.bkNext(whenText(context, next))
            : null,
        children: <Widget>[
          SettingsRow(
            icon: PsIcons.calendarDots,
            title: l.bkSchedule,
            below: SegmentedButton<String>(
              segments: <ButtonSegment<String>>[
                ButtonSegment<String>(value: 'off', label: Text(l.bkOff)),
                ButtonSegment<String>(value: 'daily', label: Text(l.bkDaily)),
                ButtonSegment<String>(value: 'weekly', label: Text(l.bkWeekly)),
                ButtonSegment<String>(
                  value: 'monthly',
                  label: Text(l.bkMonthly),
                ),
              ],
              selected: <String>{schedule},
              onSelectionChanged: locked
                  ? null
                  : (v) => unawaited(_save(schedule: v.first)),
            ),
          ),
          if (schedule != 'off') ...<Widget>[
            SettingsLink(
              icon: PsIcons.calendarDots,
              title: l.bkTime,
              value: l.bkTimeValue('${d['time']}', _localTime('${d['time']}')),
              onTap: locked ? null : () => unawaited(_pickTime()),
            ),
            SettingsLink(
              icon: PsIcons.listNumbers,
              title: l.bkKeep,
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
        children: <Widget>[
          if (_backups.isEmpty)
            SettingsRow(icon: PsIcons.archive, title: l.bkNone)
          else
            for (final b in _backups)
              SettingsRow(
                icon: PsIcons.archive,
                title: whenText(context, (b['at'] as num?)?.toInt()),
                subtitle: l.bkRowInfo(
                  _ago(context, (b['at'] as num?)?.toInt() ?? 0),
                  formatBytes((b['size'] as num?)?.toInt() ?? 0),
                ),
                trailing: PopupMenuButton<String>(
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
    ];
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
