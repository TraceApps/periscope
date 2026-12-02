import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/shortcuts/launcher_shortcuts.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_dialog.dart';
import 'package:periscope/features/wake/wake_job.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// Asleep until its [upAfter]th check.
class _Probe extends ReachabilityProbe {
  _Probe(this.upAfter);

  final int upAfter;
  int calls = 0;

  @override
  Future<Reachability> probe(Host host, {Host? via}) async =>
      ++calls >= upAfter ? Reachability.reachable : Reachability.sleeping;

  /// The wait for a wake knocks the port: the same count.
  @override
  Future<Reachability> port(Host host) => probe(host);

  @override
  Future<Map<String, Reachability>> probeAll(
    Iterable<Host> hosts, {
    int concurrency = 8,
    ProbeMemory? memory,
    bool recheck = false,
  }) async => <String, Reachability>{
    for (final h in hosts) h.id: Reachability.sleeping,
  };
}

/// Sends at once, or once [gate] opens.
class _Wake extends WakeService {
  _Wake({this.gate});

  final Completer<void>? gate;
  int sent = 0;

  @override
  Future<WakeResult> wake({
    required String mac,
    String? address,
    bool sameSubnet = true,
  }) async {
    await gate?.future;
    sent++;
    return const WakeResult(targets: <String>['198.51.100.255:9'], arpCaveat: true);
  }
}

const _host = Host(
  id: 'h1',
  label: 'Desk',
  address: '198.51.100.159',
  protocol: Protocol.rdp,
  port: 3389,
  macAddress: 'aa:bb:cc:dd:ee:ff',
);

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-wake'));
  tearDown(() => dir.deleteSync(recursive: true));

  Widget scope(
    _Probe probe,
    _Wake wake, {
    required Widget home,
    HostStore? hosts,
    SettingsStore? settings,
    bool still = false,
  }) => AppScope(
    hosts: hosts ?? HostStore(directoryOverride: dir),
    settings: settings ?? SettingsStore(directoryOverride: dir),
    vault: Vault(),
    probe: probe,
    wake: wake,
    keys: KeyStore(vault: Vault(), directoryOverride: dir),
    tunnels: TunnelManager(),
    sessions: SessionManager(),
    previews: PreviewStore(directoryOverride: dir),
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: home,
    ),
  );

  group('the waking dialog for a plain Wake', () {
    Future<void> open(WidgetTester tester, _Probe probe, _Wake wake) async {
      await tester.pumpWidget(
        scope(
          probe,
          wake,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showWake(context, () => HostWakeJob(context, _host)),
              child: const Text('Go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pump();
    }

    testWidgets('a server wake says what it went through, in words', (
      tester,
    ) async {
      await tester.pumpWidget(
        scope(
          _Probe(1000),
          _Wake(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWake(
                context,
                () => ServerWakeJob(
                  id: 7,
                  label: 'Laptop',
                  api: (method, path, {body}) async => method == 'POST'
                      ? <String, Object?>{
                          'ok': true,
                          'relayed': true,
                          'through': <String>['Garage Pi', 'Studio PC'],
                        }
                      : <String, Object?>{'online': false},
                  hosts: () => const <Host>[],
                  sendThrough: (_) async =>
                      const WakeResult(targets: <String>[], arpCaveat: false),
                ),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Sent through Garage Pi and Studio PC.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('sending, then waiting, then awake with Connect and Close', (
      tester,
    ) async {
      final probe = _Probe(2);
      final gate = Completer<void>();
      final wake = _Wake(gate: gate);
      WakeOutcome? result;
      await tester.pumpWidget(
        scope(
          probe,
          wake,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showWake(
                context,
                () => HostWakeJob(context, _host),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Waking Desk'), findsOneWidget);
      expect(find.text('Sending the wake.'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      expect(find.text('Connect Anyway'), findsNothing);

      gate.complete();
      await tester.pump();
      expect(
        find.text(
          'Waiting for RDP on port 3389 to answer. 1 wake sent, 0:00 so far.',
        ),
        findsOneWidget,
      );
      // Sent from this device: the addresses are for Details, not a line
      // under the wait.
      expect(find.text('198.51.100.255:9'), findsNothing);
      expect(find.textContaining('Sent through'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Desk Is Awake'), findsOneWidget);
      expect(find.text("It's ready."), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Connect'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Close'), findsOneWidget);
      // It stays, for Connect or Close, rather than connecting by itself.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Desk Is Awake'), findsOneWidget);
      expect(result, isNull);

      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.text('Desk Is Awake'), findsNothing);
      expect(result, WakeOutcome.connect);
    });

    testWidgets('resends, times out with Keep Trying, and closes as waiting', (
      tester,
    ) async {
      final probe = _Probe(1 << 30);
      final wake = _Wake();
      await open(tester, probe, wake);
      await tester.pump();
      expect(find.textContaining('1 wake sent, 0:00'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 2));
      }
      // Sent again at the first check 15 seconds or more after the last.
      expect(find.textContaining('2 wakes sent, 0:16'), findsOneWidget);

      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(seconds: 2));
      }
      expect(find.text('Desk Did Not Answer'), findsOneWidget);
      expect(find.textContaining('forgotten its address'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Keep Trying'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      expect(find.text('Connect'), findsNothing);

      final before = wake.sent;
      await tester.tap(find.text('Keep Trying'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Waking Desk'), findsOneWidget);
      expect(wake.sent, before + 1);
      expect(find.textContaining('1 wake sent'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Close while waiting hands back to the watch', (tester) async {
      final probe = _Probe(1 << 30);
      final wake = _Wake();
      WakeOutcome? result;
      await tester.pumpWidget(
        scope(
          probe,
          wake,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showWake(
                context,
                () => HostWakeJob(context, _host),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(result, WakeOutcome.waiting);
      // And it stopped checking.
      final at = probe.calls;
      await tester.pump(const Duration(seconds: 30));
      expect(probe.calls, lessThanOrEqualTo(at + 1));
    });

    testWidgets('stands still with reduced motion', (tester) async {
      final probe = _Probe(1 << 30);
      final wake = _Wake();
      await tester.pumpWidget(
        scope(
          probe,
          wake,
          still: true,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showWake(context, () => HostWakeJob(context, _host)),
              child: const Text('Go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Waking Desk'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('a wake from a shortcut asks first, shows the dialog, and the '
      'list watches on once it is closed', (tester) async {
    final probe = _Probe(8);
    final wake = _Wake();
    final made = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setProbeOnLaunch(false);
      await settings.setConfirmBeforeWake(true);
      final hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      await hosts.restore(<Host>[_host]);
      return (settings, hosts);
    });
    final (settings, hosts) = made!;
    await tester.pumpWidget(
      scope(
        probe,
        wake,
        settings: settings,
        hosts: hosts,
        home: const HostsScreen(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    HostRequests.instance.add(HostRequestKind.wake, _host.id);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Settings > Confirm Before Waking.
    expect(find.text('Wake'), findsWidgets);
    expect(wake.sent, 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Wake'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Waking Desk'), findsOneWidget);
    expect(wake.sent, 1);

    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Waking Desk'), findsNothing);
    expect(find.text('Waking…'), findsWidgets);

    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Desk is awake'), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Connect'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  group('a server computer\'s wake', () {
    ServerWakeJob job(
      List<(String, String, Object?)> calls,
      Object? Function(String method, String path, Object? body) answer, {
      List<Host> hosts = const <Host>[],
      List<Host>? routed,
      String? wakeVia,
    }) => ServerWakeJob(
      id: 2,
      label: 'Laptop',
      wakeVia: wakeVia,
      api: (method, path, {body}) async {
        calls.add((method, path, body));
        final a = answer(method, path, body);
        if (a is ServerException) throw a;
        return a;
      },
      hosts: () => hosts,
      sendThrough: (host) async {
        routed?.add(host);
        return const WakeResult(targets: <String>['Router'], arpCaveat: false);
      },
    );

    test(
      'straight to its address carries the ARP caveat; resends say so',
      () async {
        final calls = <(String, String, Object?)>[];
        final j = job(
          calls,
          (m, p, b) => <String, Object?>{'ok': true, 'unicast': true},
        );
        final first = await j.send();
        expect(first.sent, isTrue);
        expect(first.arpCaveat, isTrue);
        await j.send();
        expect(calls[0], ('POST', '/devices/2/wake', null));
        expect(calls[1].$2, '/devices/2/wake');
        expect(calls[1].$3, <String, Object>{'again': true});
      },
    );

    test('through agents: no caveat, and says which', () async {
      final j = job(
        [],
        (m, p, b) => <String, Object?>{
          'ok': true,
          'relayed': true,
          'through': <String>['Desk', 'Garage Pi'],
        },
      );
      final r = await j.send();
      expect(r.sent, isTrue);
      expect(r.arpCaveat, isFalse);
      expect(r.targets, <String>['Desk  Garage Pi']);
      expect(r.through, <String>['Desk', 'Garage Pi']);
    });

    test(
      'a router sign-in asked for goes through the router saved here',
      () async {
        final calls = <(String, String, Object?)>[];
        final routed = <Host>[];
        const router = Host(
          id: 'r1',
          label: 'Router',
          address: '192.168.1.1',
          protocol: Protocol.ssh,
          port: 22,
        );
        final j = job(
          calls,
          (m, p, b) => m == 'GET'
              ? <String, Object?>{
                  'online': false,
                  'machine': <String, Object?>{
                    'addresses': <Object?>[
                      <String, Object?>{
                        'kind': 'vpn',
                        'address': '100.64.0.2',
                        'mac': '11:11:11:11:11:11',
                      },
                      <String, Object?>{
                        'kind': 'wired',
                        'address': '192.168.1.5',
                        'mac': 'aa:bb:cc:dd:ee:ff',
                      },
                    ],
                  },
                }
              : <String, Object?>{
                  'ask': 'login',
                  'via': 'Router',
                  'router': 'r1',
                  'username': 'admin',
                },
          hosts: const <Host>[router],
          routed: routed,
        );
        final first = await j.send();
        expect(first.sent, isTrue);
        expect(first.targets, <String>['Router']);
        expect(routed.single.wakeViaId, 'r1');
        expect(routed.single.macAddress, 'aa:bb:cc:dd:ee:ff');
        expect(routed.single.address, '192.168.1.5');
        // The resends go the same way, without asking the server again.
        await j.send();
        expect(routed, hasLength(2));
        expect(calls.where((c) => c.$1 == 'POST'), hasLength(1));
      },
    );

    test('its Wake Through saved here sends through that host from the '
        'start, without asking the server', () async {
      final calls = <(String, String, Object?)>[];
      final routed = <Host>[];
      const router = Host(
        id: 'r1',
        label: 'Router',
        address: '192.168.1.1',
        protocol: Protocol.ssh,
        port: 22,
      );
      final j = job(
        calls,
        (m, p, b) => m == 'GET'
            ? <String, Object?>{
                'online': false,
                'machine': <String, Object?>{
                  'addresses': <Object?>[
                    <String, Object?>{
                      'kind': 'wired',
                      'address': '192.168.1.5',
                      'mac': 'aa:bb:cc:dd:ee:ff',
                    },
                  ],
                },
              }
            : <String, Object?>{'ok': true},
        hosts: const <Host>[router],
        routed: routed,
        wakeVia: 'r1',
      );
      final first = await j.send();
      expect(first.sent, isTrue);
      expect(first.targets, <String>['Router']);
      expect(routed.single.wakeViaId, 'r1');
      expect(routed.single.macAddress, 'aa:bb:cc:dd:ee:ff');
      expect(routed.single.address, '192.168.1.5');
      await j.send();
      expect(routed, hasLength(2));
      expect(calls.where((c) => c.$1 == 'POST'), isEmpty);
    });

    test('a Wake Through not saved here is left to the server', () async {
      final calls = <(String, String, Object?)>[];
      final routed = <Host>[];
      final j = job(
        calls,
        (m, p, b) => <String, Object?>{'ok': true, 'via': 'Router'},
        routed: routed,
        wakeVia: 'r9',
      );
      final r = await j.send();
      expect(r.sent, isTrue);
      expect(r.targets, <String>['Router']);
      expect(r.through, <String>['Router']);
      expect(routed, isEmpty);
      expect(calls.single.$1, 'POST');
    });

    test('a router that is not saved here says so', () async {
      final j = job(
        [],
        (m, p, b) => <String, Object?>{
          'ask': 'login',
          'via': 'Router',
          'router': 'r9',
        },
      );
      final r = await j.send();
      expect(r.sent, isFalse);
      expect('${r.error}', contains('Router'));
      expect('${r.error}', contains("isn't saved on this device"));
    });

    test("the server's reason when it can't", () async {
      final j = job(
        [],
        (m, p, b) =>
            ServerException("Couldn't wake Laptop. No agent on its network."),
      );
      final r = await j.send();
      expect(r.sent, isFalse);
      expect('${r.error}', "Couldn't wake Laptop. No agent on its network.");
    });

    test('up once its agent is online', () async {
      var online = false;
      final j = job([], (m, p, b) => <String, Object?>{'online': online});
      expect(await j.isUp(), isFalse);
      online = true;
      expect(await j.isUp(), isTrue);
      expect(
        j.waiting(lookupAppLocalizations(const Locale('en')), 3, '0:32'),
        'Waiting for Laptop to come online. 3 wakes sent, 0:32 so far.',
      );
    });

    test('the wake address is the first wired or Wi-Fi IPv4 and its MAC', () {
      expect(
        deviceWakeAddress(<Object?>[
          <String, Object?>{'kind': 'wifi', 'mac': '22:22:22:22:22:22'},
          <String, Object?>{
            'kind': 'wired',
            'address': '10.0.0.4',
            'mac': '33:33:33:33:33:33',
          },
        ]),
        ('10.0.0.4', '33:33:33:33:33:33'),
      );
      expect(
        deviceWakeAddress(<Object?>[
          <String, Object?>{'kind': 'wifi', 'mac': '22:22:22:22:22:22'},
        ]),
        (null, '22:22:22:22:22:22'),
      );
      expect(deviceWakeAddress(null), (null, null));
    });

    // The same cases as the web console's (web tests/facts.test.mjs).
    test('a computer is woken where the server says, else as reported', () {
      final reported = <String, Object?>{
        'addresses': <Object?>[
          <String, Object?>{
            'kind': 'wifi',
            'address': '198.51.100.202',
            'mac': '22:22:22:22:22:22',
          },
        ],
      };
      // Last on Wi-Fi alone: the server still wakes its wired card.
      expect(
        computerWakeAddress(<String, Object?>{
          'machine': reported,
          'wake': <String, Object?>{
            'address': '192.0.2.159',
            'mac': '33:33:33:33:33:33',
          },
        }),
        ('192.0.2.159', '33:33:33:33:33:33'),
      );
      // An older server says nothing: chosen from what was reported.
      expect(
        computerWakeAddress(<String, Object?>{'machine': reported}),
        ('198.51.100.202', '22:22:22:22:22:22'),
      );
      expect(
        computerWakeAddress(<String, Object?>{
          'machine': reported,
          'wake': <String, Object?>{'address': null, 'mac': null},
        }),
        ('198.51.100.202', '22:22:22:22:22:22'),
      );
      expect(computerWakeAddress(null), (null, null));
    });
  });
}
