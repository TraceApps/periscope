import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/toast.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'activity_export.dart' show localDay;

import '../../../core/platform/save_file.dart';
import 'activity_export_dialog.dart' show ExportSaver;
import 'events.dart' show eventDuration;
import 'help_report.dart';
import 'manage_common.dart';

/// Session Reports: every help session's report, newest first, for the
/// helpers who were in it and admins (the server decides who sees which),
/// as the web console's HelpReports.svelte lists them. Opened from Help
/// Someone, and from Activity.
class HelpReportsScreen extends StatefulWidget {
  const HelpReportsScreen({this.server, this.backLabel, super.key});

  /// The server (AppScope's when null).
  final PeriscopeServer? server;

  /// Where Back goes, by name ("Activity", "Computers").
  final String? backLabel;

  @override
  State<HelpReportsScreen> createState() => _HelpReportsScreenState();
}

/// How a report's export and log are saved: a save dialog on a desktop,
/// Android's file picker on a phone (saveFileAs). A test puts its own here.
@visibleForTesting
ExportSaver reportSaver =
    (bytes, name, {required mime, required typeLabel, required extension}) =>
        saveFileAs(Uint8List.fromList(bytes), name, mime: mime, typeLabel: typeLabel, extension: extension);

/// A time with its date, in this device's way: "Dec 16, 2026, 8:20 AM".
String reportWhen(BuildContext context, int at) {
  final locale = Localizations.localeOf(context).toString();
  final d = DateTime.fromMillisecondsSinceEpoch(at * 1000);
  return '${DateFormat.yMMMd(locale).format(d)}, ${DateFormat.jm(locale).format(d)}';
}

class _HelpReportsScreenState extends State<HelpReportsScreen> {
  List<Map<String, Object?>>? _reports;
  bool _more = false;
  bool _loading = false;
  int _keepDays = 90;
  String? _error;
  bool _started = false;

  PeriscopeServer get _server => widget.server ?? AppScope.of(context).server!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<void> _load({bool append = false}) async {
    setState(() => _loading = true);
    try {
      final body =
          await _server.api(
                'GET',
                '/help-reports',
                query: <String, String>{
                  if (append && (_reports?.isNotEmpty ?? false))
                    'before': '${_reports!.last['id']}',
                },
              )
              as Map;
      final got = <Map<String, Object?>>[
        for (final r in body['reports'] as List) (r as Map).cast<String, Object?>(),
      ];
      if (!mounted) return;
      setState(() {
        _reports = append ? <Map<String, Object?>>[...?_reports, ...got] : got;
        _more = body['more'] == true;
        _keepDays = (body['keep_days'] as num?)?.toInt() ?? 90;
        _error = null;
        _loading = false;
      });
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  void _open(Map<String, Object?> r) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HelpReportScreen(
            id: (r['id']! as num).toInt(),
            server: widget.server,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final reports = _reports;
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(
          back: widget.backLabel == null
              ? null
              : BackLink(
                  label: widget.backLabel!,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
          title: l.reportsTitle,
          intro: l.reportsIntro(_keepDays),
        ),
        children: <Widget>[
          if (reports == null)
            FullWidth(
              child: LoadState(
                error: _error,
                padded: false,
                onRetry: () => unawaited(_load()),
              ),
            )
          else if (reports.isEmpty)
            FullWidth(
              child: EmptyCard(
                icon: PsIcons.notebook,
                title: l.reportsEmptyTitle,
                body: l.reportsEmptyBody,
              ),
            )
          else ...<Widget>[
            if (_error != null)
              FullWidth(
                child: LoadErrorBanner(
                  error: _error!,
                  onRetry: () => unawaited(_load()),
                ),
              ),
            FullWidth(
              child: SettingsGroup(
                children: <Widget>[
                  for (final r in reports) _ReportRow(r: r, onTap: () => _open(r)),
                ],
              ),
            ),
            if (_more)
              FullWidth(
                child: Center(
                  child: OutlinedButton(
                    onPressed: _loading ? null : () => unawaited(_load(append: true)),
                    // Working: a spinner beside the words, as Activity's
                    // and the web console's.
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_loading) ...<Widget>[
                          Builder(
                            builder: (context) => SizedBox.square(
                              dimension: 16,
                              child: PsSpinner(strokeWidth: 2, color: IconTheme.of(context).color),
                            ),
                          ),
                          const SizedBox(width: Tk.s2),
                        ],
                        Text(l.activityMore),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One report in the list: the computer and its system, who helped, how it
/// ended, then when and how long (beside it on a wide page, under it on a
/// phone), as the web's row.
class _ReportRow extends StatelessWidget {
  const _ReportRow({required this.r, required this.onTap});

  final Map<String, Object?> r;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final lost = r['how'] == 'lost';
    final started = (r['started'] as num?)?.toInt() ?? 0;
    final when = reportWhen(context, started);
    final long = eventDuration(l, (r['seconds'] as num?)?.toInt() ?? 0);
    final meta = TypeRoles.meta.style(c.textSecondary);
    final os = r['os'] is String ? r['os']! as String : null;
    return InkWell(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 560;
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: lost ? c.dangerMuted : c.surfaceHigh,
                      borderRadius: BorderRadius.circular(Tk.radiusSm),
                    ),
                    child: Icon(
                      r['how'] == null ? PsIcons.headset : PsIcons.notebook,
                      size: 17,
                      color: lost ? c.danger : c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: Tk.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text.rich(
                          TextSpan(
                            text: '${r['computer'] ?? ''}',
                            style: TypeRoles.body.style(c.textPrimary).copyWith(fontWeight: FontWeight.w600),
                            children: <InlineSpan>[
                              if (os != null)
                                TextSpan(
                                  text: '  $os',
                                  style: TypeRoles.meta.style(c.textFaint),
                                ),
                            ],
                          ),
                        ),
                        Text(helpersLine(l, r), style: meta),
                        Text(howEnded(l, r), style: meta),
                        if (!wide) Text('$when, $long', style: meta),
                      ],
                    ),
                  ),
                  if (wide) ...<Widget>[
                    const SizedBox(width: Tk.s3),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(when, style: meta.copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()])),
                        Text(long, style: meta),
                      ],
                    ),
                  ],
                  const SizedBox(width: Tk.s2),
                  Icon(PsIcons.caretRight, size: 18, color: c.textFaint),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One help session's Session Report, as the web console's HelpReport.svelte
/// shows it: the summary, who was in it, everything in time order (the chat
/// as messages, the rest as Activity rows), and the computer's Technical Log
/// folded away, with Copy and Download. Export as text, CSV or JSON.
class HelpReportScreen extends StatefulWidget {
  const HelpReportScreen({required this.id, this.server, super.key});

  final int id;
  final PeriscopeServer? server;

  @override
  State<HelpReportScreen> createState() => _HelpReportScreenState();
}

class _HelpReportScreenState extends State<HelpReportScreen> {
  Map<String, Object?>? _r;
  String? _error;
  bool _started = false;
  Timer? _again;

  PeriscopeServer get _server => widget.server ?? AppScope.of(context).server!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final body = await _server.api('GET', '/help-reports/${widget.id}') as Map;
      if (!mounted) return;
      setState(() {
        _r = body.cast<String, Object?>();
        _error = null;
      });
      // Still going, or the computer's part on its way: looked at again
      // now and then while it's open.
      _again?.cancel();
      if (_r!['source'] == 'live' || _r!['source'] == 'waiting') {
        _again = Timer(const Duration(seconds: 10), () => unawaited(_load()));
      }
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save(String text, String name, String mime, String ext, String type) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final saved = await reportSaver(
      utf8.encode(text),
      name,
      mime: mime,
      typeLabel: type,
      extension: ext,
    );
    if (saved != null) messenger.toast(l.activityExportSaved(saved));
  }

  String get _day {
    final at = (_r!['started'] as num?)?.toInt() ?? 0;
    return localDay(DateTime.fromMillisecondsSinceEpoch(at * 1000));
  }

  Future<void> _export(String format) async {
    final l = context.l10n;
    final r = _r!;
    switch (format) {
      case 'csv':
        await _save(reportCsv(l, r), reportFileName(r, _day, 'csv'), 'text/csv', 'csv', l.reportExportCsv);
      case 'json':
        await _save(reportJson(r), reportFileName(r, _day, 'json'), 'application/json', 'json', l.reportExportJson);
      default:
        await _save(reportText(l, r), reportFileName(r, _day), 'text/plain', 'txt', l.reportExportText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final r = _r;
    final back = BackLink(
      label: l.reportsTitle,
      onTap: () => Navigator.of(context).maybePop(),
    );
    if (r == null) {
      return Scaffold(
        body: AdaptivePage(
          header: PageHeader(back: back, title: l.reportTitle),
          children: <Widget>[
            FullWidth(
              child: LoadState(error: _error, padded: false, onRetry: () => unawaited(_load())),
            ),
          ],
        ),
      );
    }
    String time(int at) => clockText(context, at);
    String when(int at) => reportWhen(context, at);
    final notes = <String>[?sourceNote(l, r), if (r['cut'] == true) l.reportCut];
    final extras = <String>[?countsLine(l, r), ?clipboardLine(l, r)];
    final people = <Map<String, Object?>>[
      for (final p in (r['people'] as List?) ?? const <Object?>[]) (p as Map).cast<String, Object?>(),
    ];
    final timeline = <Map<String, Object?>>[
      for (final e in (r['timeline'] as List?) ?? const <Object?>[]) (e as Map).cast<String, Object?>(),
    ];
    final c = PsColors.of(context);
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(
          back: back,
          title: '${r['computer'] ?? ''}',
          intro: '${l.reportTitle}, ${when((r['started'] as num?)?.toInt() ?? 0)}',
          trailing: PopupMenuButton<String>(
            popUpAnimationStyle: AnimationStyle.noAnimation,
            tooltip: l.reportExport,
            onSelected: (f) => unawaited(_export(f)),
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'text', child: _MenuLine(PsIcons.fileText, l.reportExportText)),
              PopupMenuItem<String>(value: 'csv', child: _MenuLine(PsIcons.rows, l.reportExportCsv)),
              PopupMenuItem<String>(value: 'json', child: _MenuLine(PsIcons.code, l.reportExportJson)),
            ],
            child: IgnorePointer(
              child: OutlinedButton.icon(
                onPressed: () {},
                icon: const Icon(PsIcons.trayArrowUp, size: 18),
                label: Text(l.reportExport),
              ),
            ),
          ),
        ),
        children: <Widget>[
          if (_error != null)
            FullWidth(child: LoadErrorBanner(error: _error!, onRetry: () => unawaited(_load()))),
          for (final note in notes) FullWidth(child: _Note(note)),
          FullWidth(
            child: SettingsGroup(
              title: l.reportSummary,
              footer: extras.isEmpty ? null : extras.join('\n'),
              children: <Widget>[
                for (final (label, value) in reportFacts(l, r, when)) _Fact(label, value),
              ],
            ),
          ),
          FullWidth(
            child: SettingsGroup(
              title: l.reportPeople,
              children: <Widget>[
                if (people.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(Tk.s4),
                    child: Text(l.reportPeopleNone, style: TypeRoles.body.style(c.textSecondary)),
                  ),
                for (final p in people)
                  // When they were in it on the right, as the web's meta.
                  SettingsRow(
                    icon: PsIcons.user,
                    title: '${p['name'] ?? ''}',
                    trailing: Text(stretch(l, p, time), style: TypeRoles.meta.style(c.textSecondary)),
                    badge: p['invited'] == true ? _Pill(l.reportInvited) : null,
                  ),
              ],
            ),
          ),
          FullWidth(
            child: SettingsGroup(
              title: l.reportTimeline,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var i = 0; i < timeline.length; i++)
                        _Moment(
                          at: time((timeline[i]['at'] as num?)?.toInt() ?? 0),
                          item: reportItem(l, timeline[i], time),
                          picture: timeline[i]['picture'] == true,
                          first: i == 0,
                          last: i == timeline.length - 1,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          FullWidth(child: _Log(r: r, onDownload: () => unawaited(_save('${r['log']}', reportFileName(r, _day, 'log'), 'text/plain', 'log', l.reportTechnicalLog)))),
          FullWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, 0, Tk.s1, Tk.s5),
              child: Text(
                l.reportKeptUntil(when((r['expires'] as num?)?.toInt() ?? 0)),
                style: TypeRoles.meta.style(c.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuLine extends StatelessWidget {
  const _MenuLine(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[Icon(icon, size: 18), const SizedBox(width: Tk.s3), Text(label)],
  );
}

/// What the report can't have, said above it (the web's note).
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: Tk.s4),
      padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
      decoration: BoxDecoration(
        color: c.accentMuted,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(PsIcons.info, size: 18, color: c.accent),
          ),
          const SizedBox(width: Tk.s3),
          Expanded(child: Text(text, style: TypeRoles.body.style(c.textPrimary))),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.accentMuted, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TypeRoles.meta.style(c.accent).copyWith(fontWeight: FontWeight.w600)),
    );
  }
}

/// A fact of the summary: its label, then its value (beside it on a wide
/// page, under it on a phone), as the web's list.
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = Text(label, style: TypeRoles.body.style(c.textSecondary));
    final v = SelectableText(value, style: TypeRoles.body.style(c.textPrimary));
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
        child: box.maxWidth < 520
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[l, v])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[SizedBox(width: 180, child: l), Expanded(child: v)],
              ),
      ),
    );
  }
}

/// One moment of the timeline: the time, a dot on a line running down,
/// then what happened; a message as a bubble under who said it (the person
/// being helped's in the accent's tint), as the web's.
class _Moment extends StatelessWidget {
  const _Moment({
    required this.at,
    required this.item,
    required this.picture,
    required this.first,
    required this.last,
  });

  final String at;
  final ReportItem item;
  final bool picture;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final dotColor = item.warn ? c.dangerMuted : item.chat ? c.accentMuted : c.surfaceHigh;
    final iconColor = item.warn ? c.danger : item.chat ? c.accent : c.textSecondary;
    final body = item.chat
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(item.who ?? '', style: TypeRoles.meta.style(c.textSecondary).copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Container(
                constraints: const BoxConstraints(maxWidth: 560),
                padding: const EdgeInsets.symmetric(horizontal: Tk.s3, vertical: Tk.s2),
                decoration: BoxDecoration(
                  color: item.here ? c.accentMuted : c.surfaceHigh,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(Tk.radiusSm),
                    topRight: Radius.circular(Tk.radius),
                    bottomLeft: Radius.circular(Tk.radius),
                    bottomRight: Radius.circular(Tk.radius),
                  ),
                ),
                child: SelectableText(
                  item.message ?? '',
                  style: TypeRoles.body.style(picture ? c.textSecondary : c.textPrimary).copyWith(fontStyle: picture ? FontStyle.italic : null),
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(item.text, style: TypeRoles.body.style(c.textPrimary)),
              if (item.sub.isNotEmpty)
                Text(item.sub, style: TypeRoles.meta.style(item.warn ? c.danger : c.textSecondary)),
            ],
          );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 480;
        final dot = Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
            border: Border.all(color: c.surface, width: 4, strokeAlign: BorderSide.strokeAlignOutside),
          ),
          child: Icon(item.icon, size: 15, color: iconColor),
        );
        final time = Text(
          at,
          textAlign: wide ? TextAlign.right : TextAlign.left,
          style: TypeRoles.meta.style(c.textFaint).copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
        );
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (wide) ...<Widget>[
                SizedBox(width: 72, child: Padding(padding: const EdgeInsets.only(top: Tk.s2 + 5), child: time)),
                const SizedBox(width: Tk.s3),
              ],
              // The line runs through the dots, from the first to the last.
              SizedBox(
                width: 30,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: <Widget>[
                    Positioned(
                      top: first ? Tk.s2 + 15 : 0,
                      bottom: last ? null : 0,
                      height: last ? Tk.s2 + 15 : null,
                      child: Container(width: 2, color: first && last ? Colors.transparent : c.border),
                    ),
                    Padding(padding: const EdgeInsets.only(top: Tk.s2), child: dot),
                  ],
                ),
              ),
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: Tk.s2 + 5, bottom: Tk.s2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[if (!wide) time, body],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The computer's log for the session, folded away under Technical Log,
/// with Copy and Download (the web's).
class _Log extends StatelessWidget {
  const _Log({required this.r, required this.onDownload});

  final Map<String, Object?> r;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final log = r['log'] is String ? r['log']! as String : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s5),
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radius),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            // Opening and closing over the quick token on its ease, as the web
            // console's <details>.
            expansionAnimationStyle: AnimationStyle(duration: Tk.quick, curve: Tk.ease, reverseCurve: Tk.exitReverse),
            leading: Icon(PsIcons.scroll, size: 18, color: c.textSecondary),
            title: Text(l.reportTechnicalLog, style: TypeRoles.body.style(c.textPrimary).copyWith(fontWeight: FontWeight.w500)),
            childrenPadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (log == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s4),
                  child: Text(l.reportLogNone, style: TypeRoles.body.style(c.textSecondary)),
                )
              else ...<Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s3),
                  child: Wrap(
                    spacing: Tk.s2,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            await Clipboard.setData(ClipboardData(text: log));
                            messenger.toast(l.reportLogCopied);
                          } on Object {
                            messenger.toast(l.reportLogCopyFailed, error: true);
                          }
                        },
                        icon: const Icon(PsIcons.copy, size: 16),
                        label: Text(l.reportLogCopy),
                      ),
                      OutlinedButton.icon(
                        onPressed: onDownload,
                        icon: const Icon(PsIcons.downloadSimple, size: 16),
                        label: Text(l.reportLogDownload),
                      ),
                    ],
                  ),
                ),
                Container(
                  constraints: const BoxConstraints(maxHeight: 480),
                  decoration: BoxDecoration(
                    color: c.canvas,
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
                    child: SelectableText(log, style: monoStyle(context, size: 12.5, weight: FontWeight.w400)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Session Reports from [context] (Help Someone, Activity): the list, or
/// one report when [id] is given, over the list (as the web's: a report's
/// back link is Session Reports, and goes there; the list's goes back to
/// [backLabel]).
Future<void> openHelpReports(BuildContext context, {int? id, String? backLabel, PeriscopeServer? server}) {
  final nav = Navigator.of(context);
  final list = nav.push(
    MaterialPageRoute<void>(builder: (_) => HelpReportsScreen(server: server, backLabel: backLabel)),
  );
  if (id == null) return list;
  unawaited(list);
  return nav.push(MaterialPageRoute<void>(builder: (_) => HelpReportScreen(id: id, server: server)));
}
