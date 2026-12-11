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
import 'restart_wait.dart';
import '../hosts/model/same_machine.dart';
import '../server/same_computer.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/dialog_motion.dart';

/// Sleep, Restart or Shut Down for [host]'s machine: picks the action in a
/// panel, then carries it out. One of the server's computers ([device], or
/// found from [host]) is asked through its own agent; a saved host, or a
/// computer whose agent can't be asked (offline, or too old), over a saved
/// SSH login for the machine. Returns the action once the machine has
/// accepted it, or null.
///
/// [inSession]: opened from a session to it, which stays open through a
/// restart (Restart says "You stay connected.").
Future<PowerAction?> showPower(
  BuildContext context,
  Host host, {
  ServerDevice? device,
  bool inSession = false,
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
  // Carried out from the panel, which stays open meanwhile (Asking...) and
  // says why it failed, with Try Again, as the web console's.
  final attempt = _Attempt(
    (a) => viaAgent
        ? _runThroughAgent(stable, host, device!, a)
        : _run(stable, host, a, key),
  );
  // A panel from the bottom on a phone; on a wider screen, where a sheet
  // rising from the bottom edge is a long way from everything, a dialog.
  final action = MediaQuery.sizeOf(context).width < 600
      ? await showModalBottomSheet<PowerAction>(
          context: context,
          sheetAnimationStyle: psSheetStyle(context),
          isScrollControlled: true,
          showDragHandle: true,
          useSafeArea: true,
          constraints: const BoxConstraints(maxWidth: 640),
          builder: (_) => _PowerSheet(
            host: host,
            inSession: inSession,
            trusted: key,
            device: device,
            agent: agent,
            ssh: ssh,
            attempt: attempt,
          ),
        )
      : await showPsDialog<PowerAction>(
          context: context,
          builder: (_) => Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.only(top: Tk.s5),
                child: _PowerSheet(
                  host: host,
                  inSession: inSession,
                  dialog: true,
                  trusted: key,
                  device: device,
                  agent: agent,
                  ssh: ssh,
                  attempt: attempt,
                ),
              ),
            ),
          ),
        );
  // Popped with the action once the machine accepted it.
  if (action != null) return action;
  // Closed while a try was still going: it carries on, and what came of it
  // is said here instead.
  final running = attempt.running;
  if (running == null) return null;
  final tried = await running;
  if (tried.failure case final failure? when stable.mounted) {
    ScaffoldMessenger.of(stable).toast(failure, error: true);
  }
  return tried.done ? attempt.action : null;
}

/// How one try went: carried out ([done]: said, and its sessions closed),
/// backed out of (neither: a password prompt dismissed), or refused, with
/// why in words ([failure]).
typedef _Tried = ({bool done, String? failure});

/// The try a panel set going, which carries on if the panel is closed first.
class _Attempt {
  _Attempt(this._carryOut);

  final Future<_Tried> Function(PowerAction) _carryOut;

  /// The action last tried.
  PowerAction? action;

  /// The try under way, until the panel has taken its answer.
  Future<_Tried>? running;

  Future<_Tried> start(PowerAction a) {
    action = a;
    return running = _carryOut(a);
  }
}

AgentPower _agentPower(ServerDevice d) =>
    agentPowerFor(online: d.online, power: d.power, runsAs: d.runsAs);

/// What the panel shows: the actions, the try under way, or why it failed.
enum _Stage { pick, working, failed }

class _PowerSheet extends StatefulWidget {
  const _PowerSheet({
    required this.host,
    required this.trusted,
    required this.agent,
    required this.ssh,
    required this.attempt,
    this.dialog = false,
    this.inSession = false,
    this.device,
  });

  /// Opened from a session to it (see showPower).
  final bool inSession;

  /// Carries out what's picked (the agent, or the SSH login).
  final _Attempt attempt;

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
  State<_PowerSheet> createState() => _PowerSheetState();
}

class _PowerSheetState extends State<_PowerSheet> {
  _Stage _stage = _Stage.pick;
  String _failure = '';

  Host get host => widget.host;
  ServerDevice? get device => widget.device;
  AgentPower? get agent => widget.agent;
  bool get ssh => widget.ssh;
  TrustedKey get trusted => widget.trusted;
  bool get dialog => widget.dialog;

  /// Restart and Shut Down are confirmed first; Sleep goes at once.
  Future<void> _pick(PowerAction a) async {
    if (!await _confirm(context, host, a) || !mounted) return;
    await _go(a);
  }

  /// Asks, with the panel open and saying so, until there's an answer.
  Future<void> _go(PowerAction a) async {
    setState(() => _stage = _Stage.working);
    final tried = await widget.attempt.start(a);
    // Closed meanwhile: showPower says what came of it.
    if (!mounted) return;
    widget.attempt.running = null;
    if (tried.done) {
      Navigator.of(context).pop(a);
      return;
    }
    setState(() {
      _stage = tried.failure == null ? _Stage.pick : _Stage.failed;
      _failure = tried.failure ?? '';
    });
  }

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
    // Through the agent, the tiles its computer has (restart_wait.dart):
    // Restart in Safe Mode where it can, Restart Normally in Safe Mode.
    final normally = viaAgent && device?.safeMode == true;
    final actions = viaAgent
        ? <PowerAction>[
            for (final tile in agentPowerTiles(
              online: true,
              power: agent == AgentPower.all,
              runsAs: device?.runsAs,
              safeBoot: device?.safeBoot ?? false,
              safeMode: device?.safeMode ?? false,
            ))
              tileAction(tile),
          ]
        : powerActionsFor(os);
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
    if (_stage == _Stage.working) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: Tk.s5),
        child: Column(
          children: <Widget>[
            const SizedBox(
              width: 28,
              height: 28,
              child: PsSpinner(strokeWidth: 3),
            ),
            const SizedBox(height: Tk.s3),
            Text(
              l.powerWorking(host.label),
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    } else if (_stage == _Stage.failed) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            child: Text(_failure, style: t.bodyMedium?.copyWith(color: c.danger)),
          ),
          const SizedBox(height: Tk.s4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Tk.s2,
            runSpacing: Tk.s2,
            children: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l.commonClose),
              ),
              FilledButton(
                onPressed: () => unawaited(_go(widget.attempt.action!)),
                child: Text(l.commonTryAgain),
              ),
            ],
          ),
        ],
      );
    } else if (!viaAgent && route == null && agent != null) {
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
                normally: normally,
                subtitle: switch (a) {
                  // Wakeable: its own MAC here, or the server knows one.
                  PowerAction.sleep =>
                    host.canWake ||
                            (device?.canWake ?? false) ||
                            (device?.macs.isNotEmpty ?? false)
                        ? l.powerSleepBody
                        : l.powerSleepNoWakeBody,
                  PowerAction.restart when normally =>
                    l.powerRestartNormallyBody,
                  // Through the agent from a session, the session waits.
                  PowerAction.restart when viaAgent && widget.inSession =>
                    l.powerRestartStayBody,
                  PowerAction.restart => l.powerRestartBody,
                  PowerAction.restartSafe => l.powerRestartSafeBody,
                  PowerAction.shutDown => l.powerShutDownBody,
                },
                onTap: () => unawaited(_pick(a)),
              ),
          ];
          // Four (with Safe Mode): two by two where there is room.
          if (across && tiles.length == 4) {
            Widget pair(int i) => IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(child: tiles[i]),
                  const SizedBox(width: Tk.s3),
                  Expanded(child: tiles[i + 1]),
                ],
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[pair(0), const SizedBox(height: Tk.s3), pair(2)],
            );
          }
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
            if (_stage == _Stage.pick &&
                viaAgent &&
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
            if (_stage == _Stage.pick &&
                (viaAgent || route != null) &&
                actions.isNotEmpty &&
                sessionsOpen) ...<Widget>[
              const SizedBox(height: Tk.s4),
              Row(
                children: <Widget>[
                  Icon(PsIcons.warning, size: 16, color: c.textFaint),
                  const SizedBox(width: Tk.s2),
                  Expanded(
                    child: Text(
                      // Through the agent a restart keeps its sessions,
                      // which come back by themselves.
                      viaAgent ? l.powerSessionsWait : l.powerClosesSessions,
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

/// A Power tile's title: Restart reads Restart Normally when the computer
/// is in Safe Mode ([normally]), as the web console's restart_normally tile.
@visibleForTesting
String powerTileTitle(
  PowerAction action,
  AppLocalizations l, {
  bool normally = false,
}) => switch (action) {
  PowerAction.sleep => l.powerSleep,
  PowerAction.restart => normally ? l.powerRestartNormally : l.powerRestart,
  PowerAction.restartSafe => l.powerRestartSafe,
  PowerAction.shutDown => l.powerShutDown,
};

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.action,
    required this.subtitle,
    required this.onTap,
    this.stacked = false,
    this.normally = false,
  });

  /// Restart is Restart Normally (the computer is in Safe Mode).
  final bool normally;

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
    final title = powerTileTitle(action, l, normally: normally);
    final (IconData icon, Color tint) = switch (action) {
      PowerAction.sleep => (PsIcons.moon, c.sleeping),
      PowerAction.restart => (PsIcons.repeat, c.accent),
      PowerAction.restartSafe => (PsIcons.toolbox, c.accent),
      PowerAction.shutDown => (PsIcons.power, c.danger),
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
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(switch (a) {
        PowerAction.restartSafe => l.powerRestartSafeTitle(host.label),
        PowerAction.shutDown => l.powerShutDownTitle(host.label),
        _ => l.powerRestartTitle(host.label),
      }),
      // Safe Mode: what it is, and the sign-in and network it may need.
      content: Text(
        a == PowerAction.restartSafe
            ? '${l.powerRestartSafeConfirm}\n\n${l.powerConfirmBody}'
            : l.powerConfirmBody,
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          style: a == PowerAction.shutDown ? dangerButtonStyle(ctx) : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(switch (a) {
            PowerAction.restartSafe => l.powerRestartSafe,
            PowerAction.shutDown => l.powerShutDown,
            _ => l.powerRestart,
          }),
        ),
      ],
    ),
  );
  return go == true;
}

/// How one attempt went.
enum _Result { done, needsPassword, wrongPassword, failed }

/// Carries [a] out over the SSH login for [host]'s machine, after the panel
/// confirmed it.
Future<_Tried> _run(BuildContext context, Host host, PowerAction a, TrustedKey key) async {
  const backedOut = (done: false, failure: null);
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final route = powerRouteFor(scope.hosts.hosts, host, key: key);
  if (route == null) return backedOut;

  void finish(String message) => messenger.toast(message);

  final client = await openSshClient(context, route);
  if (client == null) {
    return (done: false, failure: l.powerUnreachable(route.label));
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
        if (!context.mounted) return backedOut;
        final password = await promptPassword(
          context,
          title: l.powerPasswordTitle,
          message: asked
              ? l.powerPasswordWrong
              : l.powerPasswordBody(route.username ?? '', route.label),
          confirmLabel: switch (a) {
            PowerAction.sleep => l.powerSleep,
            PowerAction.restart || PowerAction.restartSafe => l.powerRestart,
            PowerAction.shutDown => l.powerShutDown,
          },
        );
        if (password == null) return backedOut;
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
        PowerAction.restart || PowerAction.restartSafe =>
          l.powerRestarting(host.label),
        PowerAction.shutDown => l.powerShuttingDown(host.label),
      });
      return (done: true, failure: null);
    }
    return (
      done: false,
      failure: powerFailureText(l.powerFailed(host.label), detail),
    );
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
  bool Function(Host)? keep,
}) {
  for (final s in scope.sessions.sessions.toList()) {
    if (keep?.call(s.host) ?? false) continue;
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
/// agent has accepted (or with why it wouldn't, in words), after the panel
/// confirmed it.
Future<_Tried> _runThroughAgent(
  BuildContext context,
  Host host,
  ServerDevice device,
  PowerAction a,
) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final server = scope.server;
  if (server == null) return (done: false, failure: null);
  void finish(String message) => messenger.toast(message);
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
    return (done: false, failure: e.message);
  }
  if (answer is Map && answer['answered'] == false) {
    // It went offline before answering: asked, but whether it's going
    // isn't known (its network may only have dropped), so its sessions are
    // left to end, or not, on their own.
    finish(switch (a) {
      PowerAction.sleep => l.powerSleepAsked(host.label),
      PowerAction.restart => l.powerRestartAsked(host.label),
      PowerAction.restartSafe => l.powerRestartSafeAsked(host.label),
      PowerAction.shutDown => l.powerShutDownAsked(host.label),
    });
    unawaited(server.refresh());
    return (done: true, failure: null);
  }
  // A restart keeps the computer's own sessions open on their Restarting
  // page, which brings them back by themselves (restart_wait.dart); sleep
  // and shut down close them, and anything else to the same machine.
  final restarting =
      a == PowerAction.restart || a == PowerAction.restartSafe;
  _closeSessions(
    scope,
    host,
    noKeys,
    throughAgent: device,
    keep: restarting ? (s) => s.id == host.id : null,
  );
  finish(switch (a) {
    PowerAction.sleep => l.powerSleeping(host.label),
    PowerAction.restart => l.powerRestarting(host.label),
    PowerAction.restartSafe => l.powerRestartingSafe(host.label),
    PowerAction.shutDown => l.powerShuttingDown(host.label),
  });
  unawaited(server.refresh());
  return (done: true, failure: null);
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
