import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/events.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  String line(String kind, Map<String, Object?> detail) => describeEvent(l, <String, Object?>{
    'kind': kind,
    'actor': 'Jay',
    'detail': detail,
  }, device: 'WIN-DESKTOP').text;

  test('alerts about backups and the disk read the same as the web console', () {
    expect(line('alert_sent', {'event': 'offline'}), 'An alert went out: WIN-DESKTOP has been offline a while');
    expect(line('alert_sent', {'event': 'backups_failing'}), "An alert went out: backups aren't being made");
    expect(line('alert_sent', {'event': 'backups_ok'}), 'An alert went out: backups are being made again');
    expect(line('alert_sent', {'event': 'disk_low'}), "An alert went out: the server's disk is nearly full");
    expect(line('alert_sent', {'event': 'disk_ok'}), "An alert went out: the server's disk has room again");
  });

  test('controller support events read the same as the web console', () {
    expect(line('controller_support', {'action': 'install'}), 'Jay asked WIN-DESKTOP to install controller support');
    expect(line('controller_support', {'action': 'update'}), 'Jay asked WIN-DESKTOP to update controller support');
    expect(line('controller_support_done', {'note': 'Restart Windows to finish.'}), 'WIN-DESKTOP installed controller support. Restart Windows to finish.');
    expect(line('controller_support_failed', {'why': 'the administrator approval at the computer was declined'}),
        'Installing controller support on WIN-DESKTOP failed: the administrator approval at the computer was declined');
  });

  test('connection notice events read the same as the web console', () {
    expect(line('connection_notices', {'on': true}), 'Jay turned on connection notices on WIN-DESKTOP');
    expect(line('connection_notices', {'on': false}), 'Jay turned off connection notices on WIN-DESKTOP');
  });

  test('virtual display driver events read the same as the web console', () {
    expect(line('display_support', {'action': 'install'}), 'Jay asked WIN-DESKTOP to install its virtual display');
    expect(line('display_support', {'action': 'update'}), 'Jay asked WIN-DESKTOP to update its virtual display');
    expect(line('display_support_done', {'note': 'Restart Windows to finish.'}), 'WIN-DESKTOP installed its virtual display. Restart Windows to finish.');
    expect(line('display_support_failed', {'why': 'a virtual display is in use: try again once its viewer has left'}),
        'Installing the virtual display on WIN-DESKTOP failed: a virtual display is in use: try again once its viewer has left');
  });

  test('wake events say when it went to the network as well as the address', () {
    expect(line('wake_sent', {'asked': <String>[], 'unicast': '198.51.100.159', 'network': '198.51.100.255'}), 'Jay woke WIN-DESKTOP, to its network and straight to its address');
    expect(line('wake_sent', {'asked': <String>[], 'unicast': '192.0.2.106'}), 'Jay woke WIN-DESKTOP, straight to its address');
  });

  // The web console's events.test.mjs expects the same lines.
  test('a session ending names who stopped using what', () {
    expect(line('session_end', {'viewer': 'Jo', 'seconds': 300}), 'Jo stopped using WIN-DESKTOP, after 5 min');
  });

  test('a failure with no reason ends at the failure, not a colon', () {
    expect(line('controller_support_failed', {'why': null}), 'Installing controller support on WIN-DESKTOP failed.');
    expect(line('agent_update_failed', {'why': ''}), 'The update of WIN-DESKTOP failed.');
  });

  // events.test.mjs expects the same: a computer that went offline before
  // answering was asked, not known to have done it.
  test('power events say done, or asked when it went without answering', () {
    expect(line('computer_power', {'action': 'sleep'}), 'Jay put WIN-DESKTOP to sleep');
    expect(line('computer_power', {'action': 'restart_safe'}), 'Jay restarted WIN-DESKTOP in Safe Mode');
    expect(line('computer_power', {'action': 'restart_safe', 'answered': false}),
        'Jay asked WIN-DESKTOP to restart in Safe Mode; it went offline before answering');
    expect(line('computer_power', {'action': 'sleep', 'answered': false}),
        'Jay asked WIN-DESKTOP to go to sleep; it went offline before answering');
    expect(line('computer_power', {'action': 'shutdown', 'answered': false}),
        'Jay asked WIN-DESKTOP to shut down; it went offline before answering');
  });

  // Who has power, and where the database went (events.test.mjs expects the
  // same lines).
  test('sign-ins ended, provider joins, claim promotions and backup downloads are worded', () {
    expect(line('device_signed_out', {'client': 'Firefox', 'system': 'Windows', 'address': '203.0.113.7'}), 'Jay signed out Firefox on Windows (203.0.113.7)');
    expect(line('device_signed_out', {'client': null, 'system': null, 'address': null}), 'Jay signed out Unknown device');
    expect(line('devices_signed_out', {'count': 1}), 'Jay signed out 1 other device');
    expect(line('devices_signed_out', {'count': 3}), 'Jay signed out 3 other devices');
    expect(line('person_joined', {'role': 'member'}), 'Jay joined, as a member');
    expect(line('person_joined', {'role': 'member', 'sso': 'Example ID'}), 'Jay joined, as a member, added by Example ID');
    expect(line('role_changed', {'person': 'Sam', 'role': 'admin', 'from': 'member'}), 'Jay made Sam an admin');
    expect(line('role_changed', {'person': 'Jay', 'role': 'admin', 'from': 'member', 'sso': 'Example ID'}), 'Jay was made an admin by a claim from Example ID');
    expect(line('backup_downloaded', {'name': 'periscope-2026-12-02.tar.gz', 'locked': false}), 'Jay downloaded a backup (periscope-2026-12-02.tar.gz)');
    expect(line('backup_downloaded', {'name': 'periscope-2026-12-02.tar.gz', 'locked': true}), 'Jay downloaded a backup, locked with a passphrase (periscope-2026-12-02.tar.gz)');
  });

  test('a reset link or two-step turned off on the server itself says so', () {
    expect(line('reset_link_made', {'person': 'Sam'}), 'Jay made a password reset link for Sam');
    expect(line('reset_link_made', {'person': 'Sam', 'on_server': true}), 'A password reset link for Sam was made on the server itself');
    expect(line('two_step_reset', {'for': 'Sam', 'on_server': true}), 'Two-step verification for Sam was turned off on the server itself');
    expect(line('password_login_on', {'on_server': true}), 'Password sign-in was turned on again on the server itself');
    expect(line('password_set', <String, Object?>{}), 'Jay set a password');
  });

  test('Lock on Disconnect: the default changed, and the computer locked as its viewer left', () {
    expect(line('lock_on_disconnect', {'on': true}), 'Jay turned on Lock on Disconnect for WIN-DESKTOP');
    expect(line('lock_on_disconnect', {'on': false}), 'Jay turned off Lock on Disconnect for WIN-DESKTOP');
    // Leave a Note: left, and read at the computer (notes.rs).
    expect(line('note_left', {}), 'Jay left a note for WIN-DESKTOP');
    expect(line('note_read', {'from': 'Jay'}), 'WIN-DESKTOP: note read');
    expect(line('computer_locked', {'viewer': 'Sam', 'how': 'left'}), 'WIN-DESKTOP was locked as Sam disconnected');
    expect(line('computer_locked', {'viewer': 'Sam', 'how': 'dropped'}), "WIN-DESKTOP was locked: Sam's connection dropped and didn't come back");
    expect(line('computer_locked', {'viewer': 'Sam', 'how': 'ended'}), "WIN-DESKTOP was locked as Sam's session was ended");
    expect(line('computer_locked', {'viewer': 'Sam', 'how': 'left', 'dry_run': true}), 'WIN-DESKTOP was locked as Sam disconnected (a trial: nothing was locked)');
    expect(line('computer_locked', {'viewer': 'Sam', 'how': 'left', 'error': 'no session is active on seat0'}), "WIN-DESKTOP couldn't be locked as Sam disconnected: no session is active on seat0");
  });

  // The web console's events.test.mjs expects the same lines.
  test('Port Forwarding: a forward started and stopped, with its target', () {
    expect(line('forward_started', {'viewer': 'Sam (App on Linux)', 'local': 8080, 'target': 'localhost:8080'}), 'Sam (App on Linux) forwarded port 8080 to localhost:8080 on WIN-DESKTOP');
    expect(line('forward_stopped', {'viewer': 'Sam', 'local': 15432, 'target': '192.0.2.20:5432'}), 'Sam stopped forwarding port 15432 to 192.0.2.20:5432 on WIN-DESKTOP');
    // Started to a name: the addresses it had at the computer.
    expect(line('forward_started', {'viewer': 'Sam', 'local': 8080, 'target': 'nas.example.com:80', 'addrs': '192.0.2.20:80, [2001:db8::20]:80'}), 'Sam forwarded port 8080 to nas.example.com:80 (192.0.2.20:80, [2001:db8::20]:80) on WIN-DESKTOP');
  });

  // The web console's events.test.mjs expects the same lines.
  test('Remote Printing: a printout sent, with its pages when counted', () {
    expect(line('printed', {'viewer': 'Sam (App on Linux)', 'name': 'Report.pdf', 'pages': 3}), 'Sam (App on Linux) printed Report.pdf (3 pages) from WIN-DESKTOP');
    expect(line('printed', {'viewer': 'Sam', 'name': 'Receipt.pdf', 'pages': 1}), 'Sam printed Receipt.pdf (1 page) from WIN-DESKTOP');
    expect(line('printed', {'viewer': 'Sam', 'name': 'Notes.pdf'}), 'Sam printed Notes.pdf from WIN-DESKTOP');
  });

  // The web console's events.test.mjs expects the same lines.
  test('Together: joining, control and removing read as the web console words them', () {
    expect(line('session_joined', {'viewer': 'Jodie (Chrome on Linux)'}), 'Jodie (Chrome on Linux) joined the session on WIN-DESKTOP');
    expect(line('control_asked', {'viewer': 'Jodie'}), 'Jodie asked for control of WIN-DESKTOP');
    expect(line('control_given', {'viewer': 'Jodie', 'by': 'Sam'}), 'Sam gave control of WIN-DESKTOP to Jodie');
    expect(line('control_taken', {'viewer': 'Ann'}), 'Ann took control of WIN-DESKTOP');
    expect(line('control_released', {'viewer': 'Sam'}), 'Sam stopped controlling WIN-DESKTOP');
    expect(line('viewer_removed', {'viewer': 'Guest', 'by': 'Sam'}), 'Sam removed Guest from WIN-DESKTOP');
    expect(line('handed_over', {'viewer': 'Jodie', 'by': 'Sam'}), 'Sam handed WIN-DESKTOP over to Jodie');
    expect(line('helper_invite_used', {'viewer': 'Jodie'}), 'Jodie joined WIN-DESKTOP from a helper invite');
  });

  // Run Command (events.test.mjs expects the same lines).
  test('a command run says what it was and, once known, how it went', () {
    expect(line('command_run', {'command': 'uname -a'}), 'Jay ran a command on WIN-DESKTOP: uname -a');
    expect(line('command_run', {'command': 'uname -a', 'outcome': 'done', 'exit': 0}), 'Jay ran a command on WIN-DESKTOP: uname -a (done)');
    expect(line('command_run', {'command': 'exit 3', 'outcome': 'failed', 'exit': 3}), 'Jay ran a command on WIN-DESKTOP: exit 3 (failed, exit 3)');
    expect(line('command_run', {'command': 'sleep 100', 'outcome': 'timed_out'}), 'Jay ran a command on WIN-DESKTOP: sleep 100 (timed out)');
    expect(line('command_run', {'command': 'sleep 100', 'outcome': 'stopped'}), 'Jay ran a command on WIN-DESKTOP: sleep 100 (stopped)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'offline'}), 'Jay ran a command on WIN-DESKTOP: ls (offline, not run)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'not_allowed'}), 'Jay ran a command on WIN-DESKTOP: ls (not allowed there, not run)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'no_user'}), 'Jay ran a command on WIN-DESKTOP: ls (nobody signed in, not run)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'update'}), 'Jay ran a command on WIN-DESKTOP: ls (agent too old, not run)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'lost'}), 'Jay ran a command on WIN-DESKTOP: ls (connection lost)');
    // An exit code in an odd shape: a whole number as text is read, anything
    // else left out, never a failure to show the entry.
    expect(line('command_run', {'command': 'exit 3', 'outcome': 'failed', 'exit': '3'}), 'Jay ran a command on WIN-DESKTOP: exit 3 (failed, exit 3)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'failed', 'exit': 'abc'}), 'Jay ran a command on WIN-DESKTOP: ls (failed)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'failed', 'exit': 2.5}), 'Jay ran a command on WIN-DESKTOP: ls (failed)');
    expect(line('command_run', {'command': 'ls', 'outcome': 'failed', 'exit': <Object?>[1]}), 'Jay ran a command on WIN-DESKTOP: ls (failed)');
    // Warned of: what went wrong; not what someone stopped (as the results list).
    bool warn(String outcome) => describeEvent(l, <String, Object?>{'kind': 'command_run', 'actor': 'Jay', 'device': 'PC', 'detail': <String, Object?>{'command': 'ls', 'outcome': outcome}}).warn;
    expect(<String, bool>{for (final o in <String>['done', 'failed', 'timed_out', 'stopped', 'lost', 'error', 'offline']) o: warn(o)},
        <String, bool>{'done': false, 'failed': true, 'timed_out': true, 'stopped': false, 'lost': true, 'error': true, 'offline': false});
    expect(line('run_command_on', {}), 'Jay turned on Run Command');
    expect(line('run_command_off', {}), 'Jay turned off Run Command');
    expect(diffLines(l, <String, Object?>{'kind': 'command_run', 'detail': <String, Object?>{'command': 'echo one…', 'text': 'echo one\necho two'}}), <String>['echo one\necho two']);
    expect(diffLines(l, <String, Object?>{'kind': 'command_run', 'detail': <String, Object?>{'command': 'ls', 'text': 'ls'}}), isEmpty);
  });
}
