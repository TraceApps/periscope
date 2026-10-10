import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../model/host.dart';

/// Reachability indicator: status by light and shape.
///
/// Color alone is not the signal. Each state also has its own shape, so it
/// reads in grayscale, for anyone who can't tell the colors apart, and at a
/// glance on a phone in daylight (the same shapes as the web console's
/// StatusDot):
///
/// * reachable   filled disc (lit), with a ring around it while in use
/// * sleeping    crescent (dimmed, moonlight)
/// * unreachable hollow ring (dark: nothing there)
/// * unknown     dotted ring (checking)
///
/// A screen reader hears the state as a word, unless [announce] is off
/// because the word is already written beside the dot.
class StatusDot extends StatelessWidget {
  const StatusDot({
    required this.status,
    this.size = 9,
    this.announce = true,
    this.inUse = false,
    super.key,
  });

  final Reachability status;
  final double size;
  final bool announce;

  /// Someone is connected to it now.
  final bool inUse;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final (Color color, _Shape shape) = switch (status) {
      Reachability.reachable => (c.reachable, inUse ? _Shape.inUse : _Shape.disc),
      Reachability.sleeping => (c.sleeping, _Shape.crescent),
      Reachability.unreachable => (c.unreachable, _Shape.ring),
      Reachability.unknown => (c.textFaint, _Shape.dotted),
    };

    final dot = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DotPainter(color: color, shape: shape),
      ),
    );
    if (!announce) return ExcludeSemantics(child: dot);
    final l = context.l10n;
    return Semantics(
      label: switch (status) {
        Reachability.reachable => l.statusOnline,
        Reachability.sleeping => l.statusAsleep,
        Reachability.unreachable => l.statusOffline,
        Reachability.unknown => l.statusChecking,
      },
      child: dot,
    );
  }
}

enum _Shape { disc, inUse, crescent, ring, dotted }

class _DotPainter extends CustomPainter {
  const _DotPainter({required this.color, required this.shape});

  final Color color;
  final _Shape shape;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color;

    switch (shape) {
      case _Shape.disc:
        canvas.drawCircle(center, r, paint);
      case _Shape.inUse:
        canvas.drawCircle(center, r * 0.58, paint);
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.13;
        canvas.drawCircle(center, r - paint.strokeWidth / 2, paint);
      case _Shape.crescent:
        // A disc with a smaller one taken out of its upper right.
        final moon = Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: center, radius: r * 0.92)),
          Path()
            ..addOval(
              Rect.fromCircle(
                center: center.translate(r * 0.42, -r * 0.36),
                radius: r * 0.72,
              ),
            ),
        );
        canvas.drawPath(moon, paint);
      case _Shape.ring:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.17;
        canvas.drawCircle(center, r * 0.86 - paint.strokeWidth / 2, paint);
      case _Shape.dotted:
        // Eight dots around a ring.
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawCircle(
            center.translate(r * 0.7 * math.cos(a), r * 0.7 * math.sin(a)),
            r * 0.15,
            paint,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.color != color || old.shape != shape;
}
