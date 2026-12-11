import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/tunnels/port_forward.dart';

/// Needs the sshd fixture (test/fixtures/sshd) and PERISCOPE_SSHD=host:port.
void main() {
  test('forwards survive a JSON round trip', () {
    const f = PortForward(
      kind: ForwardKind.remote,
      listenPort: 9000,
      targetHost: '192.0.2.5',
      targetPort: 8080,
    );
    expect(PortForward.fromJson(f.toJson()), f);
    expect(PortForward.fromJson(<String, Object?>{'kind': 'nope'}), isNull);
  });

  test('kinds and summaries come from the translations', () {
    final l = lookupAppLocalizations(const Locale('en'));
    expect(
      <String>[for (final k in ForwardKind.values) k.label(l)],
      <String>['Local', 'Remote', 'SOCKS'],
    );
    const remote = PortForward(
      kind: ForwardKind.remote,
      listenPort: 9000,
      targetHost: '192.0.2.5',
      targetPort: 8080,
    );
    expect(remote.summary(l), 'server:9000 → 192.0.2.5:8080');
    const local = PortForward(
      kind: ForwardKind.local,
      listenPort: 8080,
      targetPort: 80,
    );
    expect(local.summary(l), '8080 → localhost:80');
    const socks = PortForward(kind: ForwardKind.dynamic, listenPort: 1080);
    expect(socks.summary(l), 'SOCKS on 1080');
    expect(
      l.tunnelsTraffic(1, '2 KB', '3 KB'),
      '1 connection, 2 KB in, 3 KB out',
    );
    expect(
      const RemoteListenRefused(9000).toString(),
      'The server refused to listen on port 9000.',
    );
  });

  final target = Platform.environment['PERISCOPE_SSHD'];
  final skip = target == null ? 'set PERISCOPE_SSHD=host:port to run' : false;

  late SSHClient client;

  setUp(() async {
    if (target == null) return;
    final parts = target.split(':');
    client = SSHClient(
      await SSHSocket.connect(parts.first, int.parse(parts.last)),
      username: 'periscope',
      onPasswordRequest: () => 'periscope',
      onVerifyHostKey: (_, _) => true,
    );
    await client.authenticated;
  });

  tearDown(() {
    if (target != null) client.close();
  });

  /// Reads until [marker] shows up or a few seconds pass.
  Future<String> readUntil(Stream<List<int>> stream, String marker) async {
    final buffer = StringBuffer();
    await for (final chunk in stream.timeout(const Duration(seconds: 5))) {
      buffer.write(latin1.decode(chunk));
      if (buffer.toString().contains(marker)) break;
    }
    return buffer.toString();
  }

  test('local: a port here reaches the server side', () async {
    final forward = await ActiveForward.start(
      client,
      const PortForward(kind: ForwardKind.local, listenPort: 0, targetPort: 22),
    );
    addTearDown(forward.close);
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      forward.boundPort,
    );
    addTearDown(socket.destroy);
    expect(await readUntil(socket, 'OpenSSH'), startsWith('SSH-2.0-OpenSSH'));
    expect(forward.connections, 1);
    expect(forward.bytesIn, greaterThan(0));
  }, skip: skip);

  test('remote: a port on the server reaches a service here', () async {
    final local = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(local.close);
    local.listen((s) {
      s.write('hello from here\n');
      unawaited(s.flush().then((_) => s.close()));
    });

    final forward = await ActiveForward.start(
      client,
      PortForward(
        kind: ForwardKind.remote,
        listenPort: 9000,
        targetHost: '127.0.0.1',
        targetPort: local.port,
      ),
    );
    addTearDown(forward.close);

    final result = await Process.run('docker', <String>[
      'exec',
      'periscope-sshd',
      'sh',
      '-c',
      'nc -w 3 127.0.0.1 9000 < /dev/null',
    ]);
    expect(result.stdout, contains('hello from here'));
    expect(forward.connections, 1);
  }, skip: skip);

  test('SOCKS: connections go out through the server', () async {
    final forward = await ActiveForward.start(
      client,
      const PortForward(kind: ForwardKind.dynamic, listenPort: 0),
    );
    addTearDown(forward.close);
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      forward.boundPort,
    );
    addTearDown(socket.destroy);
    final replies = StreamIterator<List<int>>(socket);

    Future<List<int>> read(int n) async {
      final out = <int>[];
      while (out.length < n && await replies.moveNext()) {
        out.addAll(replies.current);
      }
      return out;
    }

    socket.add(<int>[5, 1, 0]); // SOCKS5, one method: no authentication
    expect(await read(2), <int>[5, 0]);
    final host = ascii.encode('localhost');
    socket.add(<int>[5, 1, 0, 3, host.length, ...host, 0, 22]);
    final reply = await read(10);
    expect(reply[1], 0, reason: 'SOCKS reply $reply');
    final rest = reply.length > 10 ? reply.sublist(10) : <int>[];
    final banner = StringBuffer(latin1.decode(rest));
    while (!banner.toString().contains('OpenSSH') && await replies.moveNext()) {
      banner.write(latin1.decode(replies.current));
    }
    expect(banner.toString(), startsWith('SSH-2.0-OpenSSH'));
  }, skip: skip);

  // The Connect Through case: a VNC server only the SSH host can reach.
  // PERISCOPE_TUNNEL_TARGET names it as the SSH host resolves it.
  final hidden = Platform.environment['PERISCOPE_TUNNEL_TARGET'];
  test(
    'local: reaches a server only the SSH host can see',
    () async {
      final parts = hidden!.split(':');
      final forward = await ActiveForward.start(
        client,
        PortForward(
          kind: ForwardKind.local,
          listenPort: 0,
          targetHost: parts.first,
          targetPort: int.parse(parts.last),
        ),
      );
      addTearDown(forward.close);
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        forward.boundPort,
      );
      addTearDown(socket.destroy);
      expect(await readUntil(socket, 'RFB'), startsWith('RFB 003.'));
    },
    skip: skip != false
        ? skip
        : (hidden == null
              ? 'set PERISCOPE_TUNNEL_TARGET=host:port to run'
              : false),
  );
}
