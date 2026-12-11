import 'dart:convert';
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
  group('what Power can ask of a computer\'s agent (the web\'s '
      'agentPowerFor, tests/power.test.mjs)', () {
    test('an agent that knows Power does all three, whatever it runs as', () {
      expect(
        agentPowerFor(online: true, power: true, runsAs: 'service'),
        AgentPower.all,
      );
      expect(
        agentPowerFor(online: true, power: true, runsAs: 'person'),
        AgentPower.all,
      );
    });
    test('an agent from before Power: a service one still restarts, another '
        'is told to update', () {
      expect(
        agentPowerFor(online: true, power: false, runsAs: 'service'),
        AgentPower.restartOnly,
      );
      expect(
        agentPowerFor(online: true, power: false, runsAs: 'person'),
        AgentPower.tooOld,
      );
      expect(agentPowerFor(online: true, power: false), AgentPower.tooOld);
    });
    test('a computer that is not connected cannot be asked', () {
      expect(
        agentPowerFor(online: false, power: true, runsAs: 'service'),
        AgentPower.offline,
      );
    });
    test('the server\'s words for the actions', () {
      expect(PowerAction.values.map(powerWord), <String>[
        'sleep',
        'restart',
        'restart_safe',
        'shutdown',
      ]);
    });
  });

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
    // Never Safe Mode over SSH: only through the agent.
    expect(powerActionsFor(null), powerBasics);
    expect(powerActionsFor(_os('arch')), powerBasics);
    expect(powerActionsFor(_os('windows')), isNot(contains(PowerAction.restartSafe)));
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
    // Sleep: Windows' own call with its arguments read (never rundll32),
    // encoded so no shell reads its quotes, the same as the server's
    // terminal_tools.rs.
    expect(
      powerCommand(PowerAction.sleep, _os('windows')),
      'powershell -NoProfile -NonInteractive -EncodedCommand QQBkAGQALQBUAHkAcABlACAALQBBAHMAcwBlAG0AYgBsAHkATgBhAG0AZQAgAFMAeQBzAHQAZQBtAC4AVwBpAG4AZABvAHcAcwAuAEYAbwByAG0AcwA7ACAAaQBmACAAKAAtAG4AbwB0ACAAWwBTAHkAcwB0AGUAbQAuAFcAaQBuAGQAbwB3AHMALgBGAG8AcgBtAHMALgBBAHAAcABsAGkAYwBhAHQAaQBvAG4AXQA6ADoAUwBlAHQAUwB1AHMAcABlAG4AZABTAHQAYQB0AGUAKAAnAFMAdQBzAHAAZQBuAGQAJwAsACAAJABmAGEAbABzAGUALAAgACQAZgBhAGwAcwBlACkAKQAgAHsAIABlAHgAaQB0ACAAMQAgAH0A',
    );
    final encoded = windowsSleepCommand.split(' ').last;
    final units = base64Decode(encoded);
    expect(
      String.fromCharCodes(<int>[
        for (var i = 0; i < units.length; i += 2) units[i] | units[i + 1] << 8,
      ]),
      windowsSleepScript,
    );
    expect(windowsSleepCommand, isNot(contains(r'$')));
    expect(windowsSleepCommand, isNot(contains('"')));
    expect(windowsSleepCommand, isNot(contains("'")));
    expect(windowsSleepCommand, isNot(contains('rundll32')));
  });

  test('a refusal over SSH: that it wasn\'t accepted, then what the system '
      'said (the same cases as tests/power.test.mjs)', () {
    const failed = "Desk didn't accept the request.";
    expect(
      powerFailureText(failed, 'Failed to suspend system: Access denied'),
      "Desk didn't accept the request. Failed to suspend system: Access "
      'denied',
    );
    expect(powerFailureText(failed, ''), failed);
    expect(powerFailureText(failed, '  \n'), failed);
    expect(powerFailureText(failed, null), failed);
  });

  test('a wrong sudo password is told apart from a refusal', () {
    expect(powerPasswordRejected('sudo: 1 incorrect password attempt'), isTrue);
    expect(
      powerPasswordRejected('Failed to suspend system: Access denied'),
      isFalse,
    );
  });
}
