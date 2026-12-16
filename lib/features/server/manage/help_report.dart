import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../../core/csv.dart';
import '../../../core/theme/ps_icons.g.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import 'activity_export.dart' show isoLocal, localOffset, fileNamePart;
import 'events.dart';

/// Session Reports (the server's help_report.rs): one help session's
/// report in words, for its screen and its exports. The server puts it
/// together and decides what's in it; this only words it, the same as the
/// web console's help-report.js (design/help-report-cases.json,
/// test/help_report_test.dart). What the server saw comes as Activity
/// entries, worded as Activity words them (events.dart).

typedef Report = Map<String, Object?>;

String? _s(Object? v) => v is String ? v : null;
int _i(Object? v) => v is num ? v.toInt() : 0;
Map<String, Object?> _m(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const <String, Object?>{};

/// How the session ended, in words.
String howEnded(AppLocalizations l, Report r) => switch (r['how']) {
  'person' => l.reportHowPerson,
  'helper' => l.reportHowHelper(
    (_s(r['ended_by']) ?? '').isEmpty ? l.evSomeone : _s(r['ended_by'])!,
  ),
  'lost' => l.reportHowLost,
  _ => l.reportHowLive,
};

/// What the report says about the computer's own part (its chat, files and
/// log), when it doesn't have it; null when it does.
String? sourceNote(AppLocalizations l, Report r) => switch (r['source']) {
  'older' => l.reportSourceOlder,
  'phone' => l.reportSourcePhone,
  'browser' => l.reportSourceBrowser,
  'missing' => l.reportSourceMissing,
  'waiting' => l.reportSourceWaiting,
  'live' => l.reportSourceLive,
  _ => null,
};

/// "3 messages, 4 files"; null when the computer's part isn't there.
String? countsLine(AppLocalizations l, Report r) {
  if (r['source'] != 'agent') return null;
  final c = _m(r['counts']);
  return '${l.reportMessages(_i(c['messages']))}, ${l.reportFiles(_i(c['files']))}';
}

/// The clipboard, counted (never what was on it); null when unused.
String? clipboardLine(AppLocalizations l, Report r) {
  final c = _m(r['clipboard']);
  final to = _i(c['to']), from = _i(c['from']);
  return to > 0 || from > 0 ? l.reportClipboard(to, from) : null;
}

/// The computer's system, as About said it: "Windows 11 Pro, x86_64".
String systemLine(Report r) {
  final s = _m(r['system']);
  return <String?>[
    _s(s['os']) ?? _s(r['os']),
    _s(s['desktop']),
    _s(s['arch']),
  ].whereType<String>().where((x) => x.isNotEmpty).join(', ');
}

/// The summary's facts, in order: (label, value). [when] words a time (unix
/// seconds) with its date.
List<(String, String)> reportFacts(
  AppLocalizations l,
  Report r,
  String Function(int) when,
) {
  final system = systemLine(r);
  final person = _s(r['person']);
  return <(String, String)>[
    (l.reportComputer, _s(r['computer']) ?? ''),
    if (system.isNotEmpty) (l.reportSystem, system),
    if (person != null && person.isNotEmpty) (l.reportPerson, person),
    (l.reportHelper, _s(r['helper']) ?? ''),
    (l.reportStarted, when(_i(r['started']))),
    if (r['ended'] != null) (l.reportEnded, when(_i(r['ended']))),
    (l.reportDuration, eventDuration(l, _i(r['seconds']))),
    (l.reportHow, howEnded(l, r)),
  ];
}

/// When someone was in it: "9:00 AM to 9:20 AM", or "9:00 AM to the end".
String stretch(
  AppLocalizations l,
  Map<String, Object?> p,
  String Function(int) time,
) => p['left'] == null
    ? l.reportStayed(time(_i(p['joined'])))
    : l.reportStretch(time(_i(p['joined'])), time(_i(p['left'])));

/// One moment of the timeline, worded.
class ReportItem {
  const ReportItem({
    required this.icon,
    required this.text,
    this.sub = '',
    this.warn = false,
    this.who,
    this.message,
    this.here = false,
  });

  final IconData icon;
  final String text;

  /// A line under it ("Asked at 9:00 AM", how a file stopped).
  final String sub;
  final bool warn;

  /// A message: who said it, and what.
  final String? who;
  final String? message;

  /// Said by the person at the computer.
  final bool here;

  bool get chat => message != null;
}

/// One moment of the timeline: the server's (an Activity entry) or the
/// computer's (a message, a file, an answer, Draw). [time] words a time of
/// day.
ReportItem reportItem(
  AppLocalizations l,
  Map<String, Object?> e,
  String Function(int) time,
) {
  switch (e['type']) {
    case 'chat':
      final from = _s(e['from']) ?? '';
      final here = e['here'] == true;
      final who = here ? l.reportChatHere(from) : from;
      final message = e['picture'] == true
          ? l.reportPicture
          : (_s(e['text']) ?? '');
      return ReportItem(
        icon: PsIcons.chatCircle,
        text: '$who: $message',
        who: who,
        message: message,
        here: here,
      );
    case 'file':
      final incoming = e['incoming'] == true;
      final size = formatBytes(_i(e['size'] ?? e['bytes']));
      final name = _s(e['name']) ?? '';
      final done = formatBytes(_i(e['bytes']));
      final sub = switch (e['outcome']) {
        'stopped' => l.reportFileStopped(done),
        'canceled' => l.reportFileCanceled(done),
        'failed' => l.reportFileFailed(done),
        _ => '',
      };
      return ReportItem(
        icon: incoming ? PsIcons.uploadSimple : PsIcons.downloadSimple,
        text: incoming ? l.reportFileIn(name, size) : l.reportFileOut(name, size),
        sub: sub,
        warn: sub.isNotEmpty,
      );
    case 'asked':
      final who = _s(e['who']) ?? '';
      final denied = !<String>[
        'allowed',
        'view_only',
        'ten_minutes',
      ].contains(e['answer']);
      return ReportItem(
        icon: PsIcons.doorOpen,
        text: switch (e['answer']) {
          'allowed' => l.reportAllowed(who),
          'view_only' => l.reportAllowedWatch(who),
          'ten_minutes' => l.reportAllowedTen(who),
          _ => l.reportDenied(who),
        },
        sub: l.reportAskedAt(time(_i(e['asked_at'] ?? e['at']))),
        warn: denied,
      );
    case 'draw':
      return ReportItem(
        icon: PsIcons.scribble,
        text: l.reportDrew(_s(e['who']) ?? ''),
      );
    default:
      final said = describeEvent(l, _m(e['event']));
      return ReportItem(icon: said.icon, text: said.text, warn: said.warn);
  }
}

/// Who did it, for an export's Who column.
String _whoOf(Map<String, Object?> e) => switch (e['type']) {
  'chat' => _s(e['from']) ?? '',
  'asked' || 'draw' => _s(e['who']) ?? '',
  'file' => '',
  _ =>
    _s(_m(e['event'])['actor']) ??
        _s(_m(_m(e['event'])['detail'])['viewer']) ??
        '',
};

/// The list's line under a report: who helped.
String helpersLine(AppLocalizations l, Map<String, Object?> row) {
  final listed = <String>[
    for (final h in (row['helpers'] as List?) ?? const <Object?>[])
      if (h is String) h,
  ];
  final names = listed.isNotEmpty ? listed : <String>[_s(row['helper']) ?? ''];
  final joined = names.length < 2
      ? names.first
      : l.listAnd(names.sublist(0, names.length - 1).join(', '), names.last);
  return l.reportHelpers(joined);
}

List<Map<String, Object?>> _list(Object? v) => <Map<String, Object?>>[
  for (final x in (v as List?) ?? const <Object?>[]) _m(x),
];

/// The report as plain text, to read or keep: the summary, the people, the
/// timeline, then the log. Times as ISO 8601 in this device's zone.
String reportText(
  AppLocalizations l,
  Report r, [
  int Function(int) offsetOf = localOffset,
]) {
  String at(int s) => isoLocal(s, offsetOf(s));
  final lines = <String>['${l.reportTitle}: ${r['computer']}', ''];
  for (final (label, value) in reportFacts(l, r, at)) {
    lines.add('$label: $value');
  }
  for (final extra in <String?>[
    countsLine(l, r),
    clipboardLine(l, r),
    sourceNote(l, r),
    r['cut'] == true ? l.reportCut : null,
  ]) {
    if (extra != null) lines.add(extra);
  }
  lines.addAll(<String>['', l.reportPeople]);
  final people = _list(r['people']);
  if (people.isEmpty) lines.add(l.reportPeopleNone);
  for (final p in people) {
    lines.add(
      '${p['name']}: ${stretch(l, p, at)}${p['invited'] == true ? ' (${l.reportInvited})' : ''}',
    );
  }
  lines.addAll(<String>['', l.reportTimeline]);
  for (final e in _list(r['timeline'])) {
    final said = reportItem(l, e, at);
    lines.add(
      '${at(_i(e['at']))}  ${said.text}${said.sub.isNotEmpty ? ' (${said.sub})' : ''}',
    );
  }
  final log = _s(r['log']);
  lines.addAll(<String>[
    '',
    l.reportTechnicalLog,
    log != null && log.isNotEmpty
        ? log.replaceFirst(RegExp(r'\n$'), '')
        : l.reportLogNone,
  ]);
  return '${lines.join('\n')}\n';
}

/// The timeline as a spreadsheet: time, who, what happened, details.
String reportCsv(
  AppLocalizations l,
  Report r, [
  int Function(int) offsetOf = localOffset,
]) {
  String at(int s) => isoLocal(s, offsetOf(s));
  return csvDocument(<List<Object?>>[
    <Object?>[
      l.reportColTime,
      l.reportColWho,
      l.reportColWhat,
      l.reportColDetails,
    ],
    for (final e in _list(r['timeline']))
      () {
        final said = reportItem(l, e, at);
        return <Object?>[at(_i(e['at'])), _whoOf(e), said.text, said.sub];
      }(),
  ]);
}

/// Everything the server gave, as JSON.
String reportJson(Report r) =>
    '${const JsonEncoder.withIndent('  ').convert(r)}\n';

/// "periscope-session-report-2026-12-16-DESK-7.txt". [day] is the session's
/// day, "YYYY-MM-DD".
String reportFileName(Report r, String day, [String format = 'text']) {
  final name = fileNamePart(_s(r['computer']));
  final ext = switch (format) {
    'csv' => 'csv',
    'json' => 'json',
    'log' => 'log',
    _ => 'txt',
  };
  return 'periscope-session-report-$day${name.isNotEmpty ? '-$name' : ''}.$ext';
}

/// Activity entries that have a Session Report to view: a help session's
/// start and end, where the server says there's one this reader may open
/// (none from before reports, nor one they weren't in).
bool hasReport(Map<String, Object?> e) =>
    (e['kind'] == 'help_started' || e['kind'] == 'help_ended') &&
    e['device_id'] is num &&
    e['report'] == true;
