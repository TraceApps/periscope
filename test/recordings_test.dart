// Recordings kept on the server: the shared wording cases
// (design/recording-cases.json, also run by the web console's
// tests/recordings.test.mjs), then the Recordings list and a recording's
// page against a fake server.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/server/manage/events.dart';
import 'package:periscope/features/server/manage/recordings.dart';
import 'package:periscope/features/server/manage/recordings_screen.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/session/session_media.dart' show RecordedBadge, RecordingBadge;
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues(<String, String>{}));
  final l = lookupAppLocalizations(const Locale('en'));
  final cases = jsonDecode(File('design/recording-cases.json').readAsStringSync()) as Map<String, Object?>;
  List<Map<String, Object?>> casesOf(String name) => <Map<String, Object?>>[
    for (final c in cases[name]! as List) (c as Map).cast<String, Object?>(),
  ];

  group('shared cases', () {
    test('notes', () {
      for (final c in casesOf('notes')) {
        final r = (c['recording']! as Map).cast<String, Object?>();
        expect(recordingNoteKeys(r), c['keys'], reason: '$r');
        expect(recordingNotes(l, r), hasLength((c['keys']! as List).length));
      }
    });
    test('people', () {
      for (final c in casesOf('people')) {
        expect(peopleLine(c['in']! as List, c['vouched'] as List?, l.recordingPersonUnconfirmed), c['out'], reason: '${c['in']}');
      }
      expect(anyUnconfirmed(<String>['Pat'], <String>[]), isTrue);
      expect(anyUnconfirmed(<String>['Pat'], null), isFalse);
    });
    test('facts', () {
      for (final c in casesOf('facts')) {
        expect(factKeys((c['recording']! as Map).cast<String, Object?>()), c['keys'], reason: '${c['recording']}');
      }
    });
    test('pruned', () {
      for (final c in casesOf('pruned')) {
        final d = (c['detail']! as Map).cast<String, Object?>();
        expect(prunedArgs(d).key, c['key']);
        final e = describeEvent(l, <String, Object?>{'kind': 'recordings_pruned', 'detail': d});
        expect(e.text, c['line']);
      }
    });
    test('plurals and the other recording entries read as the web console\'s', () {
      String line(String kind, Map<String, Object?> d) => describeEvent(l, <String, Object?>{'kind': kind, 'actor': 'Ada', 'device': 'Desk', 'detail': d}).text;
      expect(line('recordings_kept', <String, Object?>{'days': 14, 'gb': 50}), 'Ada set recordings to be kept 14 days, within 50 GB');
      expect(line('recordings_kept', <String, Object?>{'days': 1, 'gb': 50}), 'Ada set recordings to be kept 1 day, within 50 GB');
      expect(l.recordingsIntro(1, '10 GB'), 'Sessions recorded by their computers, kept 1 day and within 10 GB.');
    });
    test('codec', () {
      for (final c in casesOf('codec')) {
        expect(codecLabel(c['in']), c['out']);
      }
    });
    test('playable', () {
      for (final c in casesOf('playable')) {
        expect(playable(c['codec'], h265: c['h265']! as bool), c['out'], reason: '$c');
      }
    });
    test('activity', () {
      for (final c in casesOf('activity')) {
        final d = (c['detail']! as Map).cast<String, Object?>();
        final a = savedArgs(l, d);
        expect(a.key, c['key'], reason: '$d');
        if (c['key'] == 'evRecordingNotKept') {
          expect(a.why, c['why']);
        } else {
          expect(a.length, c['length']);
          expect(a.size, c['size']);
          expect(a.people, c['people']);
        }
        // Activity says it, its parts in the words.
        final said = describeEvent(l, <String, Object?>{'kind': 'recording_saved', 'detail': d, 'device': 'Desk'}).text;
        expect(said, contains('Desk'));
        if (a.key != 'evRecordingNotKept') expect(said, contains(a.size));
        // Nobody named: no dangling "with".
        expect(said.trimRight().endsWith('with'), isFalse, reason: said);
      }
    });
  });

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
    'people': <String>['Sam Rivera (Chrome on Linux)', 'Kim Lee (Periscope for Android)', 'Sam Rivera (Periscope for Linux)'],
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
    'seconds': 45,
    'size': 5242880,
    'received': 5242880,
    'people': <String>['Pat'],
    'cut': 'restarted',
    'part': 2,
    'sound': false,
  };
  final arriving = <String, Object?>{...desk, 'id': 5, 'state': 'arriving', 'size': 1000, 'received': 420};

  Future<(PeriscopeServer, List<http.BaseRequest>)> server(
    WidgetTester tester, {
    bool empty = false,
    bool fail = false,
    bool admin = true,
    Map<String, Object?>? extra,
  }) async {
    final hits = <http.BaseRequest>[];
    final s = (await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('periscope-recordings');
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      final s = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: MockClient((r) async {
          hits.add(r);
          final json = <String, String>{'content-type': 'application/json'};
          if (r.url.path == '/api/me') return http.Response('{"username":"rig","name":"Sam Rivera","role":"admin"}', 200, headers: json);
          if (r.url.path == '/api/devices') return http.Response('{"devices":[]}', 200, headers: json);
          if (fail && r.url.path.startsWith('/api/recordings')) {
            return http.Response('{"error":"database is locked"}', 500, headers: json);
          }
          if (r.method == 'GET' && r.url.path == '/api/recordings') {
            final q = r.url.queryParameters;
            final all = empty ? <Object?>[] : <Object?>[arriving, desk, laptop, ?extra];
            final list = <Object?>[
              for (final x in all)
                if ((q['device'] == null || '${(x! as Map)['device_id']}' == q['device']) &&
                    (q['person'] == null || peopleLine((x! as Map)['people'] as List).split(', ').contains(q['person'])))
                  x,
            ];
            return http.Response(
              jsonEncode(<String, Object?>{
                'recordings': list,
                'more': false,
                'computers': <Object?>[
                  <String, Object?>{'id': 1, 'name': 'Desk'},
                  <String, Object?>{'id': 2, 'name': 'Laptop'},
                ],
                'people': <String>['Sam Rivera', 'Kim Lee', 'Pat', 'Nobody'],
                'keep_days': 30,
                'most_gb': 100,
                'used': 152043520,
                'on': true,
                'may_delete': admin,
              }),
              200,
              headers: json,
            );
          }
          if (r.method == 'GET' && RegExp(r'^/api/recordings/\d+$').hasMatch(r.url.path)) {
            final id = int.parse(r.url.pathSegments.last);
            final hit = <Map<String, Object?>>[arriving, desk, laptop].where((x) => x['id'] == id).firstOrNull;
            if (empty || hit == null) return http.Response('{"error":"That recording isn\'t there."}', 404, headers: json);
            return http.Response(jsonEncode(<String, Object?>{...hit, 'may_delete': admin}), 200, headers: json);
          }
          if (r.method == 'POST' && r.url.path == '/api/recordings/3/play') {
            return http.Response('{"url":"/api/recordings/3/video?t=abc","size":146800640}', 200, headers: json);
          }
          if (r.method == 'DELETE' && r.url.path == '/api/recordings/3') return http.Response('{}', 200, headers: json);
          if (r.url.path == '/api/recordings/3/video') {
            return http.Response.bytes(List<int>.filled(4096, 7), 200, headers: <String, String>{'content-type': 'video/mp4'});
          }
          return http.Response('{}', 200, headers: json);
        }),
      );
      await s.load();
      await s.signInWithToken('http://srv', 't0k3n');
      return s;
    }))!;
    return (s, hits);
  }

  Future<void> pump(WidgetTester tester, Widget screen, {Size size = const Size(1200, 1400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = (screen as dynamic).server as PeriscopeServer;
    final dir = Directory.systemTemp.createTempSync('periscope-recordings-scope');
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(hosts.load);
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: s.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: s,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: screen,
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('the list: computer and system, people once each, Part 2, '
      'cut short, arriving, then when, length and size', (tester) async {
    final (s, _) = await server(tester);
    await pump(tester, RecordingsScreen(server: s, backLabel: 'Activity'));
    expect(find.text('Recordings'), findsWidgets);
    expect(find.text('Sessions recorded by their computers, kept 30 days and within 100 GB.'), findsOneWidget);
    expect(find.text('Sam Rivera, Kim Lee'), findsNWidgets(2));
    expect(find.text('Pat'), findsOneWidget);
    expect(find.text('Part 2'), findsOneWidget);
    expect(find.text('Part 1'), findsNothing);
    expect(find.text(l.recordingCutRestarted), findsOneWidget);
    expect(find.text('Arriving from the computer, 42%'), findsOneWidget);
    expect(find.text('13 min, 140 MB'), findsOneWidget);
    expect(find.text('45 s, 5.0 MB'), findsOneWidget);
    expect(find.textContaining('Windows 11'), findsWidgets);
  });

  testWidgets('a phone: when, length and size under each', (tester) async {
    final (s, _) = await server(tester);
    await pump(tester, RecordingsScreen(server: s), size: const Size(400, 1400));
    expect(find.textContaining(', 13 min, 140 MB'), findsOneWidget);
  });

  testWidgets('Computer and Person filters ask the server, and say when '
      'nothing matches', (tester) async {
    final (s, hits) = await server(tester);
    await pump(tester, RecordingsScreen(server: s));
    expect(find.text('All Computers'), findsOneWidget);
    expect(find.text('Everyone'), findsOneWidget);
    await tester.tap(find.text('All Computers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laptop').last);
    await settle(tester);
    expect(hits.last.url.queryParameters['device'], '2');
    expect(find.text('Part 2'), findsOneWidget);
    expect(find.text('Arriving from the computer, 42%'), findsNothing);
    await tester.tap(find.text('Everyone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nobody').last);
    await settle(tester);
    expect(hits.last.url.queryParameters, <String, String>{'device': '2', 'person': 'Nobody'});
    expect(find.text('No recordings match these filters.'), findsOneWidget);
  });

  testWidgets('empty: No Recordings Yet', (tester) async {
    final (s, _) = await server(tester, empty: true);
    await pump(tester, RecordingsScreen(server: s));
    expect(find.text('No Recordings Yet'), findsOneWidget);
  });

  testWidgets('a failed load says why, with Try Again', (tester) async {
    final (s, _) = await server(tester, fail: true);
    await pump(tester, RecordingsScreen(server: s));
    expect(find.textContaining('database is locked'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
  });

  testWidgets('a recording: its facts, and Play opens the device\'s player', (tester) async {
    final (s, hits) = await server(tester);
    final opened = <Uri>[];
    recordingOpener = (u) async {
      opened.add(u);
      return true;
    };
    addTearDown(() => recordingOpener = (_) async => false);
    await pump(tester, RecordingScreen(id: 3, recording: desk, mayDelete: true, server: s));
    for (final f in <String>['People', 'Started', 'Length', 'Size', 'Picture', 'Sound']) {
      expect(find.text(f), findsOneWidget, reason: f);
    }
    expect(find.text('Sam Rivera, Kim Lee'), findsOneWidget);
    expect(find.text('H.264 at 1920 × 1080'), findsOneWidget);
    expect(find.text(l.recordingSoundYes), findsOneWidget);
    expect(find.text(l.recordingPlayApp), findsOneWidget);
    await tester.tap(find.text('Play'));
    await settle(tester);
    expect(hits.any((r) => r.method == 'POST' && r.url.path == '/api/recordings/3/play'), isTrue);
    expect(opened.single.toString(), 'http://srv/api/recordings/3/video?t=abc');

  });

  testWidgets('Delete asks first (Cancel first, Delete last), then the '
      'list goes without it', (tester) async {
    final (s, hits) = await server(tester);
    await pump(tester, RecordingsScreen(server: s));
    await tester.tap(find.text('13 min, 140 MB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Recording?'), findsOneWidget);
    expect(
      tester.getTopLeft(find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel'))).dx,
      lessThan(tester.getTopLeft(find.descendant(of: find.byType(AlertDialog), matching: find.text('Delete'))).dx),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(hits.where((r) => r.method == 'DELETE'), isEmpty);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Delete')));
    await settle(tester);
    expect(hits.where((r) => r.method == 'DELETE').single.url.path, '/api/recordings/3');
    expect(find.text('Recording deleted'), findsOneWidget);
    expect(find.text('13 min, 140 MB'), findsNothing);
    expect(find.text('45 s, 5.0 MB'), findsOneWidget);
  });

  testWidgets('cut short and part 2: said; no Delete without the right', (tester) async {
    final (s, _) = await server(tester, admin: false);
    await pump(tester, RecordingScreen(id: 4, recording: laptop, mayDelete: false, server: s));
    expect(find.text(l.recordingCutRestarted), findsOneWidget);
    expect(find.textContaining('Part 2'), findsOneWidget);
    expect(find.text(l.recordingSoundNo), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('arriving: how far it\'s come, nothing to play yet', (tester) async {
    final (s, _) = await server(tester);
    await pump(tester, RecordingScreen(id: 5, recording: arriving, mayDelete: true, server: s));
    expect(find.text('Arriving from the computer, 42%'), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(find.text('Download'), findsNothing);
  });

  testWidgets('from Activity: asked for by its id, may_delete with it', (tester) async {
    final (s, hits) = await server(tester);
    await pump(tester, RecordingScreen(id: 3, server: s));
    expect(hits.where((r) => r.url.path == '/api/recordings/3' && r.method == 'GET'), hasLength(1));
    expect(find.text('Desk'), findsWidgets);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('from Activity, gone (deleted or past keeping): not found, '
      'not an error', (tester) async {
    final (s, _) = await server(tester);
    await pump(tester, RecordingScreen(id: 99, server: s));
    expect(find.text('Try Again'), findsNothing);
    expect(find.text(l.recordingGoneTitle), findsOneWidget);
    expect(find.text(l.recordingGoneBody), findsOneWidget);
    expect(find.text(l.recordingsNoMatch), findsNothing);
  });

  testWidgets('one nothing could be kept of: only the facts it has, no 0 B, '
      'no 0 x 0, no sound', (tester) async {
    final (s, _) = await server(tester);
    final none = <String, Object?>{...desk, 'id': 6, 'state': 'empty', 'size': 0, 'seconds': 0, 'width': 0, 'height': 0, 'people': <String>[], 'cut': 'disk_full', 'sound': false};
    await pump(tester, RecordingScreen(id: 6, recording: none, mayDelete: true, server: s));
    expect(find.text('Started'), findsOneWidget);
    for (final f in <String>['People', 'Length', 'Size', 'Picture', 'Sound']) {
      expect(find.text(f), findsNothing, reason: f);
    }
    expect(find.textContaining('0 B'), findsNothing);
    expect(find.text(l.recordingNotKept), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('the list says no 0 B for one nothing could be kept of', (tester) async {
    final (s, _) = await server(tester, extra: <String, Object?>{...desk, 'id': 6, 'state': 'empty', 'size': 0, 'seconds': 0, 'computer': 'Den', 'cut': 'disk_full'});
    await pump(tester, RecordingsScreen(server: s));
    expect(find.textContaining(RegExp(r'\b0 B\b')), findsNothing);
    expect(find.textContaining(RegExp(r'\b0 s\b')), findsNothing);
  });

  testWidgets('people the server didn\'t let in are said to be unconfirmed, '
      'and why', (tester) async {
    final (s, _) = await server(tester);
    final mixed = <String, Object?>{...desk, 'people': <String>['Sam Rivera (Chrome on Linux)', 'Pat'], 'vouched': <String>['Sam Rivera (Chrome on Linux)']};
    await pump(tester, RecordingScreen(id: 3, recording: mixed, server: s));
    expect(find.text('Sam Rivera, Pat (unconfirmed)'), findsOneWidget);
    expect(find.text(l.recordingPeopleUnconfirmedHint), findsOneWidget);
    // All let in: nothing more said.
    await pump(tester, RecordingScreen(key: UniqueKey(), id: 3, recording: <String, Object?>{...mixed, 'vouched': <String>['Sam Rivera (Chrome on Linux)', 'Pat']}, server: s));
    expect(find.text(l.recordingPeopleUnconfirmedHint), findsNothing);
  });

  testWidgets('Play that fails says why under the player, as the web\'s', (tester) async {
    final (s, _) = await server(tester);
    recordingOpener = (u) async => false;
    addTearDown(() => recordingOpener = (_) async => false);
    await pump(tester, RecordingScreen(id: 3, recording: desk, server: s));
    await tester.tap(find.byKey(const ValueKey<String>('recording-play')));
    await settle(tester);
    expect(find.text(l.recordingPlayFailed(l.recordingPlayApp)), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('arriving: the list and the recording are looked at again '
      'while they\'re in view', (tester) async {
    recordingsRefresh = const Duration(milliseconds: 200);
    addTearDown(() => recordingsRefresh = const Duration(seconds: 10));
    final (s, hits) = await server(tester);
    await pump(tester, RecordingsScreen(server: s));
    int lists() => hits.where((r) => r.method == 'GET' && r.url.path == '/api/recordings').length;
    final before = lists();
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(lists(), greaterThan(before));
    await pump(tester, RecordingScreen(id: 5, recording: arriving, server: s));
    int ones() => hits.where((r) => r.method == 'GET' && r.url.path == '/api/recordings/5').length;
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(ones(), greaterThan(0));
    // Nothing arriving: nothing asked again.
    await pump(tester, RecordingScreen(id: 3, recording: desk, server: s));
    final steady = hits.length;
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(hits.length, steady);
  });

  testWidgets('Download saves it, named for the computer and when', (tester) async {
    final (s, _) = await server(tester);
    final kept = <(String, int)>[];
    recordingKeeper = (context, temp, name) async {
      kept.add((name, temp.lengthSync()));
      return '/tmp/$name';
    };
    addTearDown(() => recordingKeeper = (_, _, _) async => null);
    await pump(tester, RecordingScreen(id: 3, recording: desk, server: s));
    await tester.tap(find.text('Download'));
    await settle(tester);
    expect(kept.single.$1, startsWith('Desk '));
    expect(kept.single.$1, endsWith('.mp4'));
    expect(kept.single.$2, 4096);
  });

  testWidgets('a session recorded on the server: the Recorded pill, what it '
      'means on hover', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: const Scaffold(
          body: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[RecordedBadge(), RecordingBadge(elapsed: Duration(seconds: 5))],
          ),
        ),
      ),
    );
    expect(find.text('Recorded'), findsOneWidget);
    expect(find.text('Recording 0:05'), findsOneWidget);
    expect(find.byTooltip(l.sessionRecordedTip), findsOneWidget);
    expect(find.bySemanticsLabel(l.sessionRecordedTip), findsOneWidget);
  });

  test('the session screen shows the pill from the agent\'s about, says it '
      'once, and says when the agent is too old to record', () {
    final src = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
    expect(src, contains(':final recorded,'));
    expect(src, contains('child: const RecordedBadge()'));
    expect(src, contains('sessionRecordedTip'));
    expect(src, contains("recordedFor(device.id) == 'older'"));
    expect(src, contains('sessionRecordedOlder(_host.label)'));
  });
}
