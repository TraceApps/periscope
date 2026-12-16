// Export Activity's dialog, for design review: its choices, working (the
// count going up), nothing to export, and a failure with Try Again, on a
// phone and a desktop, light and dark (see harness.dart).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/activity_export.dart';
import 'package:periscope/features/server/manage/activity_export_dialog.dart';
import 'package:periscope/features/server/periscope_server.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  Map<String, Object?> entry(int id) => <String, Object?>{
    'id': id,
    'at': 1797327000 - id,
    'actor': 'José Müller',
    'kind': 'connect',
    'device_id': 7,
    'device': 'WIN-DESKTOP',
    'detail': <String, Object?>{},
    'ip': '203.0.113.9',
  };

  final states = <String, Future<Map<String, Object?>> Function(int call)>{
    'choose': (_) async => <String, Object?>{'events': <Object?>[], 'more': false},
    // The first page in, the next one never answering: "Exporting 1,000
    // entries...".
    'working': (call) => call == 1
        ? Future<Map<String, Object?>>.value(<String, Object?>{
            'events': <Object?>[for (var i = 1; i <= 1000; i++) entry(i)],
            'more': true,
          })
        : Completer<Map<String, Object?>>().future,
    'none': (_) async => <String, Object?>{'events': <Object?>[], 'more': false},
    'error': (_) async => throw const ServerException("Couldn't reach the server."),
  };

  for (final device in <Device>[Device.phone, Device.desktop]) {
    for (final b in Brightness.values) {
      for (final MapEntry(key: state, value: answer) in states.entries) {
        testWidgets('export $state ${device.name} ${b.name}', (tester) async {
          final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
          var calls = 0;
          await shot(
            tester,
            'activity_export_$state',
            Scaffold(
              body: ExportActivityDialog(
                filter: const ExportFilter(),
                computer: state == 'choose' ? null : 'WIN-DESKTOP',
                get: (_) => answer(++calls),
                save: (bytes, name, {required mime, required typeLabel, required extension}) async => name,
                now: DateTime(2026, 12, 15, 9, 30),
              ),
            ),
            scope: scope,
            device: device,
            brightness: b,
            then: state == 'choose'
                ? null
                : (t) async {
                    await t.tap(find.text('Export').last);
                    await t.pump();
                    await t.pump();
                  },
          );
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(minutes: 1));
        });
      }
    }
  }
}
