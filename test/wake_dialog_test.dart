import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_dialog.dart';
import 'package:periscope/features/wake/wake_service.dart';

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
}

class _Wake extends WakeService {
  int sent = 0;

  @override
  Future<WakeResult> wake({
    required String mac,
    String? address,
    bool sameSubnet = true,
  }) async {
    sent++;
    return const WakeResult(targets: <String>['198.51.100.255:9'], arpCaveat: true);
  }
}

const _host = Host(
  id: 'h',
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

  Future<bool?> open(WidgetTester tester, _Probe probe, _Wake wake) async {
    bool? result;
    await tester.pumpWidget(
      AppScope(
        hosts: HostStore(directoryOverride: dir),
        settings: SettingsStore(directoryOverride: dir),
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
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await wakeAndWaitFor(context, _host),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pump();
    await tester.pump();
    return result;
  }

  testWidgets('closes with true once the host answers', (tester) async {
    final probe = _Probe(2);
    final wake = _Wake();
    await open(tester, probe, wake);
    expect(find.text('Waking Desk'), findsOneWidget);
    expect(wake.sent, 1);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Desk Is Awake'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Desk Is Awake'), findsNothing);
  });

  testWidgets('cancel closes with false and stops probing', (tester) async {
    final probe = _Probe(1000);
    final wake = _Wake();
    await open(tester, probe, wake);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final at = probe.calls;
    await tester.pump(const Duration(seconds: 30));
    expect(probe.calls, lessThanOrEqualTo(at + 1));
    expect(find.text('Waking Desk'), findsNothing);
  });

  testWidgets('explains the likely cause after timing out', (tester) async {
    final probe = _Probe(1000000);
    final wake = _Wake();
    await open(tester, probe, wake);
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.text('Desk Did Not Answer'), findsOneWidget);
    expect(find.textContaining('forgotten its address'), findsOneWidget);
    expect(find.text('Keep Trying'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets("Details shows this wake's own lines", (tester) async {
    final probe = _Probe(1000);
    final wake = _Wake();
    await open(tester, probe, wake);
    await tester.pump();
    expect(find.text('Details'), findsOneWidget);
    await tester.tap(find.text('Details'));
    await tester.pump();
    expect(find.text('Hide Details'), findsOneWidget);
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(
      text.data,
      contains('MAC aa:bb:cc:dd:ee:ff (host setting), address 198.51.100.159'),
    );
    expect(
      text.data,
      contains(
        'route: from this device (no Wake Through, and no Wake Routers set '
        'up)',
      ),
    );
    expect(text.data, contains('sent from this device to 198.51.100.255:9'));
    expect(text.data, contains('wake 1 sent'));
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));
  });
}
