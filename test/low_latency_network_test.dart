import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/platform/low_latency_network.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/sessions/session_manager.dart';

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
  const channel = MethodChannel('test/network');

  test('the lock is held exactly while a session is open', () async {
    final calls = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'lowLatency');
          calls.add(call.arguments);
          return null;
        });
    final sessions = SessionManager();
    final network = LowLatencyNetwork(
      sessions: sessions,
      channel: channel,
      enabled: true,
    )..start();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);

    final a = sessions.open(_msi, SessionKind.desktop);
    final b = sessions.open(_pi, SessionKind.terminal);
    await Future<void>.delayed(Duration.zero);
    expect(calls, <Object?>[true]);

    sessions.close(a.id);
    await Future<void>.delayed(Duration.zero);
    expect(calls, <Object?>[true]);

    sessions.close(b.id);
    await Future<void>.delayed(Duration.zero);
    expect(calls, <Object?>[true, false]);
    network.dispose();
  });
}
