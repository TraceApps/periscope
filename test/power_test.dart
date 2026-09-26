import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/power/power.dart';

Host _host(String id, Protocol p, {String address = '198.51.100.159'}) =>
    Host(id: id, label: id, address: address, protocol: p, port: p.defaultPort);

HostOs _os(String id) =>
    HostOs(id: id, name: id, source: OsSource.ssh, checked: DateTime(2026));

/// Runs the sleep command with every tool it could reach stubbed out, so
/// nothing real is ever put to sleep. [works] names the stubs that succeed.
Future<ProcessResult> _sleepWith(Set<String> works, {String uid = '1000'}) {
  final dir = Directory.systemTemp.createTempSync('periscope-power');
  for (final tool in <String>[
    'systemctl',
    'loginctl',
    'pmset',
    'pm-suspend',
    'zzz',
    'sudo',
  ]) {
    final f = File('${dir.path}/$tool')
      ..writeAsStringSync(
        '#!/bin/sh\necho "\$0 \$*" >> ${dir.path}/calls\n'
        'exit ${works.contains(tool) ? 0 : 1}\n',
      );
    Process.runSync('chmod', <String>['+x', f.path]);
  }
  File('${dir.path}/id').writeAsStringSync('#!/bin/sh\necho $uid\n');
  Process.runSync('chmod', <String>['+x', '${dir.path}/id']);
  return Process.run(
    '/bin/sh',
    <String>['-c', powerCommand(PowerAction.sleep, null)],
    environment: <String, String>{'PATH': dir.path},
  );
}

void main() {
  test('an SSH host powers itself; others go through an SSH login', () {
    final rdp = _host('rdp', Protocol.rdp);
    final ssh = _host('ssh', Protocol.ssh);
    final sftp = _host('sftp', Protocol.sftp);
    expect(powerRouteFor(<Host>[rdp, ssh], ssh), ssh);
    expect(powerRouteFor(<Host>[rdp, sftp, ssh], rdp), ssh);
    expect(powerRouteFor(<Host>[rdp, sftp], rdp), isNull);
    final elsewhere = _host('other', Protocol.ssh, address: '198.51.100.5');
    expect(powerRouteFor(<Host>[rdp, elsewhere], rdp), isNull);
  });

  test('routers only restart; network gear gets nothing', () {
    expect(powerActionsFor(null), PowerAction.values);
    expect(powerActionsFor(_os('arch')), PowerAction.values);
    expect(powerActionsFor(_os('asus')), <PowerAction>[PowerAction.restart]);
    expect(powerActionsFor(_os('synology')), <PowerAction>[
      PowerAction.restart,
      PowerAction.shutDown,
    ]);
    expect(powerActionsFor(_os('mikrotik')), isEmpty);
  });

  test('sleep works as the user when allowed', () async {
    final r = await _sleepWith(<String>{'systemctl'});
    expect(r.exitCode, 0);
  });

  test('sleep falls back to passwordless sudo', () async {
    final r = await _sleepWith(<String>{'sudo'});
    expect(r.exitCode, 0);
  });

  test('sleep asks for a password when nothing works without one', () async {
    final r = await _sleepWith(<String>{});
    expect(r.exitCode, powerNeedsPassword);
  });

  test('Windows gets its own commands', () {
    expect(
      powerCommand(PowerAction.restart, _os('windows')),
      'shutdown /r /t 0',
    );
  });

  test('a wrong sudo password is told apart from a refusal', () {
    expect(powerPasswordRejected('sudo: 1 incorrect password attempt'), isTrue);
    expect(
      powerPasswordRejected('Failed to suspend system: Access denied'),
      isFalse,
    );
  });
}
