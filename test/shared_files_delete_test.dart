// Shared Files: Delete asks first, as every other Delete of a file (the web
// console's Shared Files too), and a delete that fails says why instead of
// doing nothing.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/transfer/shared_files_sheet.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  late Directory dir;
  late Directory shared;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-shared');
    shared = Directory('${dir.path}/Shared')..createSync();
    File('${shared.path}/report.pdf').writeAsStringSync('pdf');
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });
  tearDown(() {
    Process.runSync('chmod', <String>['755', shared.path]);
    dir.deleteSync(recursive: true);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = SettingsStore(directoryOverride: dir);
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await settings.load();
      await hosts.load();
      await settings.setSharedFolderPath(shared.path);
    });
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
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSharedFiles(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('report.pdf'), findsOneWidget);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('Delete asks first, with the file named; Cancel keeps it', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete File?'), findsOneWidget);
    expect(find.text("report.pdf will be deleted from Shared Files. This can't be undone."), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(File('${shared.path}/report.pdf').existsSync(), isTrue);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(File('${shared.path}/report.pdf').existsSync(), isFalse);
    expect(find.text('report.pdf'), findsNothing);
  });

  testWidgets("a delete that fails says why, and the file stays listed", (tester) async {
    await open(tester);
    // A folder the file can't be taken out of.
    Process.runSync('chmod', <String>['555', shared.path]);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(find.textContaining("Couldn't delete: "), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
  });
}
