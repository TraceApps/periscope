import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/diagnostics.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/diagnostics/diagnostics_screen.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-diag'));
  tearDown(() {
    Diagnostics.instance.reset();
    dir.deleteSync(recursive: true);
  });

  testWidgets('lists the logs, and Copy puts one on the clipboard', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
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
          home: const DiagnosticsScreen(),
        ),
      ),
    );
    await tester.pump();

    // Nothing recorded: says so.
    expect(find.textContaining('Nothing recorded yet'), findsOneWidget);
    expect(find.text('Clear Logs'), findsNothing);

    Diagnostics.instance
      ..enabled = true
      ..add('rust', 'rdp: connecting to 192.168.1.5');
    // Opened again: the log is listed.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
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
          home: const DiagnosticsScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Between Sessions'), findsOneWidget);
    expect(find.text('Clear Logs'), findsOneWidget);
    await tester.tap(find.text('Between Sessions'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('rdp: connecting to 192.168.1.5'),
      findsOneWidget,
    );
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(copied, contains('[rust] rdp: connecting to 192.168.1.5'));
    expect(copied, contains('=== Periscope diagnostics ==='));
    expect(find.text('Copied.'), findsOneWidget);
    // Its writing-down timer stops before the test ends.
    Diagnostics.instance.reset();
  });
}
