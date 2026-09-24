import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../hosts/model/host.dart';
import 'wake_and_wait.dart';
import 'wake_sender.dart';
import '../../l10n/l10n.dart';

/// Wakes [host] and waits for it, showing progress.
///
/// Resolves true when the host came up, or the user chose to connect anyway;
/// false when they gave up.
Future<bool> wakeAndWaitFor(BuildContext context, Host host) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _WakeDialog(host: host),
  );
  return result ?? false;
}

class _WakeDialog extends StatefulWidget {
  const _WakeDialog({required this.host});

  final Host host;

  @override
  State<_WakeDialog> createState() => _WakeDialogState();
}

class _WakeDialogState extends State<_WakeDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  StreamSubscription<WakeProgress>? _sub;

  /// Kept for the resends, so a relay is signed in to once per wait.
  WakeSender? _sender;
  WakeProgress? _progress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sender?.close();
    _pulse.dispose();
    super.dispose();
  }

  void _start() {
    final scope = AppScope.of(context);
    final host = widget.host;
    _sub?.cancel();
    setState(() => _progress = null);
    _pulse.repeat();
    _sender?.close();
    final sender = _sender = WakeSender(context, host);
    final waiter = WakeAndWait(
      sendPacket: sender.send,
      isUp: () async => await scope.probe.probe(host) == Reachability.reachable,
    );
    _sub = waiter.run().listen((p) {
      if (!mounted) return;
      setState(() => _progress = p);
      switch (p) {
        case WakeUp():
          // A beat so the change to "awake" registers before the session
          // screen replaces it.
          Future<void>.delayed(const Duration(milliseconds: 450), () {
            if (mounted) Navigator.of(context).pop(true);
          });
          _pulse.stop();
        case WakeTimedOut():
        case WakeFailed():
          _pulse.stop();
        case WakeWaiting():
          break;
      }
    });
  }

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
    final host = widget.host;

    final l = context.l10n;
    final (String title, String body) = switch (p) {
      null => (l.wakeTitle(host.label), l.wakeSending),
      WakeWaiting(:final elapsed, :final packetsSent) => (
        l.wakeTitle(host.label),
        l.wakeWaiting(
          host.protocol.label,
          '${host.port}',
          packetsSent,
          _clock(elapsed),
        ),
      ),
      WakeUp() => (l.wakeAwakeTitle(host.label), l.wakeAwakeBody),
      WakeTimedOut(:final arpCaveat) => (
        l.wakeTimedOutTitle(host.label),
        arpCaveat ? l.wakeTimedOutArp : l.wakeTimedOutFirmware,
      ),
      WakeFailed(:final error) => (l.wakeFailedTitle, '$error'),
    };

    final done = p is WakeUp;
    final stopped = p is WakeTimedOut || p is WakeFailed;
    final beaconColor = done ? c.reachable : (stopped ? c.danger : c.accent);

    return AlertDialog(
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
                animation: _pulse,
                builder: (context, _) => CustomPaint(
                  painter: _BeaconPainter(
                    progress: _pulse.value,
                    color: beaconColor,
                    active: !done && !stopped,
                  ),
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Icon(
                        done
                            ? Icons.check_rounded
                            : stopped
                            ? Icons.power_off_outlined
                            : Icons.power_settings_new_rounded,
                        key: ValueKey<bool>(done || stopped),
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
            Text(
              body,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
              textAlign: TextAlign.center,
            ),
            if (p is WakeWaiting) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Text(
                p.last.targets.join('  '),
                style: monoStyle(context, size: 11, color: c.textFaint),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.l10n.commonCancel),
        ),
        if (stopped && p is WakeTimedOut)
          FilledButton.tonal(
            onPressed: _start,
            child: Text(context.l10n.wakeKeepTrying),
          ),
        if (!done)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.wakeConnectAnyway),
          ),
      ],
    );
  }
}

/// Rings expanding from the center, like a sonar ping, for as long as the
/// wait is live; one still ring once it has ended.
class _BeaconPainter extends CustomPainter {
  _BeaconPainter({
    required this.progress,
    required this.color,
    required this.active,
  });

  final double progress;
  final Color color;
  final bool active;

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

    if (!active) {
      canvas.drawCircle(
        center,
        inner,
        Paint()
          ..color = color.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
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
      old.progress != progress || old.color != color || old.active != active;
}
