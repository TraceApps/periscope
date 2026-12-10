import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Working on it: the web console's and the browser viewer's .spinner, the
/// same everywhere. Half a ring (from the top-left round to the right) in
/// the accent, turning once every 800 ms at a steady speed; with motion
/// turned down, a still ring with only its left quarter open, so it still
/// reads as working.
///
/// [strokeWidth] and [color] as CircularProgressIndicator's, which it
/// replaces. 20 across unless its parent sizes it (16 with a 2 stroke is
/// the web's .spinner.small).
class PsSpinner extends StatefulWidget {
  const PsSpinner({
    this.strokeWidth = 2.5,
    this.color,
    this.semanticsLabel,
    super.key,
  });

  final double strokeWidth;
  final Color? color;

  /// What it's working on, for a screen reader.
  final String? semanticsLabel;

  /// One turn, as the web's `spin 0.8s linear infinite`.
  static const Duration turn = Duration(milliseconds: 800);

  @override
  State<PsSpinner> createState() => _PsSpinnerState();
}

class _PsSpinnerState extends State<PsSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: PsSpinner.turn,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _turn.stop();
      _turn.value = 0;
    } else if (!_turn.isAnimating) {
      _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final color = widget.color ?? PsColors.of(context).accent;
    return Semantics(
      label: widget.semanticsLabel,
      child: SizedBox.square(
        dimension: 20,
        child: RotationTransition(
          turns: _turn,
          child: CustomPaint(
            painter: _Arc(
              color: color,
              stroke: widget.strokeWidth,
              sweep: still ? 270 : 180,
            ),
          ),
        ),
      ),
    );
  }
}

class _Arc extends CustomPainter {
  const _Arc({required this.color, required this.stroke, required this.sweep});

  final Color color;
  final double stroke;
  final double sweep;

  @override
  void paint(Canvas canvas, Size size) {
    // A CSS border on a circle: drawn inside the box, the top border
    // starting at the top-left diagonal.
    final r = (math.min(size.width, size.height) - stroke) / 2;
    canvas.drawArc(
      Rect.fromCircle(center: size.center(Offset.zero), radius: r),
      -0.75 * math.pi,
      sweep / 180 * math.pi,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_Arc old) =>
      old.color != color || old.stroke != stroke || old.sweep != sweep;
}
