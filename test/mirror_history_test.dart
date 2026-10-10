import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/backup/mirror_history.dart';
import 'package:periscope/features/backup/mirror_merge.dart';
import 'package:periscope/features/backup/sync_service.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/terminal/snippets.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('says what won and why, and takes the other value back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final dir = Directory.systemTemp.createTempSync('periscope-history');
    addTearDown(() => dir.deleteSync(recursive: true));
    late HostStore hosts;
    late SyncService sync;
    late Host desk;
    await tester.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      final vault = Vault();
      hosts = HostStore(directoryOverride: dir);
      await hosts.load();
      desk = await hosts.add(
        label: 'Web name',
        address: '192.0.2.5',
        protocol: Protocol.rdp,
      );
      final server = PeriscopeServer(
        settings: settings,
        vault: vault,
        client: MockClient((_) async => http.Response('{}', 404)),
      );
      sync = SyncService(
        server: server,
        hosts: hosts,
        keys: KeyStore(vault: vault, directoryOverride: dir),
        snippets: SnippetStore(directoryOverride: dir),
        vault: vault,
        settings: settings,
        directoryOverride: dir,
      );
      await (await sync.mirrorLog()).add(<MirrorNote>[
        MirrorNote(
          at: DateTime(2026, 10, 2, 14, 14),
          kind: 'clash',
          hostId: desk.id,
          host: 'Desk',
          field: 'label',
          kept: Side.web,
          keptValue: 'Web name',
          otherValue: 'Phone name',
          keptAt: 1790000600,
          otherAt: 1790000000,
        ),
        MirrorNote(
          at: DateTime(2026, 10, 2, 14, 15),
          kind: 'in',
          hostId: desk.id,
          host: 'Desk',
          fields: const ['notes', 'tags'],
        ),
      ]);
    });
    await tester.pumpWidget(
      AppScope(
        hosts: hosts,
        settings: sync.settings,
        vault: Vault(),
        probe: const ReachabilityProbe(),
        wake: const WakeService(),
        keys: sync.keys,
        tunnels: TunnelManager(),
        sessions: SessionManager(),
        previews: PreviewStore(directoryOverride: dir),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: MirrorHistoryScreen(sync: sync),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    expect(
      find.text('Desk: notes, tags changed on the web console and came in'),
      findsNothing,
    );
    expect(
      find.text('Desk: Notes, Tags changed on the web console and came in'),
      findsOneWidget,
    );
    expect(find.text('Desk: Name'), findsOneWidget);
    expect(
      find.textContaining('Kept the web console\'s: “Web name”'),
      findsOneWidget,
    );
    expect(find.textContaining('Its edit was newer'), findsOneWidget);

    await tester.tap(find.text('Use This Device\'s'));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(hosts.hosts.single.label, 'Phone name');
    expect(find.text('Turned around'), findsOneWidget);
  });
}
