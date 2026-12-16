// Export Activity's dialog, as the web console's ExportActivity.svelte:
// the choices, every page fetched with the count going up, the file saved
// under its name, nothing to export said, and a failure with Try Again.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/server/manage/activity_export.dart';
import 'package:periscope/features/server/manage/activity_export_dialog.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final now = DateTime(2026, 12, 15, 9, 30);
  final nowSec = now.millisecondsSinceEpoch ~/ 1000;

  Map<String, Object?> entry(int id, int at, {String actor = 'José Müller'}) =>
      <String, Object?>{
        'id': id,
        'at': at,
        'actor': actor,
        'kind': 'connect',
        'device_id': 7,
        'device': 'WIN-DESKTOP',
        'detail': <String, Object?>{},
        'ip': '203.0.113.9',
      };

  Future<void> open(
    WidgetTester t, {
    required Future<Map<String, Object?>> Function(Map<String, String>) get,
    required ExportSaver save,
    ExportFilter filter = const ExportFilter(),
    String? computer,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ExportActivityDialog(
            filter: filter,
            get: get,
            save: save,
            computer: computer,
            now: now,
          ),
        ),
      ),
    );
  }

  testWidgets('every page, the last 30 days by default, saved as CSV', (t) async {
    final asked = <Map<String, String>>[];
    final pages = <Map<String, Object?>>[
      <String, Object?>{
        'events': <Object?>[entry(3, nowSec - 60), entry(2, nowSec - 120)],
        'more': true,
        'device': 7,
      },
      <String, Object?>{
        'events': <Object?>[entry(1, nowSec - 180, actor: '=cmd')],
        'more': false,
        'device': 7,
      },
    ];
    String? savedName;
    String? savedText;
    List<int>? savedBytes;
    String? savedMime;
    await open(
      t,
      filter: const ExportFilter(device: 7),
      computer: 'WIN-DESKTOP',
      get: (q) async {
        asked.add(q);
        return pages[asked.length - 1];
      },
      save: (bytes, name, {required mime, required typeLabel, required extension}) async {
        savedName = name;
        savedBytes = bytes;
        savedText = utf8.decode(bytes);
        savedMime = mime;
        return '/tmp/$name';
      },
    );
    expect(find.text('Export Activity for WIN-DESKTOP'), findsOneWidget);
    expect(find.text('Every entry for WIN-DESKTOP, newest first.'), findsOneWidget);
    await t.tap(find.text('Export').last);
    await t.pumpAndSettle();
    expect(asked, <Map<String, String>>[
      <String, String>{'device': '7', 'since': '${nowSec - 30 * 86400}', 'limit': '1000'},
      <String, String>{'device': '7', 'since': '${nowSec - 30 * 86400}', 'limit': '1000', 'before': '2'},
    ]);
    expect(savedName, 'periscope-activity-2026-12-15-WIN-DESKTOP.csv');
    expect(savedMime, 'text/csv');
    final lines = savedText!.split('\r\n');
    // A byte order mark first (utf8.decode drops it), then the header.
    expect(savedBytes!.take(3), <int>[0xEF, 0xBB, 0xBF]);
    expect(lines.first.replaceFirst('\uFEFF', ''), 'Time,Person,Computer,What,Kind,Details,Address');
    expect(lines, hasLength(5)); // the header, three entries, the empty end
    expect(lines[1], contains('José Müller,WIN-DESKTOP,José Müller connected to WIN-DESKTOP,connect,,203.0.113.9'));
    expect(lines[3], contains(",'=cmd,"));
  });

  testWidgets('JSON and Everything, chosen', (t) async {
    final asked = <Map<String, String>>[];
    String? text;
    await open(
      t,
      get: (q) async {
        asked.add(q);
        return <String, Object?>{'events': <Object?>[entry(1, 5)], 'more': false};
      },
      save: (bytes, name, {required mime, required typeLabel, required extension}) async {
        text = utf8.decode(bytes);
        expect((name, mime, extension, typeLabel), ('periscope-activity-2026-12-15.json', 'application/json', 'json', 'JSON File'));
        return name;
      },
    );
    await t.tap(find.text('Everything'));
    await t.tap(find.text('JSON'));
    await t.pump();
    expect(find.textContaining('every detail the server keeps'), findsOneWidget);
    await t.tap(find.text('Export').last);
    await t.pumpAndSettle();
    expect(asked.single.containsKey('since'), isFalse);
    final got = jsonDecode(text!) as List;
    expect((got.single as Map)['what'], 'José Müller connected to WIN-DESKTOP');
    expect((got.single as Map)['device_id'], 7);
  });

  testWidgets('the count goes up while it works, and Cancel stops it', (t) async {
    final first = Completer<Map<String, Object?>>();
    final second = Completer<Map<String, Object?>>();
    var calls = 0;
    var saved = false;
    await open(
      t,
      get: (q) => ++calls == 1 ? first.future : second.future,
      save: (bytes, name, {required mime, required typeLabel, required extension}) async {
        saved = true;
        return name;
      },
    );
    await t.tap(find.text('Export').last);
    await t.pump();
    expect(find.text('Exporting...'), findsOneWidget);
    first.complete(<String, Object?>{
      'events': <Object?>[for (var i = 2400; i > 0; i--) entry(i, nowSec - 2400 + i)],
      'more': true,
    });
    await t.pump();
    await t.pump();
    expect(find.text('Exporting 2,400 entries...'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    second.complete(<String, Object?>{'events': <Object?>[], 'more': false});
    await t.pumpAndSettle();
    expect(calls, 2);
    expect(saved, isFalse);
  });

  testWidgets('nothing in that time is said, and nothing is saved', (t) async {
    var saved = false;
    await open(
      t,
      get: (q) async => <String, Object?>{'events': <Object?>[], 'more': false},
      save: (bytes, name, {required mime, required typeLabel, required extension}) async {
        saved = true;
        return name;
      },
    );
    await t.tap(find.text('Export').last);
    await t.pumpAndSettle();
    expect(find.text('Nothing to export: no entries match in that time.'), findsOneWidget);
    expect(saved, isFalse);
  });

  testWidgets('a failure says why, and Try Again tries again', (t) async {
    var calls = 0;
    var saved = false;
    await open(
      t,
      get: (q) async {
        if (++calls == 1) throw const ServerException('The server is busy.');
        return <String, Object?>{'events': <Object?>[entry(1, nowSec)], 'more': false};
      },
      save: (bytes, name, {required mime, required typeLabel, required extension}) async {
        saved = true;
        return name;
      },
    );
    await t.tap(find.text('Export').last);
    await t.pumpAndSettle();
    expect(find.text("Couldn't export Activity: The server is busy."), findsOneWidget);
    await t.tap(find.text('Try Again'));
    await t.pumpAndSettle();
    expect((calls, saved), (2, true));
  });

  testWidgets("a file that can't be written says so, with Try Again", (t) async {
    await open(
      t,
      get: (q) async => <String, Object?>{'events': <Object?>[entry(1, nowSec)], 'more': false},
      save: (bytes, name, {required mime, required typeLabel, required extension}) async =>
          throw const FileSystemException('read-only'),
    );
    await t.tap(find.text('Export').last);
    await t.pumpAndSettle();
    expect(find.text("Couldn't save the file."), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
  });

  testWidgets("an older server, asked for a member's own computer, says to update it", (t) async {
    await open(
      t,
      filter: const ExportFilter(device: 7),
      computer: 'WIN-DESKTOP',
      get: (q) async => throw const ServerException('Only an admin can do that.', status: 403),
      save: (bytes, name, {required mime, required typeLabel, required extension}) async => name,
    );
    await t.tap(find.text('Export').last);
    await t.pumpAndSettle();
    expect(find.text("Update the server to export a computer's Activity."), findsOneWidget);
  });

  testWidgets('a blank name is no name: the plain title, as the web', (t) async {
    await open(
      t,
      computer: '  ',
      get: (q) async => <String, Object?>{'events': <Object?>[], 'more': false},
      save: (bytes, name, {required mime, required typeLabel, required extension}) async => name,
    );
    expect(find.text('Export Activity'), findsOneWidget);
    expect(find.textContaining('Export Activity for'), findsNothing);
  });
}
