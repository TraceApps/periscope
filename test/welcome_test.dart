import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/discovery/network_scan.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/ui/hosts_screen.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-welcome');
    NetworkScanner.offline = true;
  });
  tearDown(() {
    NetworkScanner.offline = false;
    dir.deleteSync(recursive: true);
  });

  testWidgets('a first launch, with no server: the welcome, then Add\'s '
      'choices without one', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hosts = HostStore(directoryOverride: dir);
    final settings = SettingsStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await hosts.load();
      await settings.load();
    });
    final vault = Vault();
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: settings,
        vault: vault,
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: vault, directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: PeriscopeServer(settings: settings, vault: vault),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const Scaffold(body: HostsScreen()),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Welcome to Periscope'), findsOneWidget);
    expect(find.text('Sign In to Your Server'), findsOneWidget);
    await tester.tap(find.text('Use Without a Server'));
    await tester.pump();
    expect(find.text('Nothing Here Yet'), findsOneWidget);
    expect(find.text('Add Host'), findsOneWidget);
    expect(find.text('Quick Connect'), findsOneWidget);
  });

  testWidgets('signed in before, the token still being read: no welcome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hosts = HostStore(directoryOverride: dir);
    final settings = SettingsStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await hosts.load();
      await settings.load();
      await settings.setServerAccount(
        url: 'http://192.0.2.10:28740',
        username: 'jay',
        name: 'Jay',
      );
    });
    final vault = Vault();
    final server = PeriscopeServer(settings: settings, vault: vault);
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: settings,
        vault: vault,
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: KeyStore(vault: vault, directoryOverride: dir),
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        server: server,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: const Scaffold(body: HostsScreen()),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The server isn't signed in yet (its token comes from the vault after
    // the first frame), but this device has been: no welcome.
    expect(server.signedIn, isFalse);
    expect(find.text('Welcome to Periscope'), findsNothing);
  });
}
