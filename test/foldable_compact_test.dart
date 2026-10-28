// Compact on a book-style foldable: the hosts list in two columns, one each
// side of the crease. A compact line measures its own width (whether there's
// room for the address), which a row made as tall as its taller side
// (IntrinsicHeight) can't ask, so such rows aren't made for compact lines.
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/backup/shared_hosts.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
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
  setUp(() => dir = Directory.systemTemp.createTempSync('fold'));
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('compact lines either side of a vertical hinge lay out', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final made = await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      await settings.setHostLayout(HostLayout.dense);
      await settings.setProbeOnLaunch(false);
      await settings.setShowPreviews(false);
      final hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      await hosts.restore(<Host>[
        for (var i = 0; i < 5; i++)
          Host(id: 'h$i', label: 'Machine $i', address: '192.0.2.${10 + i}', protocol: Protocol.ssh, port: 22, username: 'jay'),
      ]);
      final server = PeriscopeServer(settings: settings, vault: Vault());
      await server.load();
      return (settings, hosts, server);
    });
    final (settings, hosts, server) = made!;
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
        server: server,
        shared: SharedHosts(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              displayFeatures: const <DisplayFeature>[
                DisplayFeature(
                  bounds: Rect.fromLTWH(800, 0, 0, 900),
                  type: DisplayFeatureType.fold,
                  state: DisplayFeatureState.postureFlat,
                ),
              ],
            ),
            child: child!,
          ),
          home: const HostsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.text('Machine 0'), findsOneWidget);
    expect(find.text('Machine 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
