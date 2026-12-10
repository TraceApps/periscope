// A page opened beside the sidebar stays open when the window narrows past
// the sidebar's width (a foldable folded, a window made narrower): it shows
// over everything, as a phone's page, and the tabs come back once it's
// closed.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/app/app_shell.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

/// A page that counts how often it was made from scratch.
class _Page extends StatefulWidget {
  const _Page();
  static int made = 0;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    _Page.made++;
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('A Computer')));
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-shell'));
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('a page beside the sidebar stays open across 600 px', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 800);
    addTearDown(tester.view.reset);
    final made = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setProbeOnLaunch(false);
      final hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      return (settings, hosts);
    });
    final (settings, hosts) = made!;
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: Vault(), directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const AppShell(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    _Page.made = 0;
    unawaited(
      Navigator.of(tester.element(find.byType(HostsScreen))).push(
        MaterialPageRoute<void>(builder: (_) => const _Page()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A Computer'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    // Folded: the page is still open, as it was, over everything.
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(find.text('A Computer'), findsOneWidget);
    expect(_Page.made, 1);
    expect(find.byType(NavigationBar), findsNothing);

    // Closed: the phone's tabs.
    Navigator.of(tester.element(find.text('A Computer'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('A Computer'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);

    // Opened again folded, then unfolded: still open.
    unawaited(
      Navigator.of(tester.element(find.byType(HostsScreen))).push(
        MaterialPageRoute<void>(builder: (_) => const _Page()),
      ),
    );
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(900, 800);
    await tester.pumpAndSettle();
    expect(find.text('A Computer'), findsOneWidget);
    expect(_Page.made, 2);
    await tester.pumpWidget(const SizedBox());
  });
}
