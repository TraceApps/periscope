import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../hosts/model/host.dart';
import '../server/manage/ping_view.dart';
import 'wake_and_wait.dart';
import 'wake_job.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// Wakes [host] and waits for it, showing progress, to connect once it's
/// up.
///
/// Resolves true when the host came up, or the user chose to connect anyway;
/// false when they gave up.
Future<bool> wakeAndWaitFor(BuildContext context, Host host) async {
  final result = await showPsDialog<WakeOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) =>
        WakeDialog(job: () => HostWakeJob(ctx, host), connecting: true),
  );
  return result == WakeOutcome.connect;
}

/// How a wake shown in the waking dialog ended.
enum WakeOutcome {
  /// Connect now: it came up and Connect was pressed (or, for a
  /// wake-then-connect, it came up, or Connect Anyway was pressed).
  connect,

  /// It came up, and the dialog was closed without connecting.
  awake,

  /// Closed while still waiting: the caller keeps watching in the
  /// background, so nothing is lost.
  waiting,

  /// Closed after it didn't answer, or the wake couldn't be sent.
  closed,
}

/// Wakes a machine and shows it happening, for a plain Wake: the beacon
/// while it waits, with the wakes sent and the time so far; "Is Awake" with
/// Connect once it's up; why it didn't answer, with Keep Trying, after two
/// minutes. [job] makes the wake (a fresh one for each wait).
///
/// [connecting]: a Wake and Connect, which ends in
/// [WakeOutcome.connect] as soon as it's up (see [WakeDialog.connecting]).
Future<WakeOutcome> showWake(
  BuildContext context,
  WakeJob Function() job, {
  bool connecting = false,
}) async {
  final result = await showPsDialog<WakeOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (_) => WakeDialog(job: job, connecting: connecting),
  );
  return result ?? WakeOutcome.closed;
}

/// Asks first when the user has turned that on (Settings > Confirm Before
/// Waking). A machine waking on its own is surprising enough that some
/// people want every wake to be deliberate.
Future<bool> confirmWake(
  BuildContext context,
  String label, {
  required bool thenConnect,
}) async {
  if (!AppScope.of(context).settings.confirmBeforeWake) return true;
  final l = context.l10n;
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(
        thenConnect ? l.hostsWakeAndConnectTitle : l.hostsWakeTitle,
      ),
      content: Text(
        thenConnect ? l.hostsWakeAndConnectBody(label) : l.hostsWakeBody(label),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        // With Wake's bolt, as the web's.
        FilledButton.icon(
          onPressed: () => Navigator.of(ctx).pop(true),
          icon: const Icon(PsIcons.lightning, size: 16),
          label: Text(thenConnect ? l.hostsWakeAndConnect : l.commonWake),
        ),
      ],
    ),
  );
  return go == true && context.mounted;
}

/// The waking dialog. [connecting]: a wake-then-connect, which connects by
/// itself once the machine is up and offers Connect Anyway; otherwise a
/// plain Wake, which says it's awake and offers Connect.
class WakeDialog extends StatefulWidget {
  const WakeDialog({required this.job, this.connecting = false, super.key});

  final WakeJob Function() job;
  final bool connecting;

  @override
  State<WakeDialog> createState() => _WakeDialogState();
}

class _WakeDialogState extends State<WakeDialog> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  /// One ring going out once, when the computer answers: the moment it
  /// woke, felt rather than only read (the web console's beacon does the
  /// same). Not with motion turned down.
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: Tk.ping,
  );

  StreamSubscription<WakeProgress>? _sub;

  /// Kept for the resends, so a relay is signed in to once per wait.
  WakeJob? _job;
  WakeProgress? _progress;
  String _label = '';
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _job?.close();
    _pulse.dispose();
    _burst.dispose();
    super.dispose();
  }

  /// The rings move while the wait is live, unless motion is turned down.
  void _animate() {
    final live = _progress == null || _progress is WakeWaiting;
    if (live && !MediaQuery.disableAnimationsOf(context)) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate();
  }

  void _start() {
    if (!mounted) return;
    _sub?.cancel();
    _job?.close();
    final job = _job = widget.job();
    setState(() {
      _progress = null;
      _label = job.label;
    });
    _animate();
    final waiter = WakeAndWait(
      sendPacket: job.send,
      isUp: job.isUp,
      log: job.log.add,
      noRoute: context.l10n.wakeSendFailed,
    );
    _sub = waiter.run().listen((p) {
      if (!mounted) return;
      setState(() => _progress = p);
      _animate();
      if (p is WakeUp && !MediaQuery.disableAnimationsOf(context)) {
        unawaited(_burst.forward(from: 0));
      }
      if (p is WakeUp && widget.connecting) {
        // A beat so the change to "awake" registers before the session
        // screen replaces it.
        Future<void>.delayed(const Duration(milliseconds: 450), () {
          if (mounted) Navigator.of(context).pop(WakeOutcome.connect);
        });
      }
    });
  }

  /// Check From the Network for the computer [job] wakes, at the address
  /// it's woken at, as its page offers it.
  Future<void> _checkFromNetwork(ServerWakeJob job) async {
    final scope = AppScope.of(context);
    final server = scope.server;
    if (server == null) return;
    final address = await job.wakeAddress();
    if (!mounted || address == null) return;
    await showProbe(
      context,
      server,
      job.id,
      job.label,
      address,
      () => scope.hosts.hosts,
    );
  }

  /// Closing: while it still waits, the caller watches on in the background.
  void _close() => Navigator.of(context).pop(switch (_progress) {
    null || WakeWaiting() => WakeOutcome.waiting,
    WakeUp() => WakeOutcome.awake,
    WakeTimedOut() || WakeFailed() => WakeOutcome.closed,
  });

  String _clock(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final p = _progress;
    final job = _job;
    final label = _label;

    final l = context.l10n;
    final (String title, String body) = switch (p) {
      null => (l.wakeTitle(label), l.wakeSending),
      WakeWaiting(:final elapsed, :final packetsSent) => (
        l.wakeTitle(label),
        job?.waiting(l, packetsSent, _clock(elapsed)) ?? '',
      ),
      WakeUp() => (
        l.wakeAwakeTitle(label),
        widget.connecting ? l.wakeAwakeBody : l.wakeReadyBody,
      ),
      WakeTimedOut(:final arpCaveat) => (
        l.wakeTimedOutTitle(label),
        job?.timedOut(l, arpCaveat: arpCaveat) ??
            (arpCaveat ? l.wakeTimedOutArp : l.wakeTimedOutFirmware),
      ),
      WakeFailed(:final error) => (l.wakeFailedTitle, '$error'),
    };

    final done = p is WakeUp;
    final stopped = p is WakeTimedOut || p is WakeFailed;
    final beaconColor = done ? c.reachable : (stopped ? c.danger : c.sleeping);
    final through = p is WakeWaiting
        ? p.last.through.where((t) => t.isNotEmpty).toList()
        : const <String>[];
    final where = through.isEmpty ? '' : l.wakeSentThrough(andList(through));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (widget.connecting) {
          Navigator.of(context).pop(WakeOutcome.closed);
        } else {
          _close();
        }
      },
      child: AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(Tk.s5, Tk.s5, Tk.s5, 0),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 120,
                height: 120,
                child: AnimatedBuilder(
                  animation: Listenable.merge(<Listenable>[_pulse, _burst]),
                  builder: (context, _) => CustomPaint(
                    painter: _BeaconPainter(
                      progress: _pulse.value,
                      color: beaconColor,
                      active: !done && !stopped,
                      still: MediaQuery.disableAnimationsOf(context),
                      burst: _burst.isAnimating ? _burst.value : null,
                    ),
                    child: Center(
                      // A cross-fade on the move token, as the web console's.
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : Tk.move,
                        switchInCurve: Tk.ease,
                        switchOutCurve: Tk.exitReverse,
                        child: Icon(
                          done
                              ? PsIcons.checkCircle
                              : stopped
                              ? PsIcons.warningCircle
                              : PsIcons.lightning,
                          key: ValueKey<int>(done ? 1 : stopped ? 2 : 0),
                          size: 36,
                          color: beaconColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Tk.s4),
              Text(title, style: t.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: Tk.s2),
              Semantics(
                liveRegion: true,
                child: Text(
                  body,
                  style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  textAlign: TextAlign.center,
                ),
              ),
              if (where.isNotEmpty) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(
                  where,
                  style: t.bodySmall?.copyWith(color: c.textFaint),
                  textAlign: TextAlign.center,
                ),
              ],
              // A computer that didn't answer: something on its network
              // can tell asleep or off from on with its agent not connected.
              if (p is WakeTimedOut && job is ServerWakeJob)
                Padding(
                  padding: const EdgeInsets.only(top: Tk.s2),
                  child: TextButton.icon(
                    onPressed: () => unawaited(_checkFromNetwork(job)),
                    icon: const Icon(PsIcons.speedometer, size: 16),
                    label: Text(l.probeAction),
                  ),
                ),
              if (job != null) _details(context, job),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: widget.connecting
            ? _connectActions(context, p, done, stopped)
            : _wakeActions(context, p),
      ),
    );
  }

  /// This wake's own lines (see [WakeLog]), behind Details: the route and
  /// why, a router's interfaces and command, what the server answered and
  /// its own lines, each resend, and how it ended. The web console's waking
  /// dialog has the same.
  Widget _details(BuildContext context, WakeJob job) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return ListenableBuilder(
      listenable: job.log,
      builder: (context, _) {
        final lines = job.log.lines;
        if (lines.isEmpty) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: Tk.s2),
            Center(
              child: TextButton.icon(
                onPressed: () => setState(() => _showDetails = !_showDetails),
                iconAlignment: IconAlignment.end,
                icon: AnimatedRotation(
                  turns: _showDetails ? 0.5 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : Tk.quick,
                  curve: Tk.ease,
                  child: const Icon(PsIcons.caretDown, size: 18),
                ),
                label: Text(_showDetails ? l.wakeHideDetails : l.wakeDetails),
              ),
            ),
            if (_showDetails) ...<Widget>[
              Container(
                constraints: const BoxConstraints(maxHeight: 200),
                decoration: BoxDecoration(
                  color: c.surfaceRaised,
                  border: Border.all(color: c.border),
                  borderRadius: BorderRadius.circular(Tk.radiusSm),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Tk.s3,
                    vertical: Tk.s2,
                  ),
                  child: SelectableText(
                    lines.join('\n'),
                    style: monoStyle(context, size: 12, color: c.textSecondary),
                  ),
                ),
              ),
              Center(
                child: TextButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.maybeOf(context);
                    await Clipboard.setData(
                      ClipboardData(text: '${lines.join('\n')}\n'),
                    );
                    messenger?.toast(l.wakeDetailsCopied);
                  },
                  icon: const Icon(PsIcons.copy, size: 16),
                  label: Text(l.wakeDetailsCopy),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// Wake and Connect: Cancel, Keep Trying once it timed out (Try Again
  /// when it couldn't be sent), and Connect Anyway until it's up.
  List<Widget> _connectActions(
    BuildContext context,
    WakeProgress? p,
    bool done,
    bool stopped,
  ) => <Widget>[
    TextButton(
      onPressed: () => Navigator.of(context).pop(WakeOutcome.closed),
      child: Text(context.l10n.commonCancel),
    ),
    if (stopped && p is WakeTimedOut)
      FilledButton.tonal(
        onPressed: _start,
        child: Text(context.l10n.wakeKeepTrying),
      ),
    if (p is WakeFailed)
      FilledButton.tonal(
        onPressed: _start,
        child: Text(context.l10n.commonTryAgain),
      ),
    if (!done)
      FilledButton(
        onPressed: () => Navigator.of(context).pop(WakeOutcome.connect),
        child: Text(context.l10n.wakeConnectAnyway),
      ),
  ];

  /// A plain Wake: Close throughout; Connect once it's up; Keep Trying once
  /// it timed out; Try Again when it couldn't be sent.
  List<Widget> _wakeActions(BuildContext context, WakeProgress? p) => <Widget>[
    TextButton(onPressed: _close, child: Text(context.l10n.commonClose)),
    if (p is WakeUp)
      FilledButton(
        onPressed: () => Navigator.of(context).pop(WakeOutcome.connect),
        child: Text(context.l10n.commonConnect),
      ),
    if (p is WakeTimedOut)
      FilledButton(onPressed: _start, child: Text(context.l10n.wakeKeepTrying)),
    if (p is WakeFailed)
      FilledButton(onPressed: _start, child: Text(context.l10n.commonTryAgain)),
  ];
}

/// Rings expanding from the center, like a sonar ping, for as long as the
/// wait is live; one still ring once it has ended. With motion turned down,
/// one faint ring stands still while it waits.
class _BeaconPainter extends CustomPainter {
  _BeaconPainter({
    required this.progress,
    required this.color,
    required this.active,
    required this.still,
    this.burst,
  });

  final double progress;
  final Color color;
  final bool active;
  final bool still;

  /// How far the one ring of a computer answering has gone out (0 to 1),
  /// or null when there's none.
  final double? burst;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = math.min(size.width, size.height) / 2;
    const inner = 30.0;

    canvas.drawCircle(
      center,
      inner,
      Paint()..color = color.withValues(alpha: 0.14),
    );

    if (!active || still) {
      canvas.drawCircle(
        center,
        inner,
        Paint()
          ..color = color.withValues(alpha: active ? 0.3 : 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      if (burst case final b?) {
        final t = Curves.easeOut.transform(b);
        canvas.drawCircle(
          center,
          inner + (maxR - inner) * t,
          Paint()
            ..color = color.withValues(alpha: (1 - b) * 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5 * (1 - b) + 1,
        );
      }
      return;
    }

    for (var i = 0; i < 3; i++) {
      final t = (progress + i / 3) % 1.0;
      final r = inner + (maxR - inner) * Curves.easeOut.transform(t);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = color.withValues(alpha: (1 - t) * 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_BeaconPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.active != active ||
      old.still != still ||
      old.burst != burst;
}
