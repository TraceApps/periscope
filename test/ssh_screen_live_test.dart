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
// (Another server: PERISCOPE_SSH_LIVE_BOX=name:port:user:password, a
// container that docker stop and start bring back.)
//
// It connects (the connecting page first), loses the server (docker stop)
// and finds it again (docker start), then exits: the reconnecting note
// counting down, and after an exit the terminal still in sight under the
// ended bar, carried on in by Reconnect.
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
import 'package:periscope/features/lock/app_lock.dart';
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
  final box = (Platform.environment['PERISCOPE_SSH_LIVE_BOX'] ?? 'periscope-sshd:2299:jay:correct-horse').split(':');
  final name = box[0];
  final port = int.parse(box[1]);
  final user = box[2];
  final at = '$user@127.0.0.1:$port';

  // The SSH screen on a host at the test server, and a way to wait for
  // what it shows while real sockets work.
  Future<Future<bool> Function(Finder, {int seconds})> open(WidgetTester tester, {bool saved = true, AppLock? lock}) async {
    final dir = Directory.systemTemp.createTempSync('periscope-ssh-live');
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    final host = Host(id: 'live', label: 'Live SSH', address: '127.0.0.1', protocol: Protocol.ssh, port: port, username: user);
    FlutterSecureStorage.setMockInitialValues(<String, String>{if (saved) 'host.live.password': box[3]});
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
        lock: lock,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: SshScreen(host: host),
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
    expect(await until(find.text(at)), isTrue, reason: 'connected');
  }

  testWidgets('connects, reconnects after a drop, ends after an exit', (tester) async {
    final until = await open(tester);
    // The connecting page, then the server's key to trust.
    await connect(tester, until);

    // The server goes away: the note counts down; back, it's in again.
    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', name]));
    expect(await until(find.textContaining('Reconnecting in')), isTrue, reason: 'retrying after a drop');
    await tester.runAsync(() async {
      await Process.run('docker', <String>['start', name]);
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    final back = await until(find.text(at), seconds: 40);
    if (!back) {
      // ignore: avoid_print
      print('DEBUG ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList()}');
    }
    expect(back, isTrue, reason: 'back in after the drop');
    expect(find.textContaining('Reconnecting'), findsNothing);

    // An exit: ended, with Reconnect, never retried; the terminal stays in
    // sight with what it printed, under the bar.
    final terminal = tester.widget<TerminalView>(find.byType(TerminalView)).terminal;
    terminal.textInput('echo MARK-\$((40+2)); exit\r');
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    expect(await until(find.text('The session ended.')), isTrue, reason: 'ended after exit');
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.byType(TerminalView), findsOneWidget, reason: 'the terminal is still shown');
    expect(tester.widget<TerminalView>(find.byType(TerminalView)).readOnly, isTrue);
    String held() => terminal.buffer.getText();
    expect(held(), contains('MARK-42'));

    // Reconnect: the same terminal, a new shell under what was there, and
    // while it tries the reconnecting note is over it (never a terminal
    // that looks live while keys go nowhere).
    await tester.tap(find.text('Reconnect'));
    await tester.pump();
    expect(find.textContaining('Reconnecting (1 of 3)'), findsWidgets);
    expect(find.text('The session ended.'), findsNothing);
    // In again once the bar has gone and the new shell has greeted.
    for (var i = 0; i < 200 && (find.text('The session ended.').evaluate().isNotEmpty || 'Welcome'.allMatches(held()).length < 3); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('The session ended.'), findsNothing);
    expect(find.text(at), findsOneWidget);
    expect(identical(tester.widget<TerminalView>(find.byType(TerminalView)).terminal, terminal), isTrue);
    terminal.textInput('echo AGAIN-\$((40+3))\r');
    for (var i = 0; i < 50 && !held().contains('AGAIN-43'); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(held(), allOf(contains('MARK-42'), contains('AGAIN-43')));

    // Out again, so nothing of the connection is left running.
    terminal.textInput('exit\r');
    expect(await until(find.text('The session ended.')), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }, skip: !live);

  testWidgets('a typed password is not asked for again when it reconnects', (tester) async {
    final lock = _Lock();
    final until = await open(tester, saved: false, lock: lock);
    // The key to trust, then the password, typed once.
    expect(await until(find.byType(AlertDialog)), isTrue);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)).last);
    expect(await until(find.byType(TextField)), isTrue, reason: 'asked for the password');
    await tester.enterText(find.byType(TextField), box[3]);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)).last);
    expect(await until(find.text(at)), isTrue, reason: 'connected');
    expect(find.byType(TextField), findsNothing);

    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', name]));
    expect(await until(find.textContaining('Reconnecting in')), isTrue);
    await tester.runAsync(() async {
      await Process.run('docker', <String>['start', name]);
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    // Back in by itself: at no point a password dialog over the note.
    var asked = false;
    for (var i = 0; i < 400 && find.textContaining('Reconnecting').evaluate().isNotEmpty; i++) {
      asked = asked || find.byType(TextField).evaluate().isNotEmpty;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 100 && find.text(at).evaluate().isEmpty; i++) {
      asked = asked || find.byType(TextField).evaluate().isNotEmpty;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    asked = asked || find.byType(TextField).evaluate().isNotEmpty;
    expect(asked, isFalse, reason: 'the password was asked for again');
    expect(find.text(at), findsOneWidget);
    final terminal = tester.widget<TerminalView>(find.byType(TerminalView)).terminal;
    terminal.textInput('echo BACK-\$((40+2))\r');
    for (var i = 0; i < 50 && !terminal.buffer.getText().contains('BACK-42'); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(terminal.buffer.getText(), contains('BACK-42'), reason: 'signed in again');

    // The app locks (and is unlocked): the typed password isn't kept past
    // that, so the next reconnect asks for it again.
    lock.set(true);
    lock.set(false);
    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', name]));
    expect(await until(find.textContaining('Reconnecting in')), isTrue);
    await tester.runAsync(() async {
      await Process.run('docker', <String>['start', name]);
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    expect(await until(find.byType(TextField), seconds: 40), isTrue, reason: 'asked again after the lock');
    await tester.enterText(find.byType(TextField), box[3]);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)).last);
    expect(await until(find.text(at), seconds: 30), isTrue, reason: 'in again');

    // A password saved for the host since (Edit Host) is the newer word:
    // it is tried on the next reconnect, not the one typed before. Here a
    // wrong one is saved, so it shows by being refused.
    await tester.runAsync(() => Vault().setPassword('live', 'not-the-password'));
    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', name]));
    expect(await until(find.textContaining('Reconnecting in')), isTrue);
    await tester.runAsync(() async {
      await Process.run('docker', <String>['start', name]);
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    expect(await until(find.text('The host refused that sign-in.'), seconds: 40), isTrue, reason: 'the saved one was tried (and refused), not the typed one');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }, skip: !live);

  testWidgets('gives up after three tries, with Reconnect', (tester) async {
    final until = await open(tester);
    await connect(tester, until);
    await tester.runAsync(() => Process.run('docker', <String>['stop', '-t', '0', name]));
    expect(await until(find.textContaining('(1 of 3)')), isTrue);
    expect(await until(find.textContaining('(3 of 3)'), seconds: 30), isTrue);
    expect(await until(find.text('The connection was lost.'), seconds: 30), isTrue, reason: 'ended after three tries');
    expect(find.text('Reconnect'), findsOneWidget);
    await tester.runAsync(() => Process.run('docker', <String>['start', name]));
  }, skip: !live);
}

/// A lock the test turns on and off (the app's own needs a PIN set).
class _Lock extends AppLock {
  _Lock() : super(settings: SettingsStore(directoryOverride: Directory.systemTemp), vault: Vault());
  bool _on = false;

  @override
  bool get locked => _on;

  void set(bool on) {
    _on = on;
    notifyListeners();
  }
}
