import 'dart:convert';

import '../../../core/csv.dart';
import '../../../l10n/l10n.dart';
import 'events.dart';

/// Export Activity: every entry that matches what Activity shows, fetched a
/// big page at a time, worded by events.dart exactly as the page words it,
/// then written as CSV or JSON. The same as the web console's
/// activity-export.js (design/activity-export-cases.json,
/// test/activity_export_test.dart).

/// How many entries to a page while exporting (the server's most).
const int exportPage = 1000;

/// The ranges the dialog offers, in its order, and how many days each goes
/// back (null: everything Activity keeps).
const List<(String, int?)> exportRanges = <(String, int?)>[
  ('week', 7),
  ('month', 30),
  ('all', null),
];
const String defaultExportRange = 'month';
const List<String> exportFormats = <String>['csv', 'json'];

/// From when [range] exports, in unix seconds; null for everything.
int? rangeSince(String range, int now) {
  final days = exportRanges.where((r) => r.$1 == range).firstOrNull?.$2;
  return days == null ? null : now - days * 86400;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// [at] (unix seconds) as ISO 8601 in the viewer's time, with its offset
/// from UTC: "2026-12-15T09:30:00-05:00". [offset] is minutes east of UTC at
/// that moment (so a summer entry keeps its summer offset).
String isoLocal(int at, int offset) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    (at + offset * 60) * 1000,
    isUtc: true,
  );
  final sign = offset < 0 ? '-' : '+';
  final off = offset.abs();
  return '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}'
      'T${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}'
      '$sign${_two(off ~/ 60)}:${_two(off % 60)}';
}

/// This device's offset from UTC at [at], in minutes east.
int localOffset(int at) =>
    DateTime.fromMillisecondsSinceEpoch(at * 1000).timeZoneOffset.inMinutes;

final RegExp _unsafe = RegExp(r'[^\p{L}\p{N}._-]+', unicode: true);
final RegExp _ends = RegExp(r'^[-.]+|[-.]+$');
final RegExp _tail = RegExp(r'[-.]+$');

/// A name as part of a file name: letters, digits, dots, dashes and
/// underscores, the rest one dash, at most 40 characters.
String fileNamePart(String? name) {
  final s = (name ?? '').replaceAll(_unsafe, '-').replaceAll(_ends, '');
  final runes = s.runes.toList();
  return String.fromCharCodes(
    runes.length > 40 ? runes.sublist(0, 40) : runes,
  ).replaceAll(_tail, '');
}

/// "periscope-activity-2026-12-15.csv", with the computer's or the person's
/// name when it's only theirs. [day] is "YYYY-MM-DD".
String exportFileName({
  required String day,
  String? computer,
  String? person,
  String format = 'csv',
}) {
  final who = fileNamePart(computer ?? person ?? '');
  return 'periscope-activity-$day${who.isEmpty ? '' : '-$who'}'
      '.${format == 'json' ? 'json' : 'csv'}';
}

/// Today on this device, as "YYYY-MM-DD".
String localDay([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

/// The columns, in order: the JSON's names, and the file's header row.
List<(String, String)> exportColumns(AppLocalizations l) => <(String, String)>[
  ('time', l.activityColTime),
  ('person', l.activityColPerson),
  ('computer', l.activityColComputer),
  ('what', l.activityColWhat),
  ('kind', l.activityColKind),
  ('details', l.activityColDetails),
  ('address', l.activityColAddress),
];

/// One entry as the file has it: the sentence Activity shows, the lines
/// under it (what changed, and Undone), and where it came from.
Map<String, Object?> exportRow(
  AppLocalizations l,
  Map<String, Object?> e, [
  int Function(int at) offsetOf = localOffset,
]) {
  final d = (e['detail'] as Map?)?.cast<String, Object?>() ?? const {};
  final at = (e['at'] as num?)?.toInt() ?? 0;
  final details = <String>[
    ...diffLines(l, e),
    if (e['undone'] == true) l.activityUndone,
  ];
  final host = d['host'];
  return <String, Object?>{
    'time': isoLocal(at, offsetOf(at)),
    'person': (e['actor'] as String?) ?? '',
    'computer': (e['device'] as String?) ?? (host is String ? host : ''),
    'what': describeEvent(l, e).text,
    'kind': e['kind'],
    'details': details.join('; '),
    'address': (e['ip'] as String?) ?? '',
  };
}

/// The entries as a CSV file: the header, then a line each.
String exportCsv(
  AppLocalizations l,
  List<Map<String, Object?>> events, [
  int Function(int at) offsetOf = localOffset,
]) {
  final columns = exportColumns(l);
  return csvDocument(<List<Object?>>[
    <Object?>[for (final c in columns) c.$2],
    for (final e in events)
      () {
        final row = exportRow(l, e, offsetOf);
        return <Object?>[for (final c in columns) row[c.$1]];
      }(),
  ]);
}

/// The entries as JSON: the columns, then every field the server gave (so
/// nothing is lost), but not whether this page offers Undo.
String exportJson(
  AppLocalizations l,
  List<Map<String, Object?>> events, [
  int Function(int at) offsetOf = localOffset,
]) {
  final out = <Map<String, Object?>>[
    for (final e in events)
      <String, Object?>{
        ...exportRow(l, e, offsetOf),
        for (final MapEntry(:key, :value) in e.entries)
          if (key != 'undoable' &&
              !const <String>{
                'time',
                'person',
                'computer',
                'what',
                'kind',
                'details',
                'address',
              }.contains(key))
            key: value,
      },
  ];
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}

/// What's exported: the page's filter, as Activity asks for it.
class ExportFilter {
  const ExportFilter({
    this.kinds = const <String>[],
    this.q = '',
    this.person,
    this.device,
  });
  final List<String> kinds;
  final String q;
  final int? person;
  final int? device;
}

/// What a page request asks for: the filter, the range, a big page, and
/// where the last page ended.
Map<String, String> exportQuery(ExportFilter f, int? since, [int? before]) =>
    <String, String>{
      if (f.kinds.isNotEmpty) 'kinds': f.kinds.join(','),
      if (f.q.trim().isNotEmpty) 'q': f.q.trim(),
      if (f.person != null) 'person': '${f.person}',
      if (f.device != null) 'device': '${f.device}',
      if (since != null) 'since': '$since',
      'limit': '$exportPage',
      if (before != null) 'before': '$before',
    };

/// Thrown between pages once Cancel is pressed.
class ExportCanceled implements Exception {
  const ExportCanceled();
}

/// Every entry that matches, newest first, through [get] (one page: query
/// in, the server's answer out). An older server that doesn't know the
/// range, the page size or one computer's filter still exports right: its
/// pages are cut at the range and kept to that computer here. [onProgress]
/// hears the count so far; [canceled] stops it between pages.
Future<List<Map<String, Object?>>> fetchAll(
  Future<Map<String, Object?>> Function(Map<String, String> query) get,
  ExportFilter filter,
  int? since, {
  void Function(int count)? onProgress,
  bool Function()? canceled,
}) async {
  final out = <Map<String, Object?>>[];
  int? before;
  for (;;) {
    if (canceled?.call() ?? false) throw const ExportCanceled();
    final r = await get(exportQuery(filter, since, before));
    if (canceled?.call() ?? false) throw const ExportCanceled();
    final page = <Map<String, Object?>>[
      for (final e in (r['events'] as List? ?? const <Object?>[]))
        (e as Map).cast<String, Object?>(),
    ];
    final kept = filter.device != null && r['device'] == null
        ? page.where((e) => e['device_id'] == filter.device)
        : page;
    // Past the range: any entry on the page, kept here or not (an older
    // server's other computers count too), ends it.
    bool early(Map<String, Object?> e) {
      final at = e['at'];
      return since != null && (at is num ? at.toInt() : 0) < since;
    }

    for (final e in kept) {
      if (early(e)) break;
      out.add(e);
    }
    onProgress?.call(out.length);
    final past = page.any(early);
    final last = page.isEmpty ? null : page.last['id'];
    // (No id on the last entry: nowhere to go on from.)
    if (r['more'] != true || past || last is! num) return out;
    before = last.toInt();
  }
}
