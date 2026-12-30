import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/backup/shared_hosts.dart';
import 'package:periscope/features/backup/sync_service.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/terminal/snippets.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// The server's answers about hosts (shapes from gateway.rs), recording what
/// was sent.
class _Fake {
  final List<(String, String, Object?)> sent = <(String, String, Object?)>[];

  /// What GET /api/hosts/mirror/h1/shares says now.
  Map<String, Object?> shares = <String, Object?>{
    'everyone': false,
    'users': <int>[2],
  };

  static const Map<String, Object?> mine = <String, Object?>{
    'client_id': 'h1',
    'label': 'Desk',
    'protocol': 'ssh',
    'address': '192.0.2.10',
    'port': 22,
    'username': 'jay',
    'group': '',
    'auth': 'auto',
    'options': <String, Object?>{},
    'modified': 1790000000,
  };

  static const Map<String, Object?> sharedAnswer = <String, Object?>{
    'hosts': <Object?>[
      <String, Object?>{
        'id': 7,
        'label': 'Build Box',
        'protocol': 'ssh',
        'address': '192.0.2.20',
        'port': 2222,
        'username': 'ci',
        'group': 'Lab',
        'auth': 'auto',
        'options': <String, Object?>{'quality': 'best'},
        'owner': 'Vic',
      },
      <String, Object?>{
        'id': 3,
        'label': 'Archive',
        'protocol': 'rdp',
        'address': '192.0.2.30',
        'port': 3389,
        'username': '',
        'group': '',
        'auth': 'nla',
        'options': <String, Object?>{},
        'owner': 'Ann',
      },
    ],
    'mine_shared': <String>['h1', 'h3'],
    'mine_shares': <Object?>[
      <String, Object?>{'id': 'h1', 'everyone': false, 'people': 2},
      <String, Object?>{'id': 'h3', 'everyone': true, 'people': 0},
    ],
  };

  /// This person's groups, as GET /api/hosts gives them.
  static const List<Object?> folders = <Object?>[
    <String, Object?>{'name': 'Lab', 'shared': false, 'shared_with': [2, 3]},
    <String, Object?>{'name': 'Office', 'shared': true, 'shared_with': <int>[]},
    <String, Object?>{'name': 'Home', 'shared': false, 'shared_with': <int>[]},
  ];

  late final MockClient client = MockClient((r) async {
    final json = <String, String>{'content-type': 'application/json'};
    http.Response ok(Object? body) =>
        http.Response(jsonEncode(body), 200, headers: json);
    if (r.method != 'GET') {
      sent.add((
        r.method,
        r.url.path,
        r.body.isEmpty ? null : jsonDecode(r.body),
      ));
    }
    switch ((r.method, r.url.path)) {
      case ('GET', '/api/me'):
        return ok({
          'id': 1,
          'name': 'Jay',
          'username': 'jay',
          'role': 'member',
        });
      case ('GET', '/api/setup'):
        return ok({'needed': false, 'name': 'Home Lab'});
      case ('GET', '/api/devices'):
        return ok({'devices': <Object>[]});
      case ('GET', '/api/hosts/mirror'):
        return ok({
          'hosts': [mine],
        });
      case ('PUT', '/api/hosts/mirror'):
        return ok({
          'hosts': [mine],
        });
      case ('GET', '/api/hosts/shared'):
        return ok(sharedAnswer);
      case ('GET', '/api/hosts'):
        return ok({'hosts': <Object>[], 'folders': folders});
      case ('GET', '/api/hosts/mirror/h1/shares'):
        return ok(shares);
      case ('GET', '/api/people/directory'):
        return ok({
          'people': [
            {'id': 1, 'name': 'Jay', 'username': 'jay'},
            {'id': 2, 'name': 'Vic', 'username': 'vic'},
            {'id': 3, 'name': 'Wes', 'username': 'wes'},
          ],
        });
    }
    if (r.method != 'GET') return ok({'ok': true});
    return http.Response('{"error":"Not found."}', 404, headers: json);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-shared');
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'server.token': 't0k3n',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('SharedHosts', () {
    test(
      'reads others\' hosts by owner, in no group, and keeps them',
      () async {
        final store = SharedHosts(directoryOverride: dir);
        store.take(_Fake.sharedAnswer, serverKey: 'https://srv');
        expect(store.shared.map((s) => s.owner), <String>['Ann', 'Vic']);
        final box = store.shared.last.host;
        expect(box.id, 'shared:7');
        expect(box.sharedWithMe, isTrue);
        expect(box.fromServer, isFalse);
        expect(box.label, 'Build Box');
        expect(box.port, 2222);
        expect(box.username, 'ci');
        expect(box.group, isNull);
        expect(store.shared.first.host.authMode, AuthMode.nla);
        expect(store.ownerOf('shared:7'), 'Vic');
        expect(store.isSharedOut('h1'), isTrue);
        // With whom, for the card's "Shared with 2 people" (the web's).
        expect(store.shareOf('h1'), (everyone: false, people: 2));
        expect(store.shareOf('h3'), (everyone: true, people: 0));

        // The cache brings it back for the same server only.
        store.markSharedOut('h2', true, people: 1);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final again = SharedHosts(directoryOverride: dir);
        await again.load(serverKey: 'https://other');
        expect(again.shared, isEmpty);
        await again.load(serverKey: 'https://srv');
        expect(again.shared.map((s) => s.host.label), <String>[
          'Archive',
          'Build Box',
        ]);
        expect(again.isSharedOut('h2'), isTrue);
        expect(again.shareOf('h2'), (everyone: false, people: 1));
        expect(again.shareOf('h3'), (everyone: true, people: 0));
      },
    );

    test('a mirror pass fetches them, and they never join this device\'s '
        'hosts or go back to the server', () async {
      final fake = _Fake();
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setServerAccount(
        url: 'http://srv',
        username: 'jay',
        name: 'Jay',
      );
      final server = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: fake.client,
      );
      await server.load();
      await server.signInWithToken('http://srv', 't0k3n');
      await settings.setSyncWeb(true);
      await settings.setSyncAppSettings(false);
      final hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      final shared = SharedHosts(directoryOverride: dir);
      final vault = Vault();
      final sync = SyncService(
        server: server,
        hosts: hosts,
        keys: KeyStore(vault: vault, directoryOverride: dir),
        snippets: SnippetStore(directoryOverride: dir),
        vault: vault,
        settings: settings,
        directoryOverride: dir,
        shared: shared,
      );
      await sync.syncNow();
      expect(sync.error, isNull);
      expect(hosts.hosts.map((h) => h.id), <String>['h1']);
      expect(shared.shared.map((s) => s.host.id), <String>[
        'shared:3',
        'shared:7',
      ]);
      expect(shared.isMirrored('h1'), isTrue);
      // This person's own groups, shared or not; kept for the next start.
      expect(shared.shareOfGroup('Lab'), (everyone: false, people: 2));
      expect(shared.shareOfGroup('Office'), (everyone: true, people: 0));
      expect(shared.shareOfGroup('Home'), isNull);
      final again = SharedHosts(directoryOverride: dir);
      await again.load(serverKey: settings.serverKey);
      expect(again.shareOfGroup('Lab'), (everyone: false, people: 2));
      // Another pass with a change here: still only this device's own host.
      await hosts.update(hosts.hosts.single.copyWith(label: 'Desk 2'));
      await sync.syncNow();
      final puts = fake.sent.where((s) => s.$2 == '/api/hosts/mirror');
      expect(puts, isNotEmpty);
      for (final p in puts) {
        expect(jsonEncode(p.$3), isNot(contains('shared:')));
        expect(jsonEncode(p.$3), isNot(contains('Build Box')));
      }
      expect(hosts.hosts.map((h) => h.id), <String>['h1']);
      sync.dispose();
    });
  });

  /// The hosts list as it is with a server signed in, the web console's hosts
  /// kept in step, one host of this person's and two shared with them.
  Future<(_Fake, HostStore, SharedHosts)> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _Fake();
    final made = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setServerAccount(
        url: 'http://srv',
        username: 'jay',
        name: 'Jay',
      );
      await settings.setSyncWeb(true);
      await settings.setProbeOnLaunch(false);
      await settings.setShowPreviews(false);
      final s = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: fake.client,
      );
      await s.load();
      await s.signInWithToken('http://srv', 't0k3n');
      final hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      await hosts.restore(<Host>[
        const Host(
          id: 'h1',
          label: 'Desk',
          address: '192.0.2.10',
          protocol: Protocol.ssh,
          port: 22,
          username: 'jay',
        ),
      ]);
      final shared = SharedHosts(directoryOverride: dir)
        ..take(_Fake.sharedAnswer, serverKey: settings.serverKey)
        ..setMirrored(<String>['h1'], serverKey: settings.serverKey);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return (s, hosts, shared);
    });
    final (server, hosts, shared) = made!;
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: server.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        shared: shared,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const HostsScreen(),
        ),
      ),
    );
    await settle(tester);
    return (fake, hosts, shared);
  }

  /// Ends the screen (and its timers) before the test does.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Finder menuOf(String label) => find.descendant(
    of: find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'HostCard',
      ),
    ),
    matching: find.byIcon(PsIcons.dotsThreeVertical),
  );

  testWidgets('a shared group says with whom on its heading', (tester) async {
    final (_, hosts, shared) = await open(tester);
    await tester.runAsync(
      () => hosts.update(hosts.hosts.single.copyWith(group: 'Lab')),
    );
    await settle(tester);
    expect(find.textContaining('Hosts Shared With'), findsNothing);
    shared.markGroupShared('Lab', (everyone: false, people: 2));
    await tester.pumpAndSettle();
    expect(find.text('Hosts Shared With 2'), findsOneWidget);
    // Beside the name on a wide page.
    tester.view.physicalSize = const Size(1200, 1600);
    shared.markGroupShared('Lab', (everyone: true, people: 0));
    await tester.pumpAndSettle();
    final pill = tester.getCenter(find.text('Hosts Shared With Everyone'));
    expect(pill.dy, closeTo(tester.getCenter(find.text('Lab')).dy, 4));
    shared.markGroupShared('Lab', (everyone: false, people: 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hosts Shared With'), findsNothing);
    await close(tester);
  });

  testWidgets('hosts shared with you are listed apart, read-only', (
    tester,
  ) async {
    final (_, hosts, _) = await open(tester);
    expect(find.text('Shared With You'), findsOneWidget);
    expect(find.text('Shared by Vic'), findsOneWidget);
    expect(find.text('Shared by Ann'), findsOneWidget);
    // This person's own host, shared with two people: said as on the web.
    expect(find.text('Shared with 2 people'), findsOneWidget);

    await tester.tap(menuOf('Build Box'));
    await tester.pumpAndSettle();
    expect(find.text('Connect'), findsOneWidget);
    // Its files and Power, signed in to with one's own password, as the
    // server lets anyone it's shared with (and the web console's menu).
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Power'), findsOneWidget);
    expect(find.text('Save a Copy'), findsOneWidget);
    expect(
      find.text('Vic shared this host with you. Save a copy to change it.'),
      findsOneWidget,
    );
    for (final never in <String>[
      'Edit',
      'Delete',
      'Duplicate',
      'Share',
      'Move to Group',
      // Woken only by its owner: its MAC isn't shown to others.
      'Wake',
      'Set Up Wake',
    ]) {
      expect(find.text(never), findsNothing, reason: never);
    }
    await tester.tap(find.text('Save a Copy'));
    await settle(tester);
    // One's own now: a host of this device's (which the mirror sends up as
    // this person's), with a new id and no group.
    final copy = hosts.hosts.where((h) => h.label == 'Build Box').single;
    expect(copy.sharedWithMe, isFalse);
    expect(copy.address, '192.0.2.20');
    expect(copy.port, 2222);
    expect(copy.group, isNull);
    await close(tester);
  });

  testWidgets('a host shared with you: Power over its own SSH, and its '
      'sheet has Files and Power too', (tester) async {
    // Where the keys trusted on this device are kept (which SSH host is
    // which machine's).
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    await open(tester);
    await tester.tap(menuOf('Build Box'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Power'));
    await settle(tester);
    expect(find.text('Power: Build Box'), findsOneWidget);
    expect(find.text('Over SSH'), findsOneWidget);
    expect(find.text('Shut Down'), findsOneWidget);
    Navigator.of(tester.element(find.text('Power: Build Box'))).pop();
    await settle(tester);
    expect(find.text('Power: Build Box'), findsNothing);

    await tester.longPress(find.text('Build Box'));
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Power'), findsOneWidget);
    expect(find.text('Wake'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    await close(tester);
  });

  testWidgets('Delete says the web console loses it too only for a host '
      'that is there', (tester) async {
    final (_, hosts, _) = await open(tester);
    await tester.tap(menuOf('Desk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Its saved password, preview and port forwards go with it, and it's "
        "deleted from the web console too. This can't be undone.",
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    // Kept off the web console: not said.
    await tester.runAsync(
      () => hosts.add(
        label: 'Lab Pi',
        address: '192.0.2.40',
        protocol: Protocol.ssh,
        port: 22,
        username: 'pi',
      ),
    );
    await settle(tester);
    await tester.tap(menuOf('Lab Pi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Its saved password, preview and port forwards go with it. This "
        "can't be undone.",
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('sharing one of your hosts sends who, by its app id', (
    tester,
  ) async {
    final (fake, _, shared) = await open(tester);
    await tester.tap(menuOf('Desk'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Share'));
    await settle(tester);
    expect(find.text('Share Desk'), findsOneWidget);
    // Vic is on already; the signed-in person isn't listed.
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Jay')),
      findsNothing,
    );
    await tester.tap(find.text('Wes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await settle(tester);
    var put = fake.sent.last;
    expect(put.$1, 'PUT');
    expect(put.$2, '/api/hosts/mirror/h1/shares');
    expect((put.$3! as Map)['everyone'], false);
    expect(((put.$3! as Map)['users'] as List).toSet(), <int>{2, 3});
    expect(shared.isSharedOut('h1'), isTrue);

    // Everyone: no list of people goes with it.
    await tester.tap(menuOf('Desk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await settle(tester);
    await tester.tap(find.text('Everyone on this server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await settle(tester);
    put = fake.sent.last;
    expect(put.$3, <String, Object?>{'everyone': true, 'users': <int>[]});
    await close(tester);
  });

  testWidgets('your hosts kept in step say so, and move together', (
    tester,
  ) async {
    final (_, hosts, _) = await open(tester);
    // In no group: a heading that says what they are, as the web console's.
    expect(find.text('Synced Hosts'), findsOneWidget);
    expect(
      find.textContaining('kept in step with the web console on srv'),
      findsOneWidget,
    );
    expect(find.byTooltip('Kept in step with the web console'), findsOneWidget);
    // Picked from its menu: the bar has what applies to a host.
    await tester.tap(menuOf('Desk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Delete'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Wake'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Remove'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Move'));
    await tester.pumpAndSettle();
    expect(find.text('Move 1 Host to a Group'), findsOneWidget);
    expect(find.text('No Group'), findsOneWidget);
    await tester.tap(find.text('New Group'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Lab');
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await settle(tester);
    expect(hosts.hosts.single.group, 'Lab');
    // Once it's written (each step of it real file work), what was picked
    // is let go.
    for (
      var i = 0;
      i < 10 && find.text('1 selected').evaluate().isNotEmpty;
      i++
    ) {
      await settle(tester);
    }
    expect(find.text('1 selected'), findsNothing);
    await close(tester);
  });

  testWidgets('a host not on the server has no Share', (tester) async {
    final (_, _, shared) = await open(tester);
    shared.setMirrored(const <String>[], serverKey: 'http://srv');
    await tester.pumpAndSettle();
    await tester.tap(menuOf('Desk'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Share'), findsNothing);
    await close(tester);
  });
}

/// Lets the screen's requests be answered, then draws what they brought.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await tester.pumpAndSettle();
}
