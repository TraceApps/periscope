import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/discovery/network_scan.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/host_editor.dart';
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
    dir = Directory.systemTemp.createTempSync('periscope-editor');
    NetworkScanner.offline = true;
  });
  tearDown(() {
    NetworkScanner.offline = false;
    dir.deleteSync(recursive: true);
  });

  Future<void> open(WidgetTester tester, Host host) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHostEditor(context, existing: host),
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('an agent host can go to SSH and back to Agent', (tester) async {
    await open(
      tester,
      const Host(
        id: 'a1',
        label: 'Desk',
        address: '192.0.2.10',
        protocol: Protocol.agent,
        port: 7300,
      ),
    );
    expect(find.text('Agent'), findsOneWidget);
    await tester.tap(find.text('SSH'));
    await tester.pump();
    // Still there to go back to.
    expect(find.text('Agent'), findsOneWidget);
    await tester.tap(find.text('Agent'));
    await tester.pump();
    expect(find.text('Agent'), findsOneWidget);
  });

  testWidgets('a host saved as SSH is not offered Agent', (tester) async {
    await open(
      tester,
      const Host(
        id: 's1',
        label: 'Box',
        address: '192.0.2.11',
        protocol: Protocol.ssh,
        port: 22,
      ),
    );
    expect(find.text('Agent'), findsNothing);
  });
}
