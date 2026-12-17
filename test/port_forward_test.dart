import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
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

  /// Opens a SOCKS5 connection through [forward] to [host]:[port] on the
  /// server's side. Returns the socket's reader, positioned after the reply,
  /// and whatever data came in with the reply.
  Future<(Socket, StreamIterator<List<int>>, List<int>)> socks(
    ActiveForward forward,
    String host,
    int port,
  ) async {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      forward.boundPort,
    );
    final replies = StreamIterator<List<int>>(socket);
    final pending = <int>[];

    Future<List<int>> read(int n) async {
      while (pending.length < n && await replies.moveNext()) {
        pending.addAll(replies.current);
      }
      final out = pending.sublist(0, n.clamp(0, pending.length));
      pending.removeRange(0, out.length);
      return out;
    }

    socket.add(<int>[5, 1, 0]); // SOCKS5, one method: no authentication
    expect(await read(2), <int>[5, 0]);
    final name = ascii.encode(host);
    socket.add(<int>[5, 1, 0, 3, name.length, ...name, port >> 8, port & 255]);
    final reply = await read(10);
    expect(reply[1], 0, reason: 'SOCKS reply $reply');
    return (socket, replies, List<int>.of(pending));
  }

  Future<String> banner(StreamIterator<List<int>> replies, List<int> rest) async {
    final text = StringBuffer(latin1.decode(rest));
    while (!text.toString().contains('OpenSSH') && await replies.moveNext()) {
      text.write(latin1.decode(replies.current));
    }
    return text.toString();
  }

  test('SOCKS: connections go out through the server', () async {
    final forward = await ActiveForward.start(
      client,
      const PortForward(kind: ForwardKind.dynamic, listenPort: 0),
    );
    addTearDown(forward.close);
    final (socket, replies, rest) = await socks(forward, 'localhost', 22);
    addTearDown(socket.destroy);
    expect(await banner(replies, rest), startsWith('SSH-2.0-OpenSSH'));
  }, skip: skip);

  // dartssh2 before 4.4.1 counted every SOCKS connection ever opened against
  // maxConnections (128) and refused all of them after that. The target is
  // a plain service in the fixture: OpenSSH 10 turns away a source that
  // keeps opening connections to sshd without signing in.
  test('SOCKS: keeps working after more connections than its limit', () async {
    await Process.run('docker', <String>[
      'exec',
      '-d',
      'periscope-sshd',
      'sh',
      '-c',
      'nc -lk -p 7001 -e echo hello',
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final forward = await ActiveForward.start(
      client,
      const PortForward(kind: ForwardKind.dynamic, listenPort: 0),
    );
    addTearDown(forward.close);
    for (var i = 0; i < 140; i++) {
      final (socket, replies, rest) = await socks(forward, '127.0.0.1', 7001);
      final text = StringBuffer(latin1.decode(rest));
      while (!text.toString().contains('hello') && await replies.moveNext()) {
        text.write(latin1.decode(replies.current));
      }
      expect(text.toString(), startsWith('hello'), reason: 'connection ${i + 1}');
      socket.destroy();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  // dartssh2 before 4.4.1 could cut a large SOCKS download short.
  test('SOCKS: a large download arrives whole', () async {
    const size = 32 * 1024 * 1024;
    final made = await Process.run('docker', <String>[
      'exec',
      'periscope-sshd',
      'sh',
      '-c',
      'head -c $size /dev/urandom > /tmp/big && sha256sum /tmp/big',
    ]);
    final expected = (made.stdout as String).split(' ').first;
    await Process.run('docker', <String>[
      'exec',
      '-d',
      'periscope-sshd',
      'sh',
      '-c',
      'nc -l -p 7000 < /tmp/big',
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 500));

    final forward = await ActiveForward.start(
      client,
      const PortForward(kind: ForwardKind.dynamic, listenPort: 0),
    );
    addTearDown(forward.close);
    final (socket, replies, rest) = await socks(forward, '127.0.0.1', 7000);
    addTearDown(socket.destroy);
    final sink = _DigestSink();
    final hash = sha256.startChunkedConversion(sink)..add(rest);
    var received = rest.length;
    while (await replies.moveNext().timeout(const Duration(seconds: 30))) {
      hash.add(replies.current);
      received += replies.current.length;
    }
    hash.close();
    expect(received, size);
    expect(sink.value.toString(), expected);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));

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

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
