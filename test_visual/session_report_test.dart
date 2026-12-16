// Session Reports, for design review: the list (full, empty, failed), a
// report (the shared fixture, design/help-report-cases.json, and its Technical
// Log open), one whose computer part never came, and one that couldn't
// load, on a phone and a desktop, light and dark (see harness.dart).
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/server/manage/help_reports_screen.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  final cases = jsonDecode(File('design/help-report-cases.json').readAsStringSync()) as Map<String, Object?>;
  final report = (cases['report']! as Map).cast<String, Object?>();
  final missing = <String, Object?>{
    ...report,
    'id': 8,
    'how': 'lost',
    'ended_by': null,
    'source': 'missing',
    'timeline': <Object?>[for (final e in report['timeline']! as List) if ((e as Map)['type'] == 'event') e],
    'log': '',
    'counts': <String, Object?>{'messages': 0, 'files': 0, 'denied': 0},
    'clipboard': <String, Object?>{'to': 0, 'from': 0},
  };
  Map<String, Object?> row(Map<String, Object?> r, List<String> helpers) => <String, Object?>{
    'id': r['id'],
    'computer': r['computer'],
    'os': r['os'],
    'helper': r['helper'],
    'helpers': helpers,
    'started': r['started'],
    'ended': r['ended'],
    'seconds': r['seconds'],
    'how': r['how'],
    'ended_by': r['ended_by'],
    'source': r['source'],
  };
  final list = <String, Object?>{
    'reports': <Object?>[row(missing, <String>['Sam Rivera']), row(report, <String>['Sam Rivera', 'Kim Lee'])],
    'more': false,
    'keep_days': 90,
  };

  Future<PeriscopeServer> server(WidgetTester tester, {bool empty = false, bool fail = false}) async =>
      (await tester.runAsync(() async {
        final dir = Directory.systemTemp.createTempSync('periscope-shots-report');
        final settings = SettingsStore(directoryOverride: dir);
        await settings.load();
        final s = PeriscopeServer(
          settings: settings,
          vault: Vault(),
          client: MockClient((r) async {
            if (r.url.path == '/api/me') return http.Response('{"username":"rig","name":"Sam Rivera","role":"admin"}', 200);
            if (r.url.path == '/api/devices') return http.Response('{"devices":[]}', 200);
            if (fail && r.url.path.startsWith('/api/help-reports')) return http.Response('{"error":"Couldn\'t reach the server."}', 502);
            if (r.url.path == '/api/help-reports') {
              return http.Response(jsonEncode(empty ? <String, Object?>{'reports': <Object?>[], 'more': false, 'keep_days': 90} : list), 200);
            }
            if (r.url.path == '/api/help-reports/${report['id']}') return http.Response(jsonEncode(report), 200);
            if (r.url.path == '/api/help-reports/8') return http.Response(jsonEncode(missing), 200);
            return http.Response('{}', 200);
          }),
        );
        await s.load();
        await s.signInWithToken('http://srv', 't0k3n');
        return s;
      }))!;

  for (final device in <Device>[Device.phone, Device.desktop]) {
    for (final b in Brightness.values) {
      testWidgets('reports list ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'help_reports_list', HelpReportsScreen(server: s, backLabel: 'Computers'), scope: scope, device: device, brightness: b);
      });
      testWidgets('reports empty ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester, empty: true);
        await shot(tester, 'help_reports_empty', HelpReportsScreen(server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('reports error ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester, fail: true);
        await shot(tester, 'help_reports_error', HelpReportsScreen(server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('report ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'help_report', HelpReportScreen(id: report['id']! as int, server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('report log open ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(
          tester,
          'help_report_log',
          HelpReportScreen(id: report['id']! as int, server: s),
          scope: scope,
          device: device,
          brightness: b,
          then: (t) async {
            await t.scrollUntilVisible(find.text('Technical Log'), 400, scrollable: find.byType(Scrollable).first);
            await t.tap(find.text('Technical Log'));
            await t.pump(const Duration(seconds: 1));
            await t.scrollUntilVisible(find.text('Copy'), 400, scrollable: find.byType(Scrollable).first);
          },
        );
      });
      testWidgets('report missing ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'help_report_missing', HelpReportScreen(id: 8, server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('report error ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester, fail: true);
        await shot(tester, 'help_report_error', HelpReportScreen(id: 8, server: s), scope: scope, device: device, brightness: b);
      });
    }
  }
}
