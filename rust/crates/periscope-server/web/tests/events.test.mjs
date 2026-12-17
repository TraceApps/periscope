// node --test: Activity lines, as the app's describeEvent words them
// (test/controller_support_events_test.dart expects the same).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { describe, diffLines } from '../src/lib/events.js';

const line = (kind, detail) => describe({ kind, actor: 'Jay', device: 'WIN-DESKTOP', detail }).text;

test('a computer kept after being helped says so, not that its helper added it', () => {
  assert.equal(line('device_kept', {}), 'WIN-DESKTOP kept Periscope Agent after being helped, for Jay');
});

test('a session ending names who stopped using what', () => {
  assert.equal(line('session_end', { viewer: 'Jo', seconds: 300 }), 'Jo stopped using WIN-DESKTOP, after 5 min');
});

test('a failure with no reason ends at the failure, not a colon', () => {
  assert.equal(line('controller_support_failed', { why: null }), 'Installing controller support on WIN-DESKTOP failed.');
  assert.equal(line('agent_update_failed', { why: '' }), 'The update of WIN-DESKTOP failed.');
  assert.equal(line('controller_support_failed', { why: 'declined' }), 'Installing controller support on WIN-DESKTOP failed: declined');
});

test('Power through a computer\'s agent reads as Power over SSH does, and a late failure says so', () => {
  assert.equal(line('computer_power', { action: 'sleep' }), 'Jay put WIN-DESKTOP to sleep');
  assert.equal(line('computer_power', { action: 'restart' }), 'Jay restarted WIN-DESKTOP');
  assert.equal(line('computer_power', { action: 'restart_safe' }), 'Jay restarted WIN-DESKTOP in Safe Mode');
  assert.equal(line('computer_power', { action: 'restart_safe', answered: false }), 'Jay asked WIN-DESKTOP to restart in Safe Mode; it went offline before answering');
  assert.equal(line('computer_power', { action: 'shutdown' }), 'Jay shut down WIN-DESKTOP');
  assert.equal(line('computer_power', { action: 'sleep', answered: false }), 'Jay asked WIN-DESKTOP to go to sleep; it went offline before answering');
  assert.equal(line('computer_power', { action: 'shutdown', answered: false }), 'Jay asked WIN-DESKTOP to shut down; it went offline before answering');
  assert.equal(line('computer_power_failed', { action: 'sleep', why: 'Access denied' }), "WIN-DESKTOP said yes to a power request, then couldn't carry it out: Access denied");
  assert.equal(line('computer_power_failed', { action: 'sleep', why: '' }), "WIN-DESKTOP said yes to a power request, then couldn't carry it out");
});

// Who has power, and where the database went (the app's
// controller_support_events_test.dart expects the same lines).
test('sign-ins ended, provider joins, claim promotions and backup downloads are worded', () => {
  assert.equal(line('device_signed_out', { client: 'Firefox', system: 'Windows', address: '203.0.113.7' }), 'Jay signed out Firefox on Windows (203.0.113.7)');
  assert.equal(line('device_signed_out', { client: null, system: null, address: null }), 'Jay signed out Unknown device');
  assert.equal(line('devices_signed_out', { count: 1 }), 'Jay signed out 1 other device');
  assert.equal(line('devices_signed_out', { count: 3 }), 'Jay signed out 3 other devices');
  assert.equal(line('person_joined', { role: 'member' }), 'Jay joined, as a member');
  assert.equal(line('person_joined', { role: 'member', sso: 'Example ID' }), 'Jay joined, as a member, added by Example ID');
  assert.equal(line('role_changed', { person: 'Sam', role: 'admin', from: 'member' }), 'Jay made Sam an admin');
  assert.equal(line('role_changed', { person: 'Jay', role: 'admin', from: 'member', sso: 'Example ID' }), 'Jay was made an admin by a claim from Example ID');
  assert.equal(line('backup_downloaded', { name: 'periscope-2026-12-02.tar.gz', locked: false }), 'Jay downloaded a backup (periscope-2026-12-02.tar.gz)');
  assert.equal(line('backup_downloaded', { name: 'periscope-2026-12-02.tar.gz', locked: true }), 'Jay downloaded a backup, locked with a passphrase (periscope-2026-12-02.tar.gz)');
});

test('a reset link or two-step turned off on the server itself says so', () => {
  assert.equal(line('reset_link_made', { person: 'Sam' }), 'Jay made a password reset link for Sam');
  assert.equal(line('reset_link_made', { person: 'Sam', on_server: true }), 'A password reset link for Sam was made on the server itself');
  assert.equal(line('two_step_reset', { for: 'Sam', on_server: true }), 'Two-step verification for Sam was turned off on the server itself');
  assert.equal(line('password_login_on', { on_server: true }), 'Password sign-in was turned on again on the server itself');
  assert.equal(line('password_set', {}), 'Jay set a password');
});

test('Lock on Disconnect: the default changed, and the computer locked as its viewer left', () => {
  assert.equal(line('lock_on_disconnect', { on: true }), 'Jay turned on Lock on Disconnect for WIN-DESKTOP');
  assert.equal(line('lock_on_disconnect', { on: false }), 'Jay turned off Lock on Disconnect for WIN-DESKTOP');
  // Leave a Note: left, and read at the computer (notes.rs).
  assert.equal(line('note_left', {}), 'Jay left a note for WIN-DESKTOP');
  assert.equal(line('note_read', { from: 'Jay' }), 'WIN-DESKTOP: note read');
  assert.equal(line('computer_locked', { viewer: 'Sam', how: 'left' }), 'WIN-DESKTOP was locked as Sam disconnected');
  assert.equal(line('computer_locked', { viewer: 'Sam', how: 'dropped' }), "WIN-DESKTOP was locked: Sam's connection dropped and didn't come back");
  assert.equal(line('computer_locked', { viewer: 'Sam', how: 'ended' }), "WIN-DESKTOP was locked as Sam's session was ended");
  assert.equal(line('computer_locked', { viewer: 'Sam', how: 'left', dry_run: true }), 'WIN-DESKTOP was locked as Sam disconnected (a trial: nothing was locked)');
  assert.equal(line('computer_locked', { viewer: 'Sam', how: 'left', error: 'no session is active on seat0' }), "WIN-DESKTOP couldn't be locked as Sam disconnected: no session is active on seat0");
});

// The app's controller_support_events_test.dart expects the same lines.
test('Port Forwarding: a forward started and stopped, with its target', () => {
  assert.equal(line('forward_started', { viewer: 'Sam (App on Linux)', local: 8080, target: 'localhost:8080' }), 'Sam (App on Linux) forwarded port 8080 to localhost:8080 on WIN-DESKTOP');
  assert.equal(line('forward_stopped', { viewer: 'Sam', local: 15432, target: '192.0.2.20:5432' }), 'Sam stopped forwarding port 15432 to 192.0.2.20:5432 on WIN-DESKTOP');
  // Started to a name: the addresses it had at the computer.
  assert.equal(line('forward_started', { viewer: 'Sam', local: 8080, target: 'nas.example.com:80', addrs: '192.0.2.20:80, [2001:db8::20]:80' }), 'Sam forwarded port 8080 to nas.example.com:80 (192.0.2.20:80, [2001:db8::20]:80) on WIN-DESKTOP');
});

// The app's controller_support_events_test.dart expects the same lines.
test('Remote Printing: a printout sent, with its pages when counted', () => {
  assert.equal(line('printed', { viewer: 'Sam (App on Linux)', name: 'Report.pdf', pages: 3 }), 'Sam (App on Linux) printed Report.pdf (3 pages) from WIN-DESKTOP');
  assert.equal(line('printed', { viewer: 'Sam', name: 'Receipt.pdf', pages: 1 }), 'Sam printed Receipt.pdf (1 page) from WIN-DESKTOP');
  assert.equal(line('printed', { viewer: 'Sam', name: 'Notes.pdf' }), 'Sam printed Notes.pdf from WIN-DESKTOP');
});

// The app's controller_support_events_test.dart expects the same lines.
test('alerts about backups and the disk are worded', () => {
  assert.equal(line('alert_sent', { event: 'offline' }), 'An alert went out: WIN-DESKTOP has been offline a while');
  assert.equal(line('alert_sent', { event: 'backups_failing' }), "An alert went out: backups aren't being made");
  assert.equal(line('alert_sent', { event: 'backups_ok' }), 'An alert went out: backups are being made again');
  assert.equal(line('alert_sent', { event: 'disk_low' }), "An alert went out: the server's disk is nearly full");
  assert.equal(line('alert_sent', { event: 'disk_ok' }), "An alert went out: the server's disk has room again");
});

test('Privacy Mode in Activity: on, and each way it ends, as the app words them', () => {
  assert.equal(line('privacy_started', { viewer: 'Jo', how: 'viewer' }), 'Jo turned on Privacy Mode at WIN-DESKTOP');
  assert.equal(line('privacy_ended', { viewer: 'Jo', how: 'viewer' }), 'Jo turned off Privacy Mode at WIN-DESKTOP');
  assert.equal(line('privacy_ended', { viewer: 'Jo', how: 'computer' }), 'Privacy Mode ended at WIN-DESKTOP with Ctrl+Alt+Del there, and it locked');
  assert.equal(line('privacy_ended', { viewer: 'Jo', how: 'left' }), 'Privacy Mode ended as Jo left WIN-DESKTOP, which locked first');
  assert.equal(line('privacy_ended', { viewer: 'Jo', how: 'dropped' }), "Privacy Mode ended as Jo's connection to WIN-DESKTOP dropped and didn't come back; it locked first");
  assert.equal(line('privacy_ended', { viewer: 'Jo', how: 'ended' }), 'Privacy Mode ended as the agent on WIN-DESKTOP stopped; it locked first');
  assert.equal(line('privacy_mode_on', {}), 'Jay let owners and admins use Privacy Mode');
  assert.equal(line('privacy_mode_off', {}), 'Jay turned off Privacy Mode');
  assert.equal(describe({ kind: 'privacy_started', actor: null, device: 'PC', detail: { viewer: 'Jo' } }).icon, 'detective');
});

test('Together: joining, control and removing read as the app words them', () => {
  assert.equal(line('session_joined', { viewer: 'Jodie (Chrome on Linux)' }), 'Jodie (Chrome on Linux) joined the session on WIN-DESKTOP');
  assert.equal(line('control_asked', { viewer: 'Jodie' }), 'Jodie asked for control of WIN-DESKTOP');
  assert.equal(line('control_given', { viewer: 'Jodie', by: 'Sam' }), 'Sam gave control of WIN-DESKTOP to Jodie');
  assert.equal(line('control_taken', { viewer: 'Ann' }), 'Ann took control of WIN-DESKTOP');
  assert.equal(line('control_released', { viewer: 'Sam' }), 'Sam stopped controlling WIN-DESKTOP');
  assert.equal(line('viewer_removed', { viewer: 'Guest', by: 'Sam' }), 'Sam removed Guest from WIN-DESKTOP');
  assert.equal(line('handed_over', { viewer: 'Jodie', by: 'Sam' }), 'Sam handed WIN-DESKTOP over to Jodie');
  assert.equal(line('helper_invite_used', { viewer: 'Jodie' }), 'Jodie joined WIN-DESKTOP from a helper invite');
});

// Run Command (the app's controller_support_events_test.dart expects the same).
test('a command run says what it was and, once known, how it went', () => {
  assert.equal(line('command_run', { command: 'uname -a' }), 'Jay ran a command on WIN-DESKTOP: uname -a');
  assert.equal(line('command_run', { command: 'uname -a', outcome: 'done', exit: 0 }), 'Jay ran a command on WIN-DESKTOP: uname -a (done)');
  assert.equal(line('command_run', { command: 'exit 3', outcome: 'failed', exit: 3 }), 'Jay ran a command on WIN-DESKTOP: exit 3 (failed, exit 3)');
  assert.equal(line('command_run', { command: 'sleep 100', outcome: 'timed_out' }), 'Jay ran a command on WIN-DESKTOP: sleep 100 (timed out)');
  assert.equal(line('command_run', { command: 'sleep 100', outcome: 'stopped' }), 'Jay ran a command on WIN-DESKTOP: sleep 100 (stopped)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'offline' }), 'Jay ran a command on WIN-DESKTOP: ls (offline, not run)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'not_allowed' }), 'Jay ran a command on WIN-DESKTOP: ls (not allowed there, not run)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'no_user' }), 'Jay ran a command on WIN-DESKTOP: ls (nobody signed in, not run)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'update' }), 'Jay ran a command on WIN-DESKTOP: ls (agent too old, not run)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'lost' }), 'Jay ran a command on WIN-DESKTOP: ls (connection lost)');
  // An exit code in an odd shape: a whole number as text is read, anything
  // else left out, never a failure to show the entry.
  assert.equal(line('command_run', { command: 'exit 3', outcome: 'failed', exit: '3' }), 'Jay ran a command on WIN-DESKTOP: exit 3 (failed, exit 3)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'failed', exit: 'abc' }), 'Jay ran a command on WIN-DESKTOP: ls (failed)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'failed', exit: 2.5 }), 'Jay ran a command on WIN-DESKTOP: ls (failed)');
  assert.equal(line('command_run', { command: 'ls', outcome: 'failed', exit: [1] }), 'Jay ran a command on WIN-DESKTOP: ls (failed)');
  // Warned of: what went wrong; not what someone stopped (as the results list).
  const warn = (outcome) => describe({ kind: 'command_run', actor: 'Jay', device: 'PC', detail: { command: 'ls', outcome } }).warn;
  assert.deepEqual(Object.fromEntries(['done', 'failed', 'timed_out', 'stopped', 'lost', 'error', 'offline'].map((o) => [o, warn(o)])),
    { done: false, failed: true, timed_out: true, stopped: false, lost: true, error: true, offline: false });
  assert.equal(describe({ kind: 'command_run', actor: 'Jay', device: 'PC', detail: { command: 'ls', outcome: 'failed', exit: 1 } }).warn, true);
  assert.equal(describe({ kind: 'command_run', actor: 'Jay', device: 'PC', detail: { command: 'ls', outcome: 'done', exit: 0 } }).warn, false);
  assert.equal(line('run_command_on', {}), 'Jay turned on Run Command');
  assert.equal(line('run_command_off', {}), 'Jay turned off Run Command');
  // The whole of a longer one, under it.
  assert.deepEqual(diffLines({ kind: 'command_run', detail: { command: 'echo one…', text: 'echo one\necho two' } }), ['echo one\necho two']);
  assert.deepEqual(diffLines({ kind: 'command_run', detail: { command: 'ls', text: 'ls' } }), []);
});
