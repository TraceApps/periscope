import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_prompt.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/host_editor.dart';
import '../hosts/ui/os_badge.dart';
import '../server/periscope_server.dart';
import '../terminal/ssh_client_service.dart';
import '../terminal/ssh_connect_flow.dart';
import '../wake/wake_job.dart' show computerWakeAddress;
import 'power.dart';
import '../hosts/model/same_machine.dart';
import '../server/same_computer.dart';

/// Sleep, Restart or Shut Down for [host]'s machine: picks the action in a
/// panel, then carries it out. One of the server's computers ([device], or
/// found from [host]) is asked through its own agent; a saved host, or a
/// computer whose agent can't be asked (offline, or too old), over a saved
/// SSH login for the machine. Returns the action once the machine has
/// accepted it, or null.
Future<PowerAction?> showPower(
  BuildContext context,
  Host host, {
  ServerDevice? device,
}) async {
  // The session this may come from closes along the way, so everything
  // after the panel runs from somewhere that stays.
  final stable = Navigator.of(context, rootNavigator: true).context;
  final server = AppScope.of(context).server;
  final computer = host.fromServer;
  if (computer) device ??= server?.deviceFor(host);
  // Not one of this server's computers any more: nothing to ask.
  final agent = device == null
      ? (computer ? AgentPower.offline : null)
      : _agentPower(device);
  final viaAgent = agent == AgentPower.all || agent == AgentPower.restartOnly;
  // A computer's address in the server's list is the server's own: an SSH
  // login there is the server's machine, never this computer's. While its
  // agent can't be asked, only its own address on its network (as wake
  // picks it) finds its SSH login; with none, there is no way over SSH.
  var ssh = !computer;
  if (computer && !viaAgent && server != null && device != null) {
    try {
      final (address, mac) = computerWakeAddress(
        await server.api('GET', '/devices/${device.id}'),
      );
      if (address != null && address.isNotEmpty) {
        host = host.copyWith(address: address, macAddress: mac);
        ssh = true;
      }
    } on ServerException {
      // No address to go by: the panel says the agent can't be asked.
    }
    if (!context.mounted) return null;
  }
  // Which SSH host is this machine's, by the keys trusted here
  // (powerRouteFor): not needed when its own agent is asked.
  final key = viaAgent || !ssh ? noKeys : await trustedKeys();
  if (!context.mounted) return null;
  // A panel from the bottom on a phone; on a wider screen, where a sheet
  // rising from the bottom edge is a long way from everything, a dialog.
  final action = MediaQuery.sizeOf(context).width < 600
      ? await showModalBottomSheet<PowerAction>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          useSafeArea: true,
          constraints: const BoxConstraints(maxWidth: 640),
          builder: (_) => _PowerSheet(
            host: host,
            trusted: key,
            device: device,
            agent: agent,
            ssh: ssh,
          ),
        )
      : await showDialog<PowerAction>(
          context: context,
          builder: (_) => Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.only(top: Tk.s5),
                child: _PowerSheet(
                  host: host,
                  dialog: true,
                  trusted: key,
                  device: device,
                  agent: agent,
                  ssh: ssh,
                ),
              ),
            ),
          ),
        );
  if (action == null || !stable.mounted) return null;
  final done = viaAgent
      ? await _runThroughAgent(stable, host, device!, action)
      : ssh && await _run(stable, host, action, key);
  return done ? action : null;
}

AgentPower _agentPower(ServerDevice d) =>
    agentPowerFor(online: d.online, power: d.power, runsAs: d.runsAs);

class _PowerSheet extends StatelessWidget {
  const _PowerSheet({
    required this.host,
    required this.trusted,
    required this.agent,
    required this.ssh,
    this.dialog = false,
    this.device,
  });

  final Host host;

  /// The server's computer this is, asked through its agent when it can be.
  final ServerDevice? device;

  /// What its agent can be asked (null for a saved host).
  final AgentPower? agent;

  /// Whether a saved SSH login may carry it out: never for a computer
  /// without its own address on its network (showPower).
  final bool ssh;

  /// The keys trusted here, which tell this machine's SSH host from another
  /// at the same address.
  final TrustedKey trusted;

  /// In a dialog, which gets a close button; a sheet has its handle.
  final bool dialog;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final route = ssh
        ? powerRouteFor(scope.hosts.hosts, host, key: trusted)
        : null;
    final os = host.os ?? route?.os;
    // Through the agent: every action, or Restart alone from a service
    // agent that predates Power.
    final viaAgent =
        agent == AgentPower.all || agent == AgentPower.restartOnly;
    final actions = switch (agent) {
      AgentPower.all => PowerAction.values,
      AgentPower.restartOnly => const <PowerAction>[PowerAction.restart],
      _ => powerActionsFor(os),
    };
    final sessionsOpen = scope.sessions.sessions.any(
      (s) => _closes(
        scope.hosts.hosts,
        host,
        s.host,
        trusted,
        throughAgent: viaAgent ? device : null,
      ),
    );

    final Widget body;
    if (!viaAgent && route == null && agent != null) {
      // A computer whose agent can't be asked, with no SSH login either.
      body = _Notice(
        icon: agent == AgentPower.offline
            ? PsIcons.warningCircle
            : PsIcons.arrowCircleUp,
        text: agent == AgentPower.offline
            ? l.powerAgentOffline(host.label)
            : l.powerAgentOld(host.label),
      );
    } else if (!viaAgent && route == null) {
      body = _Notice(
        icon: PsIcons.terminalWindow,
        text: l.powerNeedsSsh,
        action: FilledButton.icon(
          onPressed: () async {
            Navigator.of(context).pop();
            await showHostEditor(
              context,
              template: Host(
                id: '',
                label: host.label,
                address: host.address,
                protocol: Protocol.ssh,
                port: Protocol.ssh.defaultPort,
                username: host.username,
                group: host.group,
                jumpHostId: host.jumpHostId,
              ),
            );
          },
          icon: const Icon(PsIcons.plus, size: 18),
          label: Text(l.powerAddSsh),
        ),
      );
    } else if (actions.isEmpty) {
      body = _Notice(icon: PsIcons.prohibit, text: l.powerUnsupported);
    } else {
      body = LayoutBuilder(
        builder: (context, box) {
          final across = box.maxWidth >= 520 && actions.length > 1;
          final tiles = <Widget>[
            for (final a in actions)
              _ActionTile(
                action: a,
                stacked: across,
                subtitle: switch (a) {
                  PowerAction.sleep =>
                    host.canWake ? l.powerSleepBody : l.powerSleepNoWakeBody,
                  PowerAction.restart => l.powerRestartBody,
                  PowerAction.shutDown => l.powerShutDownBody,
                },
                onTap: () => Navigator.of(context).pop(a),
              ),
          ];
          // Side by side where there is room: a tablet, an unfolded
          // foldable, a computer.
          if (across) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < tiles.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: Tk.s3),
                    Expanded(child: tiles[i]),
                  ],
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < tiles.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: Tk.s3),
                tiles[i],
              ],
            ],
          );
        },
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Tk.s5, 0, Tk.s5, Tk.s5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (os != null)
                  OsBadge(os: os, size: 40)
                else
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.accentMuted,
                      borderRadius: BorderRadius.circular(Tk.radius),
                    ),
                    child: Icon(
                      PsIcons.plugCharging,
                      color: c.accent,
                      size: 22,
                    ),
                  ),
                const SizedBox(width: Tk.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l.powerTitle(host.label),
                        style: t.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (viaAgent || route != null)
                        Text(
                          viaAgent
                              ? l.powerThroughAgent
                              : route!.id == host.id
                              ? l.powerOverSsh
                              : l.powerThrough(route.label),
                          style: t.bodySmall?.copyWith(color: c.textSecondary),
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                if (dialog)
                  IconButton(
                    tooltip: l.commonClose,
                    icon: const Icon(PsIcons.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
              ],
            ),
            const SizedBox(height: Tk.s5),
            body,
            // What the agent may not manage, said before it's tried.
            if (viaAgent &&
                (agent == AgentPower.restartOnly ||
                    device?.runsAs != 'service')) ...<Widget>[
              const SizedBox(height: Tk.s4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(PsIcons.warning, size: 16, color: c.textFaint),
                  const SizedBox(width: Tk.s2),
                  Expanded(
                    child: Text(
                      agent == AgentPower.restartOnly
                          ? l.powerAgentOldRestart(host.label)
                          : l.powerAgentPerson,
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ],
            if ((viaAgent || route != null) &&
                actions.isNotEmpty &&
                sessionsOpen) ...<Widget>[
              const SizedBox(height: Tk.s4),
              Row(
                children: <Widget>[
                  Icon(PsIcons.warning, size: 16, color: c.textFaint),
                  const SizedBox(width: Tk.s2),
                  Expanded(
                    child: Text(
                      l.powerClosesSessions,
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.action,
    required this.subtitle,
    required this.onTap,
    this.stacked = false,
  });

  final PowerAction action;
  final String subtitle;
  final VoidCallback onTap;

  /// Icon above the words, for tiles side by side.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final (IconData icon, String title, Color tint) = switch (action) {
      PowerAction.sleep => (PsIcons.moon, l.powerSleep, c.sleeping),
      PowerAction.restart => (
        PsIcons.repeat,
        l.powerRestart,
        c.accent,
      ),
      PowerAction.shutDown => (
        PsIcons.power,
        l.powerShutDown,
        c.danger,
      ),
    };
    return Material(
      color: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: tint, size: 21),
              ),
              SizedBox(width: Tk.s3, height: Tk.s3),
              Flexible(
                fit: stacked ? FlexFit.loose : FlexFit.tight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: t.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, color: c.textSecondary, size: 20),
              const SizedBox(width: Tk.s3),
              Expanded(child: Text(text, style: t.bodyMedium)),
            ],
          ),
          if (action case final a?) ...<Widget>[
            const SizedBox(height: Tk.s4),
            Align(alignment: Alignment.centerRight, child: a),
          ],
        ],
      ),
    );
  }
}

/// Asks before the actions that end everything running on the machine.
Future<bool> _confirm(BuildContext context, Host host, PowerAction a) async {
  if (a == PowerAction.sleep) return true;
  final l = context.l10n;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        a == PowerAction.restart
            ? l.powerRestartTitle(host.label)
            : l.powerShutDownTitle(host.label),
      ),
      content: Text(l.powerConfirmBody),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          style: a == PowerAction.shutDown ? dangerButtonStyle(ctx) : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            a == PowerAction.restart ? l.powerRestart : l.powerShutDown,
          ),
        ),
      ],
    ),
  );
  return go == true;
}

/// How one attempt went.
enum _Result { done, needsPassword, wrongPassword, failed }

Future<bool> _run(BuildContext context, Host host, PowerAction a, TrustedKey key) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final route = powerRouteFor(scope.hosts.hosts, host, key: key);
  if (route == null) return false;
  if (!await _confirm(context, host, a) || !context.mounted) return false;

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(minutes: 1),
        content: Row(
          children: <Widget>[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: Tk.s3),
            Expanded(child: Text(l.powerWorking(host.label))),
          ],
        ),
      ),
    );

  void finish(String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  final client = await openSshClient(context, route);
  if (client == null) {
    finish(l.powerUnreachable(route.label));
    return false;
  }
  final os = host.os ?? route.os;
  var detail = '';
  try {
    Future<_Result> attempt(String command, {String? password}) async {
      final (result, err) = await _execute(client, command, password);
      detail = err;
      return result;
    }

    debugPrint('POWER ${a.name} ${host.label} through ${route.label}');
    var result = await attempt(powerCommand(a, os));
    if (result == _Result.needsPassword) {
      // The login's own password is usually the one sudo wants too.
      final saved = await scope.vault.password(route.id);
      result = saved == null || saved.isEmpty
          ? _Result.wrongPassword
          : await attempt(powerCommandWithPassword(a), password: saved);
      var asked = false;
      while (result == _Result.wrongPassword) {
        if (!context.mounted) return false;
        final password = await promptPassword(
          context,
          title: l.powerPasswordTitle,
          message: asked
              ? l.powerPasswordWrong
              : l.powerPasswordBody(route.username ?? '', route.label),
          confirmLabel: switch (a) {
            PowerAction.sleep => l.powerSleep,
            PowerAction.restart => l.powerRestart,
            PowerAction.shutDown => l.powerShutDown,
          },
        );
        if (password == null) {
          messenger.hideCurrentSnackBar();
          return false;
        }
        asked = true;
        result = await attempt(powerCommandWithPassword(a), password: password);
      }
    }
    debugPrint('POWER ${a.name} ${host.label}: ${result.name} $detail');
    if (result == _Result.done) {
      // Only now, once it's going: a sign-in that failed or a password
      // prompt that was dismissed leaves the sessions as they were.
      _closeSessions(scope, host, key);
      finish(switch (a) {
        PowerAction.sleep => l.powerSleeping(host.label),
        PowerAction.restart => l.powerRestarting(host.label),
        PowerAction.shutDown => l.powerShuttingDown(host.label),
      });
      return true;
    }
    finish(detail.isEmpty ? l.powerFailed(host.label) : detail);
    return false;
  } finally {
    client.close();
  }
}

/// Whether [other] is a session that [host]'s machine going down ends: the
/// host itself, one of the server's computers by its id, or a saved host
/// the keys don't say is another machine at the same address
/// (sameMachine). Asked through the agent of [throughAgent], the computer's
/// own sessions and those to saved hosts that are that computer
/// (sameComputer: its MAC, its network address or its name), never by the
/// address in the list, which is the server's.
bool _closes(
  List<Host> hosts,
  Host host,
  Host other,
  TrustedKey key, {
  ServerDevice? throughAgent,
}) {
  if (other.id == host.id) return true;
  if (throughAgent != null) return sameComputer(other, throughAgent);
  return !other.fromServer && sameMachine(hosts, host, other, key: key);
}

/// Closes the sessions to [host]'s machine, which would only drop and then
/// try to reconnect. Called once the machine has accepted, never before.
void _closeSessions(
  AppScope scope,
  Host host,
  TrustedKey key, {
  ServerDevice? throughAgent,
}) {
  for (final s in scope.sessions.sessions.toList()) {
    if (_closes(
      scope.hosts.hosts,
      host,
      s.host,
      key,
      throughAgent: throughAgent,
    )) {
      scope.sessions.close(s.id);
    }
  }
}

/// Asks [device]'s own agent, through the server, which answers once the
/// agent has accepted (or with why it wouldn't, in words).
Future<bool> _runThroughAgent(
  BuildContext context,
  Host host,
  ServerDevice device,
  PowerAction a,
) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final server = scope.server;
  if (server == null) return false;
  if (!await _confirm(context, host, a) || !context.mounted) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(minutes: 1),
        content: Row(
          children: <Widget>[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: Tk.s3),
            Expanded(child: Text(l.powerWorking(host.label))),
          ],
        ),
      ),
    );
  void finish(String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  final Object? answer;
  try {
    answer = await server.api(
      'POST',
      '/devices/${device.id}/power',
      body: <String, Object?>{'action': powerWord(a)},
    );
  } on ServerException catch (e) {
    // The server's own sentence: offline, an agent to update, or what the
    // computer's system said.
    finish(e.message);
    return false;
  }
  if (answer is Map && answer['answered'] == false) {
    // It went offline before answering: asked, but whether it's going
    // isn't known (its network may only have dropped), so its sessions are
    // left to end, or not, on their own.
    finish(switch (a) {
      PowerAction.sleep => l.powerSleepAsked(host.label),
      PowerAction.restart => l.powerRestartAsked(host.label),
      PowerAction.shutDown => l.powerShutDownAsked(host.label),
    });
    unawaited(server.refresh());
    return true;
  }
  _closeSessions(scope, host, noKeys, throughAgent: device);
  finish(switch (a) {
    PowerAction.sleep => l.powerSleeping(host.label),
    PowerAction.restart => l.powerRestarting(host.label),
    PowerAction.shutDown => l.powerShuttingDown(host.label),
  });
  unawaited(server.refresh());
  return true;
}

/// Runs [command], sending [password] on its input when given. A machine
/// that goes down while the command runs often never answers; that counts
/// as done.
Future<(_Result, String)> _execute(
  SSHClient client,
  String command,
  String? password,
) async {
  final errors = StringBuffer();
  final SSHSession session;
  try {
    session = await client.execute(command);
  } catch (e) {
    return (_Result.failed, '$e');
  }
  try {
    final errSub = session.stderr.listen(
      (d) => errors.write(terminalDecoder.convert(d)),
    );
    if (password != null) {
      session.stdin.add(utf8.encode('$password\n'));
    }
    await session.stdin.close();
    unawaited(session.stdout.drain<void>());
    await session.done.timeout(const Duration(seconds: 10));
    await errSub.cancel();
    final err = errors.toString().trim();
    return switch (session.exitCode) {
      0 || null => (_Result.done, err),
      powerNeedsPassword when password == null => (_Result.needsPassword, err),
      _ when password != null && powerPasswordRejected(err) => (
        _Result.wrongPassword,
        err,
      ),
      _ => (_Result.failed, err),
    };
  } on TimeoutException {
    return (_Result.done, '');
  } catch (e) {
    // The connection dropping mid-command is the machine going down.
    return (_Result.done, '$e');
  }
}
