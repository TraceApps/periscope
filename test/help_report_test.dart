// Session Reports worded as the web console's help-report.js words them
// (design/help-report-cases.json, web/tests/help-report.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/features/server/manage/activity_export.dart';
import 'package:periscope/features/server/manage/events.dart';
import 'package:periscope/features/server/manage/help_report.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  final cases =
      jsonDecode(File('design/help-report-cases.json').readAsStringSync())
          as Map<String, Object?>;
  final r = (cases['report']! as Map).cast<String, Object?>();
  final offset = cases['offset']! as int;
  String iso(int s) => isoLocal(s, offset);
  int off(int _) => offset;
  Map<String, Object?> m(Object? v) => (v! as Map).cast<String, Object?>();
  Report over(Map<String, Object?> o) => <String, Object?>{...r, ...o};

  test('how it ended', () {
    for (final c in cases['how']! as List) {
      expect(howEnded(l, over(m((c as List)[0]))), c[1], reason: '$c');
    }
  });

  test("what the report says when the computer's part isn't in it", () {
    for (final c in cases['sources']! as List) {
      final o = over(<String, Object?>{'source': (c as List)[0]});
      expect(sourceNote(l, o), c[1], reason: '${c[0]}');
      expect(countsLine(l, o), c[2], reason: '${c[0]}');
    }
  });

  test('View Report only where the server says there is one to open', () {
    for (final c in cases['hasReport']! as List) {
      expect(hasReport(m((c as List)[0])), c[1], reason: '$c');
    }
  });

  test('the clipboard is counted, and said only when used', () {
    for (final c in cases['clipboard']! as List) {
      expect(
        clipboardLine(l, over(<String, Object?>{'clipboard': (c as List)[0]})),
        c[1],
      );
    }
  });

  test('the summary, ended and still going', () {
    List<List<String>> facts(Report x) => <List<String>>[
      for (final (a, b) in reportFacts(l, x, iso)) <String>[a, b],
    ];
    expect(facts(r), cases['facts']);
    expect(
      facts(
        over(<String, Object?>{
          'ended': null,
          'how': null,
          'person': null,
          'system': <String, Object?>{},
        }),
      ),
      cases['factsLive'],
    );
  });

  test('who was in it, and when', () {
    expect(<String>[
      for (final p in r['people']! as List) stretch(l, m(p), iso),
    ], cases['stretch']);
    for (final c in cases['helpers']! as List) {
      expect(helpersLine(l, m((c as List)[0])), c[1]);
    }
  });

  test("every moment of the timeline, the server's and the computer's", () {
    const icons = <String, IconData>{
      'chat-circle': PsIcons.chatCircle,
      'upload-simple': PsIcons.uploadSimple,
      'download-simple': PsIcons.downloadSimple,
      'door-open': PsIcons.doorOpen,
      'scribble': PsIcons.scribble,
    };
    final timeline = r['timeline']! as List;
    final want = cases['items']! as List;
    for (var i = 0; i < timeline.length; i++) {
      final e = m(timeline[i]);
      final w = m(want[i]);
      final got = reportItem(l, e, iso);
      expect(got.text, w['text'], reason: '$i');
      expect(got.sub, w['sub'], reason: '$i');
      expect(got.warn, w['warn'], reason: '$i');
      expect(got.who, w['who'], reason: '$i');
      expect(got.message, w['message'], reason: '$i');
      expect(got.here, w['here'] ?? false, reason: '$i');
      expect(
        got.icon,
        e['type'] == 'event'
            ? describeEvent(l, m(e['event'])).icon
            : icons[w['icon']],
        reason: '$i ${w['icon']}',
      );
    }
  });

  test('the exports', () {
    expect(reportText(l, r, off), cases['text']);
    expect(reportCsv(l, r, off), cases['csv']);
    expect(jsonDecode(reportJson(r)), r);
    for (final c in cases['names']! as List) {
      expect(reportFileName(r, '2026-12-16', (c as List)[0] as String), c[1]);
    }
  });
}
