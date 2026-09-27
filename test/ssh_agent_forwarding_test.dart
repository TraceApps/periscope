import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/known_hosts.dart';
import 'package:periscope/features/terminal/ssh_agent.dart';
import 'package:periscope/features/terminal/ssh_client_service.dart';

/// Agent forwarding against a real OpenSSH server, run for the test as this
/// user on a spare port: the server must see Periscope's keys by name, and
/// be able to sign in onward with them without ever holding them.
void main() {
  const sshd = '/usr/bin/sshd';
  final tools = <String>[
    sshd,
    '/usr/bin/ssh',
    '/usr/bin/ssh-add',
    '/usr/bin/ssh-keygen',
  ];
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
    dir = Directory.systemTemp.createTempSync('periscope_agent_');
    port = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0).then((
      s,
    ) async {
      final p = s.port;
      await s.close();
      return p;
    });
    await keygen('host_key', 'ed25519');
    final login = await keygen('login', 'ed25519');
    await keygen('laptop', 'ed25519');
    final onward = await keygen('work-rsa', 'rsa');
    // Signing in takes the login key; the onward hop takes work-rsa, which
    // only the forwarded agent has.
    File('${dir.path}/authorized_keys').writeAsStringSync(
      '${File('$login.pub').readAsStringSync()}'
      '${File('$onward.pub').readAsStringSync()}',
    );
    File('${dir.path}/sshd_config').writeAsStringSync('''
Port $port
ListenAddress 127.0.0.1
HostKey ${dir.path}/host_key
AuthorizedKeysFile ${dir.path}/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
AllowAgentForwarding yes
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

  Future<(SSHClient, List<String>)> connect() async {
    final hostPub = File('${dir.path}/host_key.pub').readAsStringSync();
    final known = KnownHosts(directoryOverride: dir);
    await known.load();
    // Trust the server's key as a user would after checking it.
    final fp = await Process.run('/usr/bin/ssh-keygen', <String>[
      '-l',
      '-E',
      'sha256',
      '-f',
      '${dir.path}/host_key.pub',
    ]);
    expect(hostPub, isNotEmpty);
    await known.trust('127.0.0.1:$port', (fp.stdout as String).split(' ')[1]);

    final signed = <String>[];
    final agent = PeriscopeAgent(<(String, SSHKeyPair)>[
      ('laptop', pair('laptop')),
      ('work-rsa', pair('work-rsa')),
    ], onSigned: signed.add);
    final result = await const SshClientService().openClient(
      host: '127.0.0.1',
      port: port,
      username: Platform.environment['USER']!,
      knownHosts: known,
      identities: <SSHKeyPair>[pair('login')],
      agent: agent,
    );
    expect(result, isA<SshClientOpen>(), reason: '$result');
    return ((result as SshClientOpen).client, signed);
  }

  Future<(int?, String)> run(SSHClient client, String command) async {
    final session = await client.execute(command);
    final out = StringBuffer();
    final err = StringBuffer();
    final a = session.stdout.listen(
      (d) => out.write(terminalDecoder.convert(d)),
    );
    final b = session.stderr.listen(
      (d) => err.write(terminalDecoder.convert(d)),
    );
    await session.done;
    await a.cancel();
    await b.cancel();
    return (session.exitCode, '$out$err');
  }

  test('the server sees the lent keys by name', () async {
    final (client, _) = await connect();
    final (code, out) = await run(client, 'ssh-add -l');
    client.close();
    expect(code, 0, reason: out);
    expect(out, contains('laptop'));
    expect(out, contains('work-rsa'));
    expect(out, contains('(ED25519)'));
    expect(out, contains('(RSA)'));
  }, skip: missing.isEmpty ? false : 'needs ${missing.join(', ')}');

  test('the server signs in onward with a lent key it never holds', () async {
    final (client, signed) = await connect();
    final (code, out) = await run(
      client,
      'ssh -F /dev/null -o BatchMode=yes -o IdentityFile=none '
      '-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null '
      '-o LogLevel=ERROR -p $port 127.0.0.1 echo onward-ok',
    );
    client.close();
    expect(code, 0, reason: out);
    expect(out, contains('onward-ok'));
    // Only the key the onward server accepts is ever used to sign.
    expect(signed, <String>['work-rsa']);
  }, skip: missing.isEmpty ? false : 'needs ${missing.join(', ')}');

  test('without an agent, nothing is forwarded', () async {
    final hostKnown = KnownHosts(directoryOverride: dir);
    await hostKnown.load();
    final fp = await Process.run('/usr/bin/ssh-keygen', <String>[
      '-l',
      '-E',
      'sha256',
      '-f',
      '${dir.path}/host_key.pub',
    ]);
    await hostKnown.trust(
      '127.0.0.1:$port',
      (fp.stdout as String).split(' ')[1],
    );
    final result = await const SshClientService().openClient(
      host: '127.0.0.1',
      port: port,
      username: Platform.environment['USER']!,
      knownHosts: hostKnown,
      identities: <SSHKeyPair>[pair('login')],
    );
    final client = (result as SshClientOpen).client;
    final (_, out) = await run(client, 'echo "sock=\$SSH_AUTH_SOCK"');
    client.close();
    expect(out.trim(), 'sock=');
  }, skip: missing.isEmpty ? false : 'needs ${missing.join(', ')}');
}
