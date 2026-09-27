import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/known_hosts.dart';
import 'package:periscope/features/terminal/ssh_client_service.dart';

/// Jump hosts (Connect Through for SSH, OpenSSH's ProxyJump) against a real
/// OpenSSH server, run for the test as this user on a spare port: the
/// server is its own jump host, once and then twice over.
void main() {
  const sshd = '/usr/bin/sshd';
  final tools = <String>[sshd, '/usr/bin/ssh-keygen'];
  final missing = tools.where((t) => !File(t).existsSync()).toList();

  late Directory dir;
  late Process server;
  late int port;

  Future<String> keygen(String name, String type) async {
    final path = '${dir.path}/$name';
    final r = await Process.run('/usr/bin/ssh-keygen', <String>[
      '-q',
      '-t',
      type,
      if (type == 'rsa') ...<String>['-b', '2048'],
      '-N',
      '',
      '-C',
      name,
      '-f',
      path,
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    return path;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('periscope_jump_');
    port = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0).then((
      s,
    ) async {
      final p = s.port;
      await s.close();
      return p;
    });
    await keygen('host_key', 'ed25519');
    final login = await keygen('login', 'ed25519');
    File('${dir.path}/authorized_keys')
        .writeAsStringSync(File('$login.pub').readAsStringSync());
    File('${dir.path}/sshd_config').writeAsStringSync('''
Port $port
ListenAddress 127.0.0.1
HostKey ${dir.path}/host_key
AuthorizedKeysFile ${dir.path}/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
AllowTcpForwarding yes
PidFile ${dir.path}/sshd.pid
''');
    server = await Process.start(sshd, <String>[
      '-D',
      '-e',
      '-f',
      '${dir.path}/sshd_config',
    ]);
    // Up once it accepts connections.
    for (var i = 0; i < 50; i++) {
      try {
        final s = await Socket.connect('127.0.0.1', port);
        s.destroy();
        break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  tearDown(() async {
    server.kill();
    await server.exitCode;
    dir.deleteSync(recursive: true);
  });

  SSHKeyPair pair(String name) =>
      SSHKeyPair.fromPem(File('${dir.path}/$name').readAsStringSync()).first;

  Future<KnownHosts> trusted() async {
    final known = KnownHosts(directoryOverride: dir);
    await known.load();
    final fp = await Process.run('/usr/bin/ssh-keygen', <String>[
      '-l',
      '-E',
      'sha256',
      '-f',
      '${dir.path}/host_key.pub',
    ]);
    await known.trust('127.0.0.1:$port', (fp.stdout as String).split(' ')[1]);
    return known;
  }

  Future<SSHClient> open(KnownHosts known, {SSHClient? via}) async {
    final result = await const SshClientService().openClient(
      host: '127.0.0.1',
      port: port,
      username: Platform.environment['USER']!,
      knownHosts: known,
      identities: <SSHKeyPair>[pair('login')],
      via: via,
    );
    expect(result, isA<SshClientOpen>(), reason: '$result');
    return (result as SshClientOpen).client;
  }

  Future<String> run(SSHClient client, String command) async =>
      terminalDecoder.convert(await client.run(command)).trim();

  test('signs in through a jump host, and through a chain of them', () async {
    final known = await trusted();
    final jump = await open(known);
    final through = await open(known, via: jump);
    expect(await run(through, 'echo through'), 'through');

    // Another hop on top: the chain as far as it goes.
    final further = await open(known, via: through);
    expect(await run(further, 'echo further'), 'further');

    // Closed from the far end in, as the app does: each connection before
    // the one it goes through.
    further.close();
    await further.done.timeout(const Duration(seconds: 10));
    through.close();
    await through.done.timeout(const Duration(seconds: 10));
    jump.close();
    await jump.done.timeout(const Duration(seconds: 10));
  }, skip: missing.isEmpty ? false : 'needs ${missing.join(', ')}');

  test("a host the jump host can't reach fails as unreachable", () async {
    final known = await trusted();
    final jump = await open(known);
    final result = await const SshClientService().openClient(
      host: '127.0.0.1',
      port: 1,
      username: Platform.environment['USER']!,
      knownHosts: known,
      identities: <SSHKeyPair>[pair('login')],
      via: jump,
    );
    expect(result, isA<SshFailed>());
    jump.close();
  }, skip: missing.isEmpty ? false : 'needs ${missing.join(', ')}');
}
