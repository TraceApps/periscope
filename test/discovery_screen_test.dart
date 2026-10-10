import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/discovery/discovery_screen.dart';
import 'package:periscope/features/discovery/network_scan.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/hosts/ui/os_badge.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-find');
    NetworkScanner.offline = true;
  });
  tearDown(() {
    NetworkScanner.offlineFinds = () => const <FoundHost>[];
    NetworkScanner.offline = false;
    dir.deleteSync(recursive: true);
  });

  testWidgets('a machine found that is saved says under what name, with '
      'what it runs', (tester) async {
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await hosts.load();
      final saved = await hosts.add(
        label: 'Office Desktop',
        address: '192.0.2.10',
        protocol: Protocol.rdp,
        port: 33892,
      );
      await hosts.update(
        saved.copyWith(
          os: HostOs(
            id: 'windows',
            name: 'Windows 11',
            source: OsSource.agent,
            checked: DateTime(2026, 10, 10),
          ),
        ),
      );
    });
    NetworkScanner.offlineFinds = () => <FoundHost>[
      FoundHost('192.0.2.10')
        ..services.add(const FoundService(Protocol.rdp, 33892)),
      FoundHost('192.0.2.11')
        ..name = 'printer-room'
        ..services.add(const FoundService(Protocol.ssh, 22)),
    ];

    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: SettingsStore(directoryOverride: dir),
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
          home: const DiscoveryScreen(),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('2 hosts found'), findsOneWidget);
    expect(find.text('Saved as Office Desktop'), findsOneWidget);
    expect(find.text('Connect (RDP)'), findsOneWidget);
    expect(find.byType(OsBadge), findsOneWidget);
    // Not saved: no name to say, and Add rather than Connect.
    expect(find.text('printer-room'), findsOneWidget);
    expect(find.text('Add SSH'), findsOneWidget);
  });

  testWidgets('a scan that finds nothing says so, not that it is looking', (
    tester,
  ) async {
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(hosts.load);
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: SettingsStore(directoryOverride: dir),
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
          home: const DiscoveryScreen(),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Nothing answered'), findsOneWidget);
    expect(find.text('0 hosts found'), findsOneWidget);
    expect(
      find.text('Looking for SSH, RDP and VNC servers nearby'),
      findsNothing,
    );
  });
}
