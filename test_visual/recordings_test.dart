// Recordings, for design review: the list (full, filtered to nothing,
// empty, failed) and a recording (kept, cut short as part 2, arriving,
// nothing kept, gone), on a phone and a desktop, light and dark (see
// harness.dart).
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/server/manage/recordings_screen.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';

import 'harness.dart';

void main() {
  setUpAll(loadFonts);

  final desk = <String, Object?>{
    'id': 3,
    'device_id': 1,
    'computer': 'Desk',
    'os': 'Windows 11',
    'started': 1797000000,
    'ended': 1797000754,
    'seconds': 754,
    'size': 146800640,
    'codec': 'h264',
    'width': 1920,
    'height': 1080,
    'sound': true,
    'people': <String>['Sam Rivera (Chrome on Linux)', 'Kim Lee (Periscope for Android)', 'Pat Moss (Firefox on Windows)'],
    'vouched': <String>['Sam Rivera (Chrome on Linux)', 'Kim Lee (Periscope for Android)'],
    'cut': null,
    'part': 1,
    'state': 'kept',
    'received': 146800640,
  };
  final laptop = <String, Object?>{
    ...desk,
    'id': 4,
    'device_id': 2,
    'computer': 'Laptop',
    'os': 'Ubuntu 24.04',
    'started': 1796990000,
    'seconds': 45,
    'size': 5242880,
    'received': 5242880,
    'people': <String>['Pat Moss'],
    'cut': 'restarted',
    'part': 2,
    'sound': false,
  };
  final arriving = <String, Object?>{...desk, 'id': 5, 'started': 1797003000, 'state': 'arriving', 'size': 98566144, 'received': 41397780};
  final empty = <String, Object?>{...laptop, 'id': 2, 'started': 1796980000, 'part': 1, 'state': 'empty', 'cut': 'disk_full', 'size': 0, 'seconds': 0};

  Future<PeriscopeServer> server(WidgetTester tester, {bool none = false, bool fail = false}) async =>
      (await tester.runAsync(() async {
        final dir = Directory.systemTemp.createTempSync('periscope-shots-recordings');
        final settings = SettingsStore(directoryOverride: dir);
        await settings.load();
        final s = PeriscopeServer(
          settings: settings,
          vault: Vault(),
          client: MockClient((r) async {
            if (r.url.path == '/api/me') return http.Response('{"username":"rig","name":"Sam Rivera","role":"admin"}', 200);
            if (r.url.path == '/api/devices') return http.Response('{"devices":[]}', 200);
            if (fail && r.url.path.startsWith('/api/recordings')) return http.Response('{"error":"Couldn\'t reach the server."}', 502);
            if (r.url.path == '/api/recordings/99') return http.Response('{"error":"That recording isn\'t there."}', 404);
            if (r.url.path == '/api/recordings') {
              final filtered = r.url.queryParameters.containsKey('person');
              return http.Response(
                jsonEncode(<String, Object?>{
                  'recordings': none || filtered ? <Object?>[] : <Object?>[arriving, desk, laptop, empty],
                  'more': !none && !filtered,
                  'computers': none ? <Object?>[] : <Object?>[
                    <String, Object?>{'id': 1, 'name': 'Desk'},
                    <String, Object?>{'id': 2, 'name': 'Laptop'},
                  ],
                  'people': none ? <Object?>[] : <String>['Sam Rivera', 'Kim Lee', 'Pat Moss'],
                  'keep_days': 30,
                  'most_gb': 100,
                  'used': 250609664,
                  'on': true,
                  'may_delete': true,
                }),
                200,
              );
            }
            return http.Response('{}', 200);
          }),
        );
        await s.load();
        await s.signInWithToken('http://srv', 't0k3n');
        return s;
      }))!;

  for (final device in <Device>[Device.phone, Device.desktop]) {
    for (final b in Brightness.values) {
      testWidgets('recordings list ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'recordings_list', RecordingsScreen(server: s, backLabel: 'Activity'), scope: scope, device: device, brightness: b);
      });
      testWidgets('recordings no match ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(
          tester,
          'recordings_no_match',
          RecordingsScreen(server: s),
          scope: scope,
          device: device,
          brightness: b,
          then: (t) async {
            await t.tap(find.text('Everyone'));
            await t.pump(const Duration(seconds: 1));
            await t.tap(find.text('Pat Moss').last);
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
            await t.pump(const Duration(seconds: 1));
          },
        );
      });
      testWidgets('recordings empty ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester, none: true);
        await shot(tester, 'recordings_empty', RecordingsScreen(server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('recordings error ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester, fail: true);
        await shot(tester, 'recordings_error', RecordingsScreen(server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('recording ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'recording', RecordingScreen(id: 3, recording: desk, mayDelete: true, server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('recording cut ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'recording_cut', RecordingScreen(id: 4, recording: laptop, mayDelete: false, server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('recording arriving ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'recording_arriving', RecordingScreen(id: 5, recording: arriving, mayDelete: true, server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('recording empty ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'recording_empty', RecordingScreen(id: 2, recording: empty, mayDelete: true, server: s), scope: scope, device: device, brightness: b);
      });
      testWidgets('recording gone ${device.name} ${b.name}', (tester) async {
        final scope = (await tester.runAsync(() => seededScope(empty: true)))!;
        final s = await server(tester);
        await shot(tester, 'recording_gone', RecordingScreen(id: 99, server: s), scope: scope, device: device, brightness: b);
      });
    }
  }
}
