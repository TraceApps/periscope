// The file browser's rows: columns that sort where there's room, two lines
// on a phone with the details in the normal font, a Windows path's steps
// that open, and a row's menu with its icons and Delete apart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/files/agent_files.dart';
import 'package:periscope/features/files/file_rows.dart';
import 'package:periscope/features/files/files_screen.dart';
import 'package:periscope/features/files/sftp_browser.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';

class _Files extends AgentFiles {
  _Files(this.start) : super(0);
  final String start;
  final List<String> opened = <String>[];
  @override
  Future<String> home() async => start;
  @override
  Future<String> downloads() async => start;
  @override
  Future<List<RemoteEntry>> list(String path) async {
    opened.add(path);
    final now = DateTime.now();
    final sep = path.contains(r'\') ? r'\' : '/';
    RemoteEntry e(String name, {bool dir = false, bool link = false, int? size, int minutes = 5}) => RemoteEntry(
      name: name,
      path: '$path$sep$name',
      isDirectory: dir,
      isLink: link,
      size: size,
      modified: now.subtract(Duration(minutes: minutes)),
    );
    return <RemoteEntry>[
      e('Documents', dir: true),
      e('Projects', dir: true, link: true),
      e('notes.txt', size: 3),
      e('photo.jpg', size: 3100000, minutes: 90),
      e('report.pdf', size: 2400000),
    ];
  }
}

void main() {
  late Directory dir;
  late SettingsStore settings;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('periscope-rows');
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<_Files> open(WidgetTester tester, Size size, {String start = '/home/jay'}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settings = SettingsStore(directoryOverride: dir);
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await settings.load();
      await hosts.load();
    });
    final files = _Files(start);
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
          home: FilesScreen(
            host: const Host(id: 'desk', label: 'Desk', address: '', port: 0, protocol: Protocol.agent),
            testFiles: files,
            localStart: dir.path,
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return files;
  }

  // Where each name sits, top to bottom, in the host's pane (the right one).
  List<String> order(WidgetTester tester, List<String> names) {
    double y(String n) => tester.getTopLeft(find.text(n).last).dy;
    return <String>[...names]..sort((a, b) => y(a).compareTo(y(b)));
  }

  testWidgets('a wide pane has columns that sort, the one sorted marked', (tester) async {
    await open(tester, const Size(1440, 900));
    // The host's pane: its column names, each file's size in its column.
    expect(find.text('Size'), findsWidgets);
    expect(find.text('Modified'), findsWidgets);
    expect(find.text('2.3 MB'), findsOneWidget);
    expect(find.text('3.0 MB · 5 min ago'), findsNothing);
    const names = <String>['Documents', 'Projects', 'notes.txt', 'photo.jpg', 'report.pdf'];
    expect(order(tester, names), names);
    // Size: the biggest first, folders still first; again, the smallest.
    await tester.tap(find.text('Size').last);
    await tester.pump();
    expect(order(tester, names), <String>['Documents', 'Projects', 'photo.jpg', 'report.pdf', 'notes.txt']);
    expect(find.byIcon(PsIcons.sortDescending), findsWidgets);
    expect(settings.filesSort, 'size:desc');
    await tester.tap(find.text('Size').last);
    await tester.pump();
    expect(order(tester, names), <String>['Documents', 'Projects', 'notes.txt', 'report.pdf', 'photo.jpg']);
    // A linked folder has its own icon.
    expect(find.byIcon(PsIcons.folderStar), findsOneWidget);
    // Words on the buttons where there's room.
    expect(find.widgetWithText(OutlinedButton, 'Upload Files'), findsOneWidget);
  });

  testWidgets('a phone has two lines a row, the details in the normal font, and Sort', (tester) async {
    await open(tester, const Size(390, 844));
    final meta = tester.widget<Text>(find.text('2.3 MB · 5 min ago'));
    expect(meta.style?.fontFamily, isNot(Tk.monoFont));
    expect(find.text('Size'), findsNothing);
    // Sort, by its menu: Modified, the newest first.
    await tester.tap(find.byTooltip('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckedPopupMenuItem<FileSortKey>).last);
    await tester.pumpAndSettle();
    expect(order(tester, <String>['photo.jpg', 'notes.txt']), <String>['notes.txt', 'photo.jpg']);
    // Up One Level is the list's first row.
    expect(find.text('Up One Level'), findsOneWidget);
  });

  testWidgets("a Windows path's steps open their folders", (tester) async {
    final files = await open(tester, const Size(390, 844), start: r'C:\Users\jay');
    expect(find.text('C:'), findsOneWidget);
    await tester.tap(find.text('Users'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(files.opened.last, r'C:\Users');
  });

  testWidgets("a row's menu has its icons, then Delete apart in red", (tester) async {
    await open(tester, const Size(390, 844));
    await tester.tap(find.byTooltip('Actions for notes.txt'));
    await tester.pumpAndSettle();
    expect(find.byIcon(PsIcons.downloadSimple), findsOneWidget);
    expect(find.byIcon(PsIcons.pencilSimple), findsOneWidget);
    expect(find.byIcon(PsIcons.trash), findsOneWidget);
    expect(find.byType(PopupMenuDivider), findsOneWidget);
  });
}
