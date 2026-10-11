import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Periscope's mark: a periscope rising from the waterline, sending sonar
/// arcs from its lens. In the app it's the line mark in the accent (brass),
/// as the web console draws it; the tile of the brand gradient is only the
/// app's icon on the system (tool/icons/render_icons_test.dart).
///
/// Drawn rather than bundled so it stays sharp at any size, follows the
/// user's accent, and can animate (the arcs pulse while connecting).
class PeriscopeMark extends StatelessWidget {
  const PeriscopeMark({
    this.size = 32,
    this.pulse,
    this.tile = false,
    this.color,
    super.key,
  });

  final double size;

  /// The glyph's color without the tile, where not the accent (the kind of
  /// a machine, drawn as the icons beside it are).
  final Color? color;

  /// 0 to 1: the sonar arcs travel outward with it. Null draws them still.
  final double? pulse;

  /// Without the tile, the glyph is drawn in the accent on transparency.
  final bool tile;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: MarkPainter(
          from: c.accent,
          to: c.accentAlt,
          glyph: tile ? Colors.white : (color ?? c.accent),
          tile: tile,
          pulse: pulse,
        ),
      ),
    );
  }
}

class MarkPainter extends CustomPainter {
  const MarkPainter({
    required this.from,
    required this.to,
    required this.glyph,
    this.tile = true,
    this.pulse,
  });

  final Color from;
  final Color to;
  final Color glyph;
  final bool tile;
  final double? pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 100;
    canvas.scale(k);
    const box = Rect.fromLTWH(0, 0, 100, 100);

    if (tile) {
      final rrect = RRect.fromRectAndRadius(box, const Radius.circular(26));
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            colors: <Color>[from, to],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(box),
      );
      // A soft highlight across the top, the way light sits on glass.
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            colors: <Color>[
              Colors.white.withValues(alpha: 0.10),
              Colors.white.withValues(alpha: 0),
            ],
            begin: Alignment.topCenter,
            end: Alignment.center,
          ).createShader(box),
      );
    }

    // Without a tile the lens window is a hole, so the glyph gets its own
    // layer for the hole to be cut from.
    if (!tile) canvas.saveLayer(box, Paint());

    // The arcs make the glyph right-heavy; shift it to sit optically centered.
    canvas.translate(-5, 1);

    final stroke = Paint()
      ..color = glyph
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // The mast, turning at the top into the head.
    final mast = Path()
      ..moveTo(38, 74)
      ..lineTo(38, 42)
      ..quadraticBezierTo(38, 30, 50, 30)
      ..lineTo(56, 30);
    canvas.drawPath(mast, stroke..strokeWidth = 9);

    // The head housing, with its lens window.
    final head = RRect.fromRectAndRadius(
      const Rect.fromLTWH(49, 20, 20, 20),
      const Radius.circular(Tk.radiusSm),
    );
    canvas.drawRRect(head, Paint()..color = glyph);
    canvas.drawCircle(
      const Offset(62, 30),
      4.6,
      tile
          ? (Paint()..color = Color.lerp(from, to, 0.35)!)
          : (Paint()..blendMode = BlendMode.clear),
    );

    // Sonar arcs from the lens. Still, the inner one is stronger; pulsing,
    // each travels outward and fades.
    const center = Offset(62, 30);
    const sweep = math.pi / 2.4;
    final arcs = pulse == null
        ? const <(double, double)>[(15, 0.95), (24, 0.55)]
        : <(double, double)>[
            for (final phase in <double>[0, 0.5])
              () {
                final t = (pulse! + phase) % 1.0;
                return (12 + t * 18, (1 - t) * 0.95);
              }(),
          ];
    for (final (r, a) in arcs) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -sweep / 2,
        sweep,
        false,
        Paint()
          ..color = glyph.withValues(alpha: a)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5,
      );
    }

    // The waterline the mast rises from.
    final water = Path()..moveTo(20, 78);
    for (var x = 20.0; x <= 80; x += 1) {
      water.lineTo(x, 78 + math.sin((x - 20) / 60 * math.pi * 3) * 2.2);
    }
    canvas.drawPath(
      water,
      Paint()
        ..color = glyph.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5,
    );
    if (!tile) canvas.restore();
  }

  @override
  bool shouldRepaint(MarkPainter old) =>
      old.from != from ||
      old.to != to ||
      old.glyph != glyph ||
      old.pulse != pulse ||
      old.tile != tile;
}
