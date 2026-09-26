import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';

/// A round close-up of the desktop under a finger, floating above it where
/// the finger doesn't hide it: what a thumb covers is exactly what it is
/// aiming at.
class MagnifierLoupe extends StatelessWidget {
  const MagnifierLoupe({
    required this.desktop,
    required this.contentRect,
    required this.at,
    required this.area,
    required this.scale,
    super.key,
  });

  /// The live picture of the desktop, usually its [Texture].
  final Widget desktop;

  /// Where the desktop is drawn, in the same coordinates as [at].
  final Rect contentRect;

  /// The finger.
  final Offset at;
  final Size area;

  /// Screen points per remote pixel as the desktop is drawn now.
  final double scale;

  static const double diameter = 124;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    const d = diameter;
    const lift = 56.0;
    // Above the finger, unless that runs off the top.
    var cy = at.dy - d / 2 - lift;
    if (cy - d / 2 < 8) cy = at.dy + d / 2 + lift;
    final cx = at.dx.clamp(
      d / 2 + 6,
      math.max(d / 2 + 6, area.width - d / 2 - 6),
    );
    return Positioned(
      left: cx - d / 2,
      top: cy - d / 2,
      width: d,
      height: d,
      child: IgnorePointer(
        child: Container(
          // The ring over the picture, the shadow under it.
          foregroundDecoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: c.accent, width: 2.5),
          ),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipOval(
            child: CustomPaint(
              foregroundPainter: _Crosshair(c.accent),
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: <Widget>[_zoomed()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _zoomed() {
    final m = magnificationFor(scale);
    final offset = at - contentRect.topLeft;
    return Positioned(
      left: diameter / 2 - offset.dx * m,
      top: diameter / 2 - offset.dy * m,
      width: contentRect.width * m,
      height: contentRect.height * m,
      child: desktop,
    );
  }
}

/// How much the loupe enlarges a desktop drawn at [scale] screen points per
/// remote pixel: to about 1.6 points a pixel, between 2 and 6 times.
double magnificationFor(double scale) =>
    (1.6 / math.max(scale, 0.01)).clamp(2.0, 6.0);

class _Crosshair extends CustomPainter {
  const _Crosshair(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const gap = 4.0;
    const len = 9.0;
    canvas
      ..drawLine(c.translate(-gap - len, 0), c.translate(-gap, 0), p)
      ..drawLine(c.translate(gap, 0), c.translate(gap + len, 0), p)
      ..drawLine(c.translate(0, -gap - len), c.translate(0, -gap), p)
      ..drawLine(c.translate(0, gap), c.translate(0, gap + len), p);
  }

  @override
  bool shouldRepaint(_Crosshair old) => old.color != color;
}
