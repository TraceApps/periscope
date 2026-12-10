import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/widgets/ps_select.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/manage/computer_screen.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// A server with one sleeping computer, Laptop, that comes online after
/// [upAfter] checks of it once woken; its wake goes straight to the
/// computer's address (`unicast`).
class _Fake {
  _Fake({
    this.upAfter = 1 << 30,
    this.lastSeen = 1790000000,
    this.temporary = false,
  });

  final int upAfter;
  final int lastSeen;

  /// A help session's computer rather than one installed for good.
  final bool temporary;

  /// The DELETE requests it was sent, query and all.
  final List<Uri> deletes = <Uri>[];
  final List<String> wakes = <String>[];
  int checks = 0;

  /// Its Wake Through, and the bodies it was set with.
  String? wakeVia;
  final List<Object?> wakeViaPuts = <Object?>[];

  /// The next wake is refused with this (status, sentence), once.
  (int, String)? refuseWake;

  /// It came online by itself just as it was woken (the server's 409
  /// "already on").
  bool cameUp = false;

  bool get online => cameUp || (wakes.isNotEmpty && checks >= upAfter);

  Map<String, Object?> get laptop => <String, Object?>{
    'id': 2,
    'name': 'Laptop',
    'owner': 'Jay',
    'owner_id': 1,
    'group': '',
    'tags': <String>[],
    'about': <String, Object?>{'id': 'arch', 'name': 'Arch Linux'},
    'fingerprint': 'AB:CD',
    'mine': true,
    'manage': true,
    'temporary': temporary,
    'agent': 'current',
    'online': online,
    'viewer': null,
    'last_seen': lastSeen,
    'can_wake': !online,
    'wake_via': wakeVia,
  };

  late final MockClient client = MockClient((r) async {
    final json = <String, String>{'content-type': 'application/json'};
    http.Response ok(Object? body) =>
        http.Response(jsonEncode(body), 200, headers: json);
    switch ((r.method, r.url.path)) {
      case ('GET', '/api/setup'):
        return ok({'needed': false, 'name': 'Home Lab'});
      case ('GET', '/api/me'):
        return ok({'id': 1, 'name': 'Jay', 'username': 'jay', 'role': 'admin'});
      case ('GET', '/api/devices'):
        return ok({
          'devices': [laptop],
        });
      case ('GET', '/api/devices/2'):
        if (wakes.isNotEmpty) checks++;
        return ok({
          ...laptop,
          'machine': {
            'addresses': [
              {
                'network': 'eno1',
                'address': '192.0.2.5',
                'kind': 'wired',
                'mac': 'aa:bb:cc:dd:ee:ff',
              },
            ],
          },
          'address': '192.0.2.2',
          'notes': '',
          'diagnostics_until': null,
          'shared_names': <String>[],
          'history': <Object>[],
        });
      case ('POST', '/api/devices/2/wake'):
        wakes.add(r.body);
        if (refuseWake case (final status, final error)) {
          refuseWake = null;
          if (status == 409) cameUp = true;
          return http.Response(
            jsonEncode({'error': error}),
            status,
            headers: json,
          );
        }
        return ok({'ok': true, 'unicast': true});
      case ('DELETE', '/api/devices/2'):
        deletes.add(r.url);
        return ok({'ok': true});
      case ('PUT', '/api/devices/2/wake-via'):
        final body = jsonDecode(r.body) as Map;
        wakeViaPuts.add(body);
        wakeVia = body['via'] as String?;
        return ok({'ok': true, 'wake_via': wakeVia});
    }
    return http.Response('{"error":"Not found."}', 404, headers: json);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-server-wake');
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'server.token': 't0k3n',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<SessionManager> open(
    WidgetTester tester,
    _Fake fake, {
    HostStore? hosts,
  }) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setConfirmBeforeWake(true);
      await settings.setServerAccount(
        url: 'http://srv',
        username: 'jay',
        name: 'Jay',
      );
      final s = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: fake.client,
      );
      await s.load();
      await s.signInWithToken('http://srv', 't0k3n');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return s;
    });
    final sessions = SessionManager();
    await tester.pumpWidget(
      AppScope(
        hosts: hosts ?? HostStore(directoryOverride: dir),
        settings: server!.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: sessions,
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const ComputerScreen(2),
        ),
      ),
    );
    await settle(tester);
    return sessions;
  }

  /// Wake and Connect (the page's way in while it's asleep), then the
  /// question Settings > Confirm Before Waking asks.
  Future<void> wake(WidgetTester tester, _Fake fake) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Wake and Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Wake and Connect?'), findsOneWidget);
    expect(fake.wakes, isEmpty);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Wake and Connect').last,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('asks, waits in the dialog, and times out with the '
      'address caveat when it went straight to the address', (tester) async {
    final fake = _Fake();
    await open(tester, fake);
    await wake(tester, fake);
    expect(find.text('Waking Laptop'), findsOneWidget);
    expect(
      find.text('Waiting for Laptop to come online. 1 wake sent, 0:00 so far.'),
      findsOneWidget,
    );
    expect(fake.wakes.single, isEmpty);

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    // The resend tells the server not to write it to Activity again.
    expect(fake.wakes, hasLength(2));
    expect(jsonDecode(fake.wakes[1]), {'again': true});
    expect(find.textContaining('2 wakes sent'), findsOneWidget);

    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.text('Laptop Did Not Answer'), findsOneWidget);
    expect(find.textContaining('forgotten its address'), findsOneWidget);
    // Worded for a computer, with the check its page has beside it.
    expect(
      find.textContaining('If the computer is on another network'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Check From the Network'),
      ),
      findsOneWidget,
    );
    expect(find.text('Keep Trying'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets("a wake the server couldn't send says why, and Try Again "
      'sends it again', (tester) async {
    final fake = _Fake()..refuseWake = (502, "Couldn't sign in to Router.");
    await open(tester, fake);
    await wake(tester, fake);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("Couldn't Send the Wake"), findsOneWidget);
    expect(find.text("Couldn't sign in to Router."), findsOneWidget);
    expect(fake.wakes, hasLength(1));
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Try Again'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.wakes, hasLength(2));
    expect(find.text('Waking Laptop'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
  });

  testWidgets('a computer that came on just as it was woken is awake, not '
      'a failed wake', (tester) async {
    final fake = _Fake()..refuseWake = (409, 'Laptop is already on.');
    await open(tester, fake);
    await wake(tester, fake);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Couldn't Send the Wake"), findsNothing);
    expect(find.text('Laptop Is Awake'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('off and wakeable, a server computer is asleep, not offline', (
    tester,
  ) async {
    final fake = _Fake();
    await open(tester, fake);
    final server = AppScope.of(tester.element(find.byType(ComputerScreen)))
        .server!;
    final laptop = server.hosts.firstWhere((h) => h.label == 'Laptop');
    expect(server.statusOf(laptop), Reachability.sleeping);
  });

  testWidgets('Wake Through lists the SSH hosts here and saves the choice', (
    tester,
  ) async {
    final fake = _Fake();
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await hosts.add(
        label: 'Router',
        address: '192.0.2.1',
        protocol: Protocol.ssh,
        username: 'admin',
      );
      await hosts.add(
        label: 'Desk',
        address: '192.0.2.9',
        protocol: Protocol.rdp,
      );
    });
    final router = hosts.hosts.firstWhere((h) => h.label == 'Router');
    await open(tester, fake, hosts: hosts);
    expect(find.text('Wake Through'), findsOneWidget);
    await tester.ensureVisible(find.text('Wake Through'));
    await tester.pump();
    // The choice, boxed, and what Automatic means under it.
    expect(find.text('Automatic'), findsOneWidget);
    expect(
      find.textContaining('Automatic wakes it through a Periscope agent'),
      findsOneWidget,
    );
    await tester.tap(find.byType(PsSelect<String?>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Only its SSH hosts.
    expect(find.text('Desk (SSH)'), findsNothing);
    await tester.tap(find.text('Router (SSH)').last);
    await tester.pump();
    await settle(tester);
    expect(fake.wakeViaPuts.single, {'via': router.id});
    expect(find.text('Saved.'), findsOneWidget);
    expect(find.text('Router (SSH)'), findsOneWidget);

    // Back to the automatic choice: null clears it.
    await tester.tap(find.byType(PsSelect<String?>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Automatic').last);
    await tester.pump();
    await settle(tester);
    expect(fake.wakeViaPuts.last, {'via': null});
    expect(fake.wakeVia, isNull);
  });

  testWidgets('Wake and Connect opens its desktop as soon as it is up', (
    tester,
  ) async {
    final fake = _Fake(upAfter: 2);
    final sessions = await open(tester, fake);
    await wake(tester, fake);
    expect(find.text('Waking Laptop'), findsOneWidget);
    expect(sessions.sessions, isEmpty);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    await tester.pump();
    expect(find.text('Laptop Is Awake'), findsOneWidget);
    expect(find.text('Connecting now.'), findsOneWidget);
    // Nothing to press: it connects by itself.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(sessions.sessions.single.host.id, 'server:2');
    expect(sessions.sessions.single.kind, SessionKind.desktop);
  });

  testWidgets('Cancel while waiting connects to nothing', (tester) async {
    final fake = _Fake(upAfter: 4);
    final sessions = await open(tester, fake);
    await wake(tester, fake);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Waking Laptop'), findsNothing);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(sessions.sessions, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('asleep, it says how long ago it was last on, in words', (
    tester,
  ) async {
    final ago = DateTime.now().subtract(const Duration(minutes: 16));
    await open(tester, _Fake(lastSeen: ago.millisecondsSinceEpoch ~/ 1000));
    expect(find.text('Asleep, last seen 16 min ago'), findsOneWidget);
  });

  testWidgets('ending a help session asks without offering to uninstall', (
    tester,
  ) async {
    final fake = _Fake(temporary: true);
    await open(tester, fake);
    final end = find.widgetWithText(FilledButton, 'End Help Session');
    await tester.ensureVisible(end);
    await tester.pump();
    await tester.tap(end);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('End the Help Session with Laptop?'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'End Session'));
    await settle(tester);
    expect(fake.deletes.single.queryParameters, isEmpty);
  });
}
