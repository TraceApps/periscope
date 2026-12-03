import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/import/ssh_config.dart';
import 'package:periscope/features/tunnels/port_forward.dart';

List<SshConfigHost> _parse(
  String text, {
  Map<String, String> files = const {},
}) => parseSshConfig(
  text,
  home: '/home/me',
  localUser: 'me',
  readInclude: (p) => <String>[
    for (final e in files.entries)
      if (e.key == p) e.value,
  ],
);

void main() {
  test('first value wins, and Host * fills in what nothing set', () {
    final hosts = _parse('''
# work machines
Host web
    HostName web.example.com
    User deploy

Host db
    HostName 10.0.0.5
    Port 2222

Host *
    User admin
    Port 22
    ForwardAgent yes
''');
    expect(hosts.map((h) => h.alias), <String>['web', 'db']);
    final web = hosts[0];
    expect(web.hostName, 'web.example.com');
    expect(web.user, 'deploy', reason: 'its own User comes first');
    expect(web.port, 22);
    expect(web.forwardAgent, isTrue);
    final db = hosts[1];
    expect(db.user, 'admin', reason: 'from Host *');
    expect(db.port, 2222, reason: 'its own Port comes before Host *');
  });

  test('without HostName or User, the alias and the local user', () {
    final h = _parse('Host pi\n  Port 22\n').single;
    expect(h.hostName, 'pi');
    expect(h.user, 'me');
    expect(h.identityFiles, isEmpty);
  });

  test('patterns: wildcards match but make no host, negation excludes', () {
    final hosts = _parse('''
Host *.lan !printer.lan
    User pi
Host nas.lan printer.lan
    Port 5022
''');
    expect(hosts.map((h) => h.alias), <String>['nas.lan', 'printer.lan']);
    expect(hosts[0].user, 'pi');
    expect(hosts[1].user, 'me', reason: 'the negated pattern rules it out');
  });

  test('key files expand ~ and tokens, and keep their order', () {
    final h = _parse('''
Host git
    HostName github.com
    User git
    IdentityFile ~/.ssh/github_%r
    IdentityFile "%d/keys/with space/%h.pem"
    IdentityFile none
''').single;
    expect(h.identityFiles, <String>[
      '/home/me/.ssh/github_git',
      '/home/me/keys/with space/github.com.pem',
    ]);
  });

  test('Include reads other files in place', () {
    final hosts = _parse(
      'Include config.d/*\nHost *\n  User fallback\n',
      files: <String, String>{'config.d/*': 'Host box\n  HostName box.local\n'},
    );
    expect(hosts.single.alias, 'box');
    expect(hosts.single.hostName, 'box.local');
    expect(hosts.single.user, 'fallback');
  });

  test('Key=value and Key = value read like Key value', () {
    final h = _parse('Host a\n  HostName=1.2.3.4\n  Port = 2200\n').single;
    expect(h.hostName, '1.2.3.4');
    expect(h.port, 2200);
  });

  test('port forwards come along; what Periscope cannot do is named', () {
    final h = _parse('''
Host jumpy
    HostName 10.1.1.1
    ProxyJump bastion
    LocalForward 8080 localhost:80
    LocalForward 127.0.0.1:5433 [::1]:5432
    RemoteForward 9000 localhost:3000
    DynamicForward 1080
    LocalForward /tmp/sock /run/sock
Match host foo
    User nobody
''').single;
    expect(h.forwards, const <PortForward>[
      PortForward(
        kind: ForwardKind.local,
        listenPort: 8080,
        targetHost: 'localhost',
        targetPort: 80,
      ),
      PortForward(
        kind: ForwardKind.local,
        listenPort: 5433,
        targetHost: '::1',
        targetPort: 5432,
      ),
      PortForward(
        kind: ForwardKind.remote,
        listenPort: 9000,
        targetHost: 'localhost',
        targetPort: 3000,
      ),
      PortForward(kind: ForwardKind.dynamic, listenPort: 1080),
    ]);
    expect(h.user, 'me', reason: 'a Match block is skipped');
    // One hop by name becomes Connect Through.
    expect(h.jumpAlias, 'bastion');
    expect(h.unsupported, isNot(contains('ProxyJump bastion')));
    expect(h.unsupported, contains('LocalForward /tmp/sock /run/sock'));
    expect(h.unsupported, contains('Match'));
  });

  test('two names for one machine and account are one host', () {
    final hosts = _parse(
      'Host web web.example.com\n  HostName web.example.com\n',
    );
    expect(hosts.map((h) => h.alias), <String>['web']);
  });

  test('a second name for the same machine keeps its forwards and keys', () {
    final hosts = _parse('''
Host nas
  HostName 192.0.2.20
  User admin
  IdentityFile ~/.ssh/nas_key
Host storage
  HostName 192.0.2.20
  User admin
  LocalForward 8080 localhost:80
  IdentityFile ~/.ssh/other_key
''');
    final h = hosts.single;
    expect(h.alias, 'nas');
    expect(h.otherAliases, <String>['storage']);
    expect(h.identityFiles, <String>[
      '/home/me/.ssh/nas_key',
      '/home/me/.ssh/other_key',
    ]);
    expect(h.forwards.single.listenPort, 8080);
  });

  test('comments, blank lines and case in keywords', () {
    final h = _parse('''

# a comment
HOST Mini   # the mini PC
  HOSTNAME 192.168.1.9
  user   sam
''').single;
    expect(h.alias, 'Mini');
    expect(h.hostName, '192.168.1.9');
    expect(h.user, 'sam');
  });

  // The real thing as the reference: `ssh -G` prints how OpenSSH resolves a
  // host, and the parser must agree with it on everything it imports.
  test(
    'agrees with ssh -G',
    () async {
      const config = '''
Host web web2
    HostName %h.example.com
    User deploy
    IdentityFile ~/.ssh/deploy_%r
Host db
    Port 2222
    ForwardAgent yes
Host *.lan !printer.lan
    User pi
Host nas.lan printer.lan
    IdentityFile ~/.ssh/nas_key
    IdentityFile %d/keys/%n
Host *
    User admin
    ForwardAgent no
''';
      final dir = Directory.systemTemp.createTempSync('periscope_sshg_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/config')..writeAsStringSync(config);
      final home = Platform.environment['HOME']!;
      final user = Platform.environment['USER']!;
      final hosts = parseSshConfig(config, home: home, localUser: user);
      expect(hosts.length, 5);
      for (final h in hosts) {
        final r = await Process.run('ssh', <String>[
          '-G',
          '-F',
          file.path,
          h.alias,
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        final g = <String, List<String>>{};
        for (final line in (r.stdout as String).split('\n')) {
          final i = line.indexOf(' ');
          if (i > 0) {
            g
                .putIfAbsent(line.substring(0, i), () => <String>[])
                .add(line.substring(i + 1));
          }
        }
        expect(h.hostName, g['hostname']!.single, reason: h.alias);
        expect(h.user, g['user']!.single, reason: h.alias);
        expect('${h.port}', g['port']!.single, reason: h.alias);
        expect(
          h.forwardAgent ? 'yes' : 'no',
          g['forwardagent']!.single,
          reason: h.alias,
        );
        // ssh -G lists key files before expanding their % tokens (that
        // waits for connecting), so only token-free ones compare directly.
        final raw = g['identityfile'] ?? const <String>[];
        for (var i = 0; i < h.identityFiles.length; i++) {
          if (raw[i].contains('%')) continue;
          expect(
            h.identityFiles[i].replaceFirst(home, '~'),
            raw[i],
            reason: h.alias,
          );
        }
      }
    },
    skip: Process.runSync('which', <String>['ssh']).exitCode == 0
        ? false
        : 'needs ssh',
  );

  test('a chain of jumps, or one with a user or port, stays with ssh', () {
    final hosts = _parse('''
Host chained
    ProxyJump a,b
Host withuser
    ProxyJump me@bastion:2222
Host command
    ProxyCommand nc %h %p
Host direct
    ProxyJump none
''');
    final by = {for (final h in hosts) h.alias: h};
    expect(by['chained']!.jumpAlias, isNull);
    expect(by['chained']!.unsupported, contains('ProxyJump a,b'));
    expect(by['withuser']!.jumpAlias, isNull);
    expect(by['withuser']!.unsupported, contains('ProxyJump me@bastion:2222'));
    expect(by['command']!.unsupported, contains('ProxyCommand nc %h %p'));
    expect(by['direct']!.jumpAlias, isNull);
    expect(by['direct']!.unsupported, isEmpty);
  });
}
