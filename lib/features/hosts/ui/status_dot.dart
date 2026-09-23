import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../model/host.dart';

/// Reachability indicator.
///
/// Colour alone is not the signal. Each state also has a distinct shape, so it
/// stays readable for anyone who cannot separate green from amber, and at a
/// glance on a phone in daylight:
///
/// * reachable   filled disc
/// * sleeping    hollow ring
/// * unreachable small dash
/// * unknown     faint dot
class StatusDot extends StatelessWidget {
  const StatusDot({required this.status, this.size = 9, super.key});

  final Reachability status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final (Color color, _Shape shape) = switch (status) {
      Reachability.reachable => (c.reachable, _Shape.filled),
      Reachability.sleeping => (c.sleeping, _Shape.ring),
      Reachability.unreachable => (c.unreachable, _Shape.dash),
      Reachability.unknown => (c.textFaint, _Shape.faint),
    };

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DotPainter(color: color, shape: shape),
      ),
    );
  }
}

enum _Shape { filled, ring, dash, faint }

class _DotPainter extends CustomPainter {
  const _DotPainter({required this.color, required this.shape});

  final Color color;
  final _Shape shape;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final paint = Paint()..isAntiAlias = true;

    switch (shape) {
      case _Shape.filled:
        paint.color = color;
        canvas.drawCircle(center, r, paint);
      case _Shape.ring:
        paint
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.28;
        canvas.drawCircle(center, r - paint.strokeWidth / 2, paint);
      case _Shape.dash:
        paint
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.26
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(center.dx - r * 0.7, center.dy),
          Offset(center.dx + r * 0.7, center.dy),
          paint,
        );
      case _Shape.faint:
        paint.color = color.withValues(alpha: 0.55);
        canvas.drawCircle(center, r * 0.55, paint);
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.color != color || old.shape != shape;
}

extension ReachabilityLabel on Reachability {
  String get label => switch (this) {
    Reachability.reachable => 'Reachable',
    Reachability.sleeping => 'Asleep',
    Reachability.unreachable => 'Unreachable',
    Reachability.unknown => 'Not Checked',
  };
}
