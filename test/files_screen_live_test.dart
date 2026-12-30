// The file browser against a real SSH server (run on purpose only):
//
//   docker run -d --rm --name pscope-r3-ssh -p 127.0.0.1:25922:2222 \
//     -e PASSWORD_ACCESS=true -e USER_NAME=dev -e USER_PASSWORD=periscope-test \
//     lscr.io/linuxserver/openssh-server
//   PERISCOPE_FILES_LIVE=1 flutter test test/files_screen_live_test.dart
//
// A file that would replace one is asked about; a folder copies as one
// transfer whose Cancel stops all of it; and after the connection drops,
// Reconnect comes back to the folder that was open.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/files/files_screen.dart';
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

const String box = 'pscope-r3-ssh';

void main() {
  final live = Platform.environment['PERISCOPE_FILES_LIVE'] != null;

  // A shell line on the server, as its user.
  Future<String> remote(WidgetTester tester, String line) async {
    final r = await tester.runAsync(
      () => Process.run('docker', <String>['exec', '-u', 'dev', '-e', 'HOME=/config', box, 'sh', '-c', line]),
    );
    return (r!.stdout as String).trim();
  }

  late Directory here;
  late Future<bool> Function(Finder, {int seconds}) until;

  // The two-pane browser, this device's side at a folder of the test's
  // own, the server's at ~/up; the server's key trusted on the way.
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('periscope-files-live');
    addTearDown(() => dir.deleteSync(recursive: true));
    here = Directory('${dir.path}/here')..createSync();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    const host = Host(id: 'live', label: 'Box', address: '127.0.0.1', protocol: Protocol.ssh, port: 25922, username: 'dev');
    FlutterSecureStorage.setMockInitialValues(<String, String>{'host.live.password': 'periscope-test'});
    final settings = SettingsStore(directoryOverride: dir);
    final hosts = HostStore(directoryOverride: dir);
    await tester.runAsync(() async {
      await settings.load();
      await hosts.load();
      await hosts.update(host);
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
          theme: buildTheme(Brightness.dark),
          home: FilesScreen(host: host, initialPath: '/config/up', localStart: here.path),
        ),
      ),
    );
    until = (Finder what, {int seconds = 20}) async {
      // Small steps: each await on a real socket or file goes on only when
      // the test pumps, and a folder copy has thousands of them.
      for (var i = 0; i < seconds * 200; i++) {
        if (what.evaluate().isNotEmpty) return true;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 5));
      }
      return what.evaluate().isNotEmpty;
    };
    // The server's key, the first time (kept in the test's own folder).
    expect(await until(find.byType(AlertDialog)), isTrue, reason: 'asked to trust the key');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)).last);
  }

  Future<void> settle(WidgetTester tester, [int ms = 600]) async {
    for (var i = 0; i < ms ~/ 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 5));
    }
  }

  testWidgets('a tapped file that would replace one is asked about', (tester) async {
    await remote(tester, 'rm -rf ~/up && mkdir ~/up && echo OLD > ~/up/config.yml');
    await open(tester);
    File('${here.path}/config.yml').writeAsStringSync('NEW\n');
    File('${here.path}/fresh.txt').writeAsStringSync('NEW\n');
    expect(await until(find.text('config.yml')), isTrue, reason: 'the server\'s folder listed');
    await tester.tap(find.byIcon(PsIcons.arrowClockwise).first);
    expect(await until(find.text('fresh.txt')), isTrue, reason: 'this device\'s folder listed');

    // A new name: sent by the tap, no question.
    await tester.tap(find.text('fresh.txt'));
    expect(await until(find.text('fresh.txt sent to Box.')), isTrue);
    expect(find.text('Replace or Keep Both?'), findsNothing);
    expect(await remote(tester, 'cat ~/up/fresh.txt'), 'NEW');

    // A taken name: asked, and nothing sent while the question is open.
    await tester.tap(find.text('config.yml').first);
    expect(await until(find.text('Replace or Keep Both?')), isTrue, reason: 'asked');
    expect(find.text('Do the Same for the Rest'), findsNothing);
    await settle(tester);
    expect(await remote(tester, 'cat ~/up/config.yml'), 'OLD');
    await tester.tap(find.text('Skip'));
    await settle(tester);
    expect(await remote(tester, 'cat ~/up/config.yml; ls ~/up | wc -l'), 'OLD\n2');
    expect(find.text('1 file skipped'), findsOneWidget);

    // Keep Both: beside it, under a numbered name.
    await tester.tap(find.text('config.yml').first);
    expect(await until(find.text('Replace or Keep Both?')), isTrue);
    await tester.tap(find.text('Keep Both'));
    expect(await until(find.text('config (2).yml sent to Box.')), isTrue);
    expect(await remote(tester, 'cat ~/up/config.yml ~/up/config*2*.yml'), 'OLD\nNEW');

    // Replace.
    await tester.tap(find.text('config.yml').first);
    expect(await until(find.text('Replace or Keep Both?')), isTrue);
    await tester.tap(find.text('Replace'));
    expect(await until(find.text('config.yml sent to Box.')), isTrue);
    expect(await remote(tester, 'cat ~/up/config.yml'), 'NEW');

    // The same new name sent twice in a row, the second before the first
    // is through: the second is asked about, not sent over the first.
    File('${here.path}/twice.bin').writeAsBytesSync(List<int>.filled(3 * 1024 * 1024, 9));
    await tester.tap(find.byIcon(PsIcons.arrowClockwise).first);
    expect(await until(find.text('twice.bin')), isTrue);
    await tester.tap(find.text('twice.bin').first);
    await tester.tap(find.text('twice.bin').first);
    expect(await until(find.text('Replace or Keep Both?')), isTrue, reason: 'the second send is asked about');
    expect(find.textContaining('twice (2).bin'), findsOneWidget);
    await tester.tap(find.text('Keep Both'));
    expect(await until(find.text('twice (2).bin sent to Box.'), seconds: 40), isTrue);
    expect(await remote(tester, 'ls ~/up | grep -c twice; wc -c < ~/up/twice.bin'), '2\n3145728');
  }, skip: !live);

  testWidgets('a folder copies as one transfer, and Cancel stops all of it', (tester) async {
    await remote(tester, 'rm -rf ~/up && mkdir ~/up');
    await open(tester);
    final big = Directory('${here.path}/big')..createSync();
    Directory('${big.path}/deep/er').createSync(recursive: true);
    for (var i = 0; i < 400; i++) {
      File('${big.path}/${i.isEven ? '' : 'deep/'}f$i.bin').writeAsBytesSync(List<int>.filled(2048, i % 256));
    }
    File('${big.path}/deep/er/last.txt').writeAsStringSync('x');
    expect(await until(find.text('up')), isTrue, reason: 'the server\'s folder open');
    await tester.tap(find.byIcon(PsIcons.arrowClockwise).first);
    expect(await until(find.text('big')), isTrue);

    Future<void> copy() async {
      await tester.tap(find.byIcon(PsIcons.dotsThreeVertical).first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Copy to Box'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    // One row for the folder, counting its files; Cancel stops the lot.
    await copy();
    final counted = await until(find.textContaining(' of 401'));
    // ignore: avoid_print
    if (!counted) print('DEBUG ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList()}');
    expect(counted, isTrue, reason: 'one row, counted');
    expect(find.byTooltip('Cancel big'), findsOneWidget);
    expect(find.textContaining('f0.bin'), findsNothing, reason: 'no row per file');
    expect(await until(find.textContaining(RegExp(r'^[2-9]\d of 401$'))), isTrue, reason: 'some of it through');
    await tester.tap(find.byTooltip('Cancel big'));
    expect(await until(find.text('Canceled')), isTrue);
    final stopped = int.parse(await remote(tester, 'find ~/up/big -type f ! -name "*.periscope-part" | wc -l'));
    await settle(tester, 1500);
    final later = int.parse(await remote(tester, 'find ~/up/big -type f | wc -l'));
    // ignore: avoid_print
    print('canceled with $stopped of 401 files there; $later a moment later');
    expect(stopped, lessThan(401));
    expect(later, stopped, reason: 'nothing more arrived after Cancel, and no part file left');

    // Again, to the end: into the folder already there, each file that is
    // there asked about, once for the rest.
    await copy();
    if (stopped > 0) {
      expect(await until(find.text('Replace or Keep Both?')), isTrue, reason: 'files already there are asked about');
      await tester.tap(find.text('Do the Same for the Rest'));
      await tester.pump();
      await tester.tap(find.text('Replace'));
    }
    expect(await until(find.text('401 of 401'), seconds: 120), isTrue, reason: 'all of it copied');
    expect(await remote(tester, 'find ~/up/big -type f | wc -l; cat ~/up/big/deep/er/last.txt'), '401\nx');

    // And back: the server's folder to this device, beside the one here
    // (never replacing it), one row again.
    await tester.tap(find.text('Clear'));
    await tester.pump();
    for (var i = 0; i < 400 && find.byIcon(PsIcons.dotsThreeVertical).evaluate().length < 2; i++) {
      await settle(tester, 50);
    }
    expect(find.byIcon(PsIcons.dotsThreeVertical), findsNWidgets(2), reason: 'listed on the server');
    await tester.tap(find.byIcon(PsIcons.dotsThreeVertical).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Copy to This Computer'));
    await tester.pump();
    expect(await until(find.text('401 of 401'), seconds: 120), isTrue, reason: 'all of it back');
    final back = Directory('${here.path}/big (2)').listSync(recursive: true).whereType<File>().length;
    expect(back, 401);
  }, skip: !live);

  testWidgets('a folder copy stops with one reason when the connection drops; a download canceled while counting leaves nothing', (tester) async {
    await remote(tester, 'rm -rf ~/up && mkdir -p ~/up/deep/a/b/c && for i in \$(seq 1 300); do echo x > ~/up/deep/a/f\$i; done');
    await open(tester);
    final big = Directory('${here.path}/big')..createSync();
    for (var i = 0; i < 300; i++) {
      File('${big.path}/f$i.bin').writeAsBytesSync(List<int>.filled(2048, i % 256));
    }
    expect(await until(find.text('up')), isTrue);
    await tester.tap(find.byIcon(PsIcons.arrowClockwise).first);
    expect(await until(find.text('big')), isTrue);
    expect(await until(find.text('deep')), isTrue);

    // The server's folder to this device, canceled while it's still being
    // counted: no empty "deep" tree is left here.
    await tester.tap(find.byIcon(PsIcons.dotsThreeVertical).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Copy to This Computer'));
    await tester.pump();
    expect(await until(find.text('Counting…')), isTrue);
    await tester.tap(find.byTooltip('Cancel deep'));
    expect(await until(find.text('Canceled')), isTrue);
    await settle(tester, 500);
    expect(Directory('${here.path}/deep').existsSync(), isFalse, reason: 'nothing left behind');
    await tester.tap(find.text('Clear'));
    await tester.pump();

    // This device's folder to the server, the connection ended part way.
    await tester.tap(find.byIcon(PsIcons.dotsThreeVertical).first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Copy to Box'));
    await tester.pump();
    expect(await until(find.textContaining(RegExp(r'^[2-9]\d of 300$'))), isTrue, reason: 'some of it through');
    await tester.runAsync(() => Process.run('docker', <String>['exec', box, 'sh', '-c', 'for p in \$(pgrep -f sshd); do [ \$p != \$(cat /config/sshd.pid) ] && kill \$p; done']));
    expect(await until(find.text('The connection was lost.')), isTrue);
    await settle(tester, 1500);
    // One row, failed with the one reason; no "N files couldn't be copied".
    expect(find.textContaining("couldn't be copied"), findsNothing);
    expect(find.text('Failed'), findsOneWidget);
    expect(tester.widget<Tooltip>(find.ancestor(of: find.text('Failed'), matching: find.byType(Tooltip)).first).message, 'The connection was lost.');
  }, skip: !live);

  testWidgets('after the connection drops, Reconnect comes back to the folder', (tester) async {
    await remote(tester, 'rm -rf ~/up && mkdir -p ~/up/inner && echo x > ~/up/inner/here.txt');
    await open(tester);
    expect(await until(find.text('inner')), isTrue);
    await tester.tap(find.text('inner'));
    expect(await until(find.text('here.txt')), isTrue);

    // The server ends this connection (as a restart or a sleep would).
    await tester.runAsync(() => Process.run('docker', <String>['exec', box, 'sh', '-c', 'for p in \$(pgrep -f sshd); do [ \$p != \$(cat /config/sshd.pid) ] && kill \$p; done']));
    expect(await until(find.text('The connection was lost.')), isTrue, reason: 'said, in place of the list');
    expect(find.text('Try Again'), findsNothing);
    expect(find.text('here.txt'), findsNothing);
    await tester.tap(find.text('Reconnect'));
    expect(await until(find.text('here.txt')), isTrue, reason: 'back in the folder that was open');
    expect(find.text('The connection was lost.'), findsNothing);
    // A rename onto a name that's there is refused in the dialog; nothing
    // is replaced.
    await remote(tester, 'echo other > ~/up/inner/other.txt');
    await tester.tap(find.byIcon(PsIcons.arrowClockwise).last);
    expect(await until(find.text('other.txt')), isTrue);
    await tester.tap(find.byIcon(PsIcons.dotsThreeVertical).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Rename').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField), 'here.txt');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pump();
    expect(find.text('Something by that name is already there.'), findsOneWidget);
    expect(await remote(tester, 'cat ~/up/inner/here.txt ~/up/inner/other.txt'), 'x\nother');
    await tester.enterText(find.byType(TextField), 'renamed.txt');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pump();
    expect(await until(find.text('renamed.txt')), isTrue);
    expect(await remote(tester, 'cat ~/up/inner/here.txt ~/up/inner/renamed.txt'), 'x\nother');

    // And it works: a new folder shows.
    await remote(tester, 'mkdir ~/up/inner/made-later');
    await settle(tester, 800);
    await tester.tap(find.byIcon(PsIcons.arrowClockwise).last);
    expect(await until(find.text('made-later')), isTrue);
  }, skip: !live);
}
