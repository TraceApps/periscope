// Export Activity as the web console's activity-export.js does it
// (design/activity-export-cases.json, web/tests/activity-export.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/activity_export.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  final cases =
      jsonDecode(File('design/activity-export-cases.json').readAsStringSync())
          as Map<String, Object?>;
  Map<String, Object?> entry(Object? e) => (e! as Map).cast<String, Object?>();
  List<Map<String, Object?>> entries(Object? list) => <Map<String, Object?>>[
    for (final e in list! as List) entry(e),
  ];

  test("times in the viewer's zone, with its offset", () {
    for (final c in cases['times']! as List) {
      expect(isoLocal((c as List)[0] as int, c[1] as int), c[2], reason: '$c');
    }
  });

  test('the file name, with whose it is', () {
    for (final c in cases['names']! as List) {
      final n = entry((c as List)[0]);
      expect(
        exportFileName(
          day: n['day']! as String,
          computer: n['computer'] as String?,
          person: n['person'] as String?,
          format: (n['format'] as String?) ?? 'csv',
        ),
        c[1],
        reason: '$n',
      );
    }
  });

  test('the ranges', () {
    for (final c in cases['ranges']! as List) {
      expect(rangeSince((c as List)[0] as String, c[1] as int), c[2]);
    }
  });

  test('a row reads as Activity does, any kind', () {
    for (final c in cases['rows']! as List) {
      final offset = (c as List)[1] as int;
      expect(exportRow(l, entry(c[0]), (_) => offset), c[2], reason: '${c[0]}');
    }
  });

  test('the CSV and JSON files', () {
    final csv = cases['csv']! as List;
    expect(exportCsv(l, entries(csv[0]), (_) => csv[1] as int), csv[2]);
    final json = cases['json']! as List;
    expect(
      jsonDecode(exportJson(l, entries(json[0]), (_) => json[1] as int)),
      json[2],
    );
  });

  test("every page fetched, and an older server's pages cut and kept", () async {
    for (final raw in cases['fetch']! as List) {
      final c = entry(raw);
      final f = entry(c['filter']);
      final asked = <Map<String, String>>[];
      final pages = c['pages']! as List;
      var i = 0;
      final got = await fetchAll(
        (q) async {
          asked.add(q);
          return entry(pages[i++]);
        },
        ExportFilter(
          kinds: (f['kinds']! as List).cast<String>(),
          q: f['q']! as String,
          person: f['person'] as int?,
          device: f['device'] as int?,
        ),
        c['since'] as int?,
      );
      expect(asked, c['queries'], reason: '${c['_']}');
      expect(got.map((e) => e['id']).toList(), c['ids'], reason: '${c['_']}');
    }
  });

  test('Cancel stops between pages', () async {
    var stop = false;
    final seen = <int>[];
    await expectLater(
      fetchAll(
        (_) async {
          stop = true;
          return <String, Object?>{
            'events': <Object?>[
              <String, Object?>{'id': 2, 'at': 2},
            ],
            'more': true,
          };
        },
        const ExportFilter(),
        null,
        canceled: () => stop,
        onProgress: seen.add,
      ),
      throwsA(isA<ExportCanceled>()),
    );
    expect(seen, isEmpty);
  });
}
