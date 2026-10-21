// The SSH terminal against a real SSH server (run on purpose only):
//
//   docker run -d --name periscope-sshd -p 127.0.0.1:2299:22 alpine:3.21 sh -c \
//     "(command -v sshd || apk add openssh); ssh-keygen -A; \
//      id jay || (adduser -D -s /bin/sh jay && echo jay:correct-horse | chpasswd); \
//      sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config; \
//      exec /usr/sbin/sshd -D -e"
//
// (Each step safe to run again: the test stops and starts the container.)
//   PERISCOPE_SSH_LIVE=1 flutter test test/ssh_screen_live_test.dart
//
// It connects (the connecting page first), loses the server (docker stop)
// and finds it again (docker start), then exits: the reconnecting note
// counting down, and the ended page after an exit.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/app/app_scope.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/data/host_store.dart';
import 'package:periscope/features/hosts/data/reachability_probe.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/keys/key_store.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/terminal/ssh_screen.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/features/wake/wake_service.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:xterm/xterm.dart';

void main() {
  final live = Platform.environment['PERISCOPE_SSH_LIVE'] != null;

  // The SSH screen on a host at the test server, and a way to wait for
  // what it shows while real sockets work.
  Future<Future<bool> Function(Finder, {int seconds})> open(WidgetTester tester) async {
    final dir = Directory.systemTemp.createTempSync('periscope-ssh-live');
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    const host = Host(id: 'live', label: 'Live SSH', address: '127.0.0.1', protocol: Protocol.ssh, port: 2299, username: 'jay');
    FlutterSecureStorage.setMockInitialValues(<String, String>{'host.live.password': 'correct-horse'});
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
          home: const SshScreen(host: host),
        ),
      ),
    );
    // Real sockets: pumped until [what] shows (or a while has passed).
    Future<bool> until(Finder what, {int seconds = 20}) async {
      for (var i = 0; i < seconds * 10; i++) {
        if (what.evaluate().isNotEmpty) return true;
        // Real time for the sockets, and the same on the test's clock for
        // the app's own timers (the countdown).
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      return what.evaluate().isNotEmpty;
    }

    return until;
  }

  // Connects, trusting the server's key on the way.
  Future<void> connect(WidgetTester tester, Future<bool> Function(Finder, {int seconds}) until) async {
    expect(find.text('Cancel'), findsWidgets);
    expect(await until(find.byType(AlertDialog)), isTrue);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)).last);
    expect(await until(find.text('jay@127.0.0.1:2299')), isTrue, reason: 'connected');
  }

  testWidgets('connects, reconnects after a drop, ends after an exit', (tester) async {
    final until = await open(tester);
    // The connecting page, then the server's key to trust.
    await connect(tester, until);

    // The server goes away: the note counts down; back, it's in again.
    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', 'periscope-sshd']));
    expect(await until(find.textContaining('Reconnecting in')), isTrue, reason: 'retrying after a drop');
    await tester.runAsync(() async {
      await Process.run('docker', <String>['start', 'periscope-sshd']);
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    final back = await until(find.text('jay@127.0.0.1:2299'), seconds: 40);
    if (!back) {
      // ignore: avoid_print
      print('DEBUG ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList()}');
    }
    expect(back, isTrue, reason: 'back in after the drop');
    expect(find.textContaining('Reconnecting'), findsNothing);

    // An exit: ended, with Reconnect, never retried.
    tester.widget<TerminalView>(find.byType(TerminalView)).terminal.textInput('exit\r');
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    expect(await until(find.text('The session ended.')), isTrue, reason: 'ended after exit');
    expect(find.text('Reconnect'), findsOneWidget);
  }, skip: !live);

  testWidgets('gives up after three tries, with Reconnect', (tester) async {
    final until = await open(tester);
    await connect(tester, until);
    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', 'periscope-sshd']));
    expect(await until(find.textContaining('(1 of 3)')), isTrue);
    expect(await until(find.textContaining('(3 of 3)'), seconds: 30), isTrue);
    expect(await until(find.text('The connection was lost.'), seconds: 30), isTrue, reason: 'ended after three tries');
    expect(find.text('Reconnect'), findsOneWidget);
    await tester.runAsync(() => Process.run('docker', <String>['start', 'periscope-sshd']));
  }, skip: !live);
}
