// The app's saved hosts are checked again while their list is in sight (each
// minute, on coming back to the app, on coming back to the page), as the web
// console's are, and not while nobody can see the answer.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/widgets/motion.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// Counts the rounds; nothing answers (so nothing is learned over SSH).
class _Probe extends ReachabilityProbe {
  int rounds = 0;

  @override
  Future<Reachability> probe(Host host, {Host? via}) async =>
      Reachability.unreachable;

  /// Rounds that rechecked the minute's way (what was known, gently).
  int gentle = 0;

  @override
  Future<Map<String, Reachability>> probeAll(
    Iterable<Host> hosts, {
    int concurrency = 8,
    ProbeMemory? memory,
    bool recheck = false,
  }) async {
    final all = hosts.toList();
    if (all.isNotEmpty) rounds++;
    if (all.isNotEmpty && recheck) gentle++;
    return <String, Reachability>{
      for (final h in all) h.id: Reachability.unreachable,
    };
  }
}

const _host = Host(
  id: 'h1',
  label: 'Desk',
  address: '192.0.2.10',
  protocol: Protocol.ssh,
  port: 22,
  username: 'jay',
);

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-recheck'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<_Probe> open(
    WidgetTester tester, {
    bool automatic = true,
    ValueNotifier<int>? place,
    bool beside = false,
  }) async {
    final probe = _Probe();
    final made = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setProbeOnLaunch(automatic);
      final hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      await hosts.restore(<Host>[_host]);
      return (settings, hosts);
    });
    final (settings, hosts) = made!;
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: settings,
        vault: Vault(),
        probe: probe,
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: beside
              // As beside the sidebar: in the shell's own navigator, while
              // dialogs open on the app's.
              ? Navigator(
                  pages: const <Page<Object?>>[
                    MaterialPage<void>(child: HostsScreen()),
                  ],
                  onDidRemovePage: (_) {},
                )
              : place == null
              ? const HostsScreen()
              : ValueListenableBuilder<int>(
                  valueListenable: place,
                  builder: (context, at, _) => FadeIndexedStack(
                    index: at,
                    children: const <Widget>[
                      HostsScreen(),
                      Scaffold(body: Text('Elsewhere')),
                    ],
                  ),
                ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    return probe;
  }

  testWidgets('checked at launch, then each minute while the list shows', (
    tester,
  ) async {
    final probe = await open(tester);
    expect(probe.rounds, 1);
    await tester.pump(const Duration(seconds: 58));
    expect(probe.rounds, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(probe.rounds, 2);
    await tester.pump(const Duration(minutes: 1));
    expect(probe.rounds, 3);
  });

  testWidgets('the minute\'s rechecks are the gentle kind; launch is not', (
    tester,
  ) async {
    final probe = await open(tester);
    expect((probe.rounds, probe.gentle), (1, 0));
    await tester.pump(const Duration(minutes: 2));
    expect((probe.rounds, probe.gentle), (3, 2));
  });

  testWidgets('a computer\'s window that merely lost focus keeps rechecking', (
    tester,
  ) async {
    final probe = await open(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(minutes: 3));
    expect(probe.rounds, 4);
  });

  testWidgets('not in the background; again on coming back', (tester) async {
    final probe = await open(tester);
    expect(probe.rounds, 1);
    void go(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    go(<AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await tester.pump(const Duration(minutes: 5));
    expect(probe.rounds, 1);
    // Back in front: now, not at the next minute.
    go(<AppLifecycleState>[
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(probe.rounds, 2);
    // A glance away and back (a permission prompt) isn't another round.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 100));
    expect(probe.rounds, 2);
  });

  testWidgets('not while another place is showing; again on coming back', (
    tester,
  ) async {
    final place = ValueNotifier<int>(0);
    addTearDown(place.dispose);
    final probe = await open(tester, place: place);
    expect(probe.rounds, 1);
    place.value = 1;
    await tester.pump();
    await tester.pump(const Duration(minutes: 3));
    expect(probe.rounds, 1);
    place.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(probe.rounds, 2);
  });

  testWidgets('not under a dialog, beside the sidebar too', (tester) async {
    for (final beside in <bool>[false, true]) {
      final probe = await open(tester, beside: beside);
      expect(probe.rounds, 1);
      final page = tester.element(find.byType(HostsScreen));
      unawaited(
        showDialog<void>(
          context: page,
          useRootNavigator: true,
          builder: (_) => const AlertDialog(content: Text('Over it')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(minutes: 3));
      expect(probe.rounds, 1, reason: beside ? 'beside' : 'alone');
      Navigator.of(page, rootNavigator: true).pop();
      await tester.pump();
      await tester.pump(const Duration(minutes: 1));
      expect(probe.rounds, 2, reason: beside ? 'beside' : 'alone');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('never by itself with Check Hosts Automatically off', (
    tester,
  ) async {
    final probe = await open(tester, automatic: false);
    await tester.pump(const Duration(minutes: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(minutes: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(minutes: 1));
    expect(probe.rounds, 0);
  });

  // Not a recheck, but the same list: Duplicate says what it made, with
  // Edit, as the web console's does.
  testWidgets('Duplicate says what it made, with Edit for the copy', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    await open(tester, automatic: false);
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Duplicated as Desk Copy.'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Host'), findsOneWidget);
    expect(find.text('Desk Copy'), findsWidgets);
  });
}
