import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/keep_alive.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/tunnels/tunnel_manager.dart';

const _msi = Host(
  id: 'm',
  label: 'Office',
  address: '1',
  protocol: Protocol.rdp,
  port: 3389,
);
const _pi = Host(
  id: 'p',
  label: 'Pi',
  address: '2',
  protocol: Protocol.ssh,
  port: 22,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/keepalive');
  late List<MethodCall> calls;
  late Directory dir;
  late SettingsStore settings;
  late SessionManager sessions;
  late SessionKeepAlive keepAlive;

  setUp(() async {
    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    dir = Directory.systemTemp.createTempSync('periscope_keepalive_');
    settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    sessions = SessionManager();
    keepAlive = SessionKeepAlive(
      sessions: sessions,
      tunnels: TunnelManager(),
      settings: settings,
      channel: channel,
      enabled: true,
    )..start();
  });

  tearDown(() {
    keepAlive.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('nothing open shows nothing', () async {
    await settle();
    expect(calls, isEmpty);
  });

  test('one session names its host; a second counts them', () async {
    sessions.open(_msi, SessionKind.desktop);
    await settle();
    expect(calls.single.method, 'show');
    expect((calls.single.arguments as Map)['title'], 'Connected to Office');

    sessions.open(_pi, SessionKind.terminal);
    await settle();
    expect(calls.last.method, 'show');
    expect((calls.last.arguments as Map)['title'], '2 connections open');
    expect((calls.last.arguments as Map)['text'], 'Office, Pi');
  });

  test('two tabs to one host count once', () async {
    sessions
      ..open(_pi, SessionKind.terminal)
      ..open(_pi, SessionKind.files);
    await settle();
    expect((calls.last.arguments as Map)['title'], 'Connected to Pi');
  });

  test('switching tabs does not repost the notification', () async {
    final a = sessions.open(_msi, SessionKind.desktop);
    sessions.open(_pi, SessionKind.terminal);
    await settle();
    final before = calls.length;
    sessions.select(a.id);
    await settle();
    expect(calls, hasLength(before));
  });

  test('closing the last session hides it', () async {
    final s = sessions.open(_msi, SessionKind.desktop);
    await settle();
    sessions.close(s.id);
    await settle();
    expect(calls.last.method, 'hide');
  });

  test('Disconnect All from the notification closes every session', () async {
    sessions
      ..open(_msi, SessionKind.desktop)
      ..open(_pi, SessionKind.terminal);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('disconnectAll')),
          (_) {},
        );
    await settle();
    expect(sessions.sessions, isEmpty);
    expect(calls.last.method, 'hide');
  });

  test('turning the setting off hides it; on shows it again', () async {
    sessions.open(_msi, SessionKind.desktop);
    await settle();
    await settings.setStayConnected(false);
    await settle();
    expect(calls.last.method, 'hide');
    await settings.setStayConnected(true);
    await settle();
    expect(calls.last.method, 'show');
  });
}
