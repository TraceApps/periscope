import '../hosts/model/host.dart';
import '../hosts/model/host_os.dart';
import '../wake/wake_sender.dart' show sbinPath;
import '../hosts/model/same_machine.dart';

/// What Periscope can ask a machine to do with its power.
///
/// [restartSafe] (Restart in Safe Mode) is only ever asked of a Windows
/// computer's agent run as the service; never over SSH.
enum PowerAction { sleep, restart, restartSafe, shutDown }

/// Sleep, Restart and Shut Down: what any machine may be asked.
const List<PowerAction> powerBasics = <PowerAction>[
  PowerAction.sleep,
  PowerAction.restart,
  PowerAction.shutDown,
];

/// Routers and NAS boxes: restarting one is routine, sleeping one isn't a
/// thing, and switching a router off leaves nothing to switch it back on.
const Set<String> _routers = <String>{
  'asus',
  'ddwrt',
  'openwrt',
  'turrisos',
  'ubiquiti',
  'edgeos',
  'pfsense',
  'opnsense',
  'firewalla',
};
const Set<String> _nas = <String>{'synology', 'qnap'};

/// Network gear whose SSH is its own command line, not a shell.
const Set<String> _noShell = <String>{
  'mikrotik',
  'cisco',
  'huawei',
  'fortinet',
};

/// The power actions that make sense for a machine running [os].
List<PowerAction> powerActionsFor(HostOs? os) {
  final id = os?.id;
  if (_noShell.contains(id)) return const <PowerAction>[];
  if (_routers.contains(id)) return const <PowerAction>[PowerAction.restart];
  if (_nas.contains(id)) {
    return const <PowerAction>[PowerAction.restart, PowerAction.shutDown];
  }
  return powerBasics;
}

/// The words for a machine that didn't accept a power request over SSH:
/// [failed] ("Desk didn't accept the request."), then what its system said
/// ([detail]), if anything. The web console's powerFailureText (power.js)
/// joins them the same way.
String powerFailureText(String failed, String? detail) {
  final said = detail?.trim() ?? '';
  return said.isEmpty ? failed : '$failed $said';
}

/// The saved SSH login that reaches [host]'s machine: the host itself when
/// it is an SSH host, otherwise an SSH host for the same machine
/// (sameMachine: not one at the same address that the keys say is another
/// machine behind the same router, which would be the one switched off).
/// Null when there is none. SFTP hosts are left out, since those accounts
/// often have no shell.
Host? powerRouteFor(List<Host> hosts, Host host, {TrustedKey key = noKeys}) {
  if (host.protocol == Protocol.ssh) return host;
  return hosts
      .where(
        (h) =>
            h.protocol == Protocol.ssh &&
            sameMachine(hosts, host, h, key: key),
      )
      .firstOrNull;
}

/// What Power can do for one of the server's computers through its own
/// agent (the web console's `agentPowerFor`, lib/power.js).
enum AgentPower {
  /// Sleep, Restart and Shut Down.
  all,

  /// An agent from before Power that runs as the service: Restart only.
  restartOnly,

  /// An agent from before Power: it has to be updated first.
  tooOld,

  /// The computer isn't connected, so its agent can't be asked.
  offline,
}

/// What Power can ask of a computer's agent: [online], whether the agent
/// knows the request ([power]), and how it runs ([runsAs]).
AgentPower agentPowerFor({
  required bool online,
  required bool power,
  String? runsAs,
}) {
  if (!online) return AgentPower.offline;
  if (power) return AgentPower.all;
  return runsAs == 'service' ? AgentPower.restartOnly : AgentPower.tooOld;
}

/// The action Power's [tile] (agentPowerTiles) asks for: Restart Normally
/// is a restart. The web console's and the browser viewer's tileAction.
PowerAction tileAction(String tile) => switch (tile) {
  'sleep' => PowerAction.sleep,
  'restart_safe' => PowerAction.restartSafe,
  'shutdown' => PowerAction.shutDown,
  _ => PowerAction.restart,
};

/// The server's word for [action] (POST /devices/{id}/power).
String powerWord(PowerAction action) => switch (action) {
  PowerAction.sleep => 'sleep',
  PowerAction.restart => 'restart',
  PowerAction.restartSafe => 'restart_safe',
  PowerAction.shutDown => 'shutdown',
};

/// The commands that carry out [action] on a POSIX machine, best first.
/// Each is tried as the user and then with `sudo -n`; the first to succeed
/// wins. Linux with systemd, older Linux, macOS, BusyBox routers and the
/// BSDs are all covered.
List<String> _posix(PowerAction action) => switch (action) {
  PowerAction.sleep => const <String>[
    'systemctl suspend',
    'loginctl suspend',
    'pmset sleepnow',
    'pm-suspend',
    'zzz',
  ],
  // Never offered over SSH (powerActionsFor): a plain restart if asked.
  PowerAction.restart || PowerAction.restartSafe => const <String>[
    'systemctl reboot',
    'shutdown -r now',
    'reboot',
  ],
  PowerAction.shutDown => const <String>[
    'systemctl poweroff',
    'shutdown -h now',
    'poweroff',
  ],
};

/// Exit status of [powerCommand] when every way needs a password.
const int powerNeedsPassword = 77;

/// A shell command that carries out [action] without asking for anything.
/// Exits 0 once one way works, or [powerNeedsPassword] when they all need
/// an administrator's password (then [powerCommandWithPassword] is next).
String powerCommand(PowerAction action, HostOs? os) {
  if (os?.id == 'windows') return _windows(action);
  final tries = _posix(action)
      .map(
        (c) => '$c >/dev/null 2>&1 && exit 0; \$S $c >/dev/null 2>&1 && exit 0',
      )
      .join('; ');
  return 'PATH="\$PATH:$sbinPath"; export PATH; '
      'if [ "\$(id -u)" = 0 ]; then S=; else S="sudo -n"; fi; '
      '$tries; exit $powerNeedsPassword';
}

/// The same with `sudo`, reading the password from standard input (sent
/// right after, never on the command line).
String powerCommandWithPassword(PowerAction action) {
  final tries = _posix(action).map((c) => '$c >/dev/null 2>&1').join(' || ');
  return 'PATH="\$PATH:$sbinPath"; export PATH; '
      "sudo -S -p '' sh -c '$tries'";
}

/// Windows' sleep over SSH: SetSuspendState(sleep, not forced, wake
/// events kept) through PowerShell, which reads its arguments (rundll32
/// never did: its "0,1,0" hibernated where hibernation is on, could turn
/// off the wake events Wake needs, and always ended happily). Exits 1 when
/// Windows won't sleep.
const String windowsSleepScript =
    "Add-Type -AssemblyName System.Windows.Forms; if (-not [System.Windows.Forms.Application]::SetSuspendState('Suspend', \$false, \$false)) { exit 1 }";

/// [windowsSleepScript] as the SSH server's shell is given it: encoded
/// (UTF-16LE, base64), so neither quotes nor `$` are read by `cmd` or by a
/// PowerShell default shell, which rebuilds `-Command` from its arguments
/// and drops inner quotes. The server's terminal_tools.rs sends the same.
const String windowsSleepCommand =
    'powershell -NoProfile -NonInteractive -EncodedCommand '
    'QQBkAGQALQBUAHkAcABlACAALQBBAHMAcwBlAG0AYgBsAHkATgBhAG0AZQAgAFMAeQBzAHQAZQBtAC4AVwBpAG4AZABvAHcAcwAuAEYAbwByAG0AcwA7ACAAaQBmACAAKAAtAG4AbwB0ACAAWwBTAHkAcwB0AGUAbQAuAFcAaQBuAGQAbwB3AHMALgBGAG8AcgBtAHMALgBBAHAAcABsAGkAYwBhAHQAaQBvAG4AXQA6ADoAUwBlAHQAUwB1AHMAcABlAG4AZABTAHQAYQB0AGUAKAAnAFMAdQBzAHAAZQBuAGQAJwAsACAAJABmAGEAbABzAGUALAAgACQAZgBhAGwAcwBlACkAKQAgAHsAIABlAHgAaQB0ACAAMQAgAH0A';

/// Windows' OpenSSH runs `cmd` by default.
String _windows(PowerAction action) => switch (action) {
  PowerAction.sleep => windowsSleepCommand,
  PowerAction.restart || PowerAction.restartSafe => 'shutdown /r /t 0',
  PowerAction.shutDown => 'shutdown /s /t 0',
};

/// Whether [stderr] from [powerCommandWithPassword] means the password was
/// wrong, rather than the machine refusing.
bool powerPasswordRejected(String stderr) {
  final s = stderr.toLowerCase();
  return s.contains('incorrect password') ||
      s.contains('sorry, try again') ||
      s.contains('authentication failure');
}
