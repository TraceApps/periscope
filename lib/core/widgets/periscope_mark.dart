import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Periscope's mark: a periscope rising from the waterline, sending sonar
/// arcs from its lens. In the app it's the line mark in the accent (brass),
/// as the web console draws it; the tile of the brand gradient is only the
/// app's icon on the system (tool/icons/render_icons_test.dart).
///
/// Drawn rather than bundled so it stays sharp at any size, follows the
/// user's accent, and can animate. Still by default; with [animate] (while a
/// session connects) the sonar pings travel outward and the water drifts
/// left, the same as the web console's ConnectingMark and the browser
/// viewer's. Everywhere else it stays still.
class PeriscopeMark extends StatefulWidget {
  const PeriscopeMark({
    this.size = 32,
    this.animate = false,
    this.tile = false,
    this.color,
    super.key,
  });

  final double size;

  /// The glyph's color without the tile, where not the accent (the kind of
  /// a machine, drawn as the icons beside it are).
  final Color? color;

  /// The sonar pings travel out and the water drifts while true (connecting).
  final bool animate;

  /// Without the tile, the glyph is drawn in the accent on transparency.
  final bool tile;

  @override
  State<PeriscopeMark> createState() => _PeriscopeMarkState();
}

// TickerProviderStateMixin: the clock is made again whenever motion is
// turned back on.
class _PeriscopeMarkState extends State<PeriscopeMark>
    with TickerProviderStateMixin {
  // A long run so every part's own period (3 s pings, 8 s and 11 s water)
  // divides it, and the loop wraps with no jump. 264 = lcm(3, 8, 11).
  static const Duration _cycle = Duration(seconds: 264);
  AnimationController? _clock;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _retune();
  }

  @override
  void didUpdateWidget(PeriscopeMark old) {
    super.didUpdateWidget(old);
    _retune();
  }

  /// Runs the clock while asked to animate. With motion turned down the
  /// water holds still and the pings go out at half speed, as the web
  /// console's and the browser viewer's (prefers-reduced-motion): it still
  /// says it's working.
  void _retune() {
    final run = widget.animate;
    if (run && _clock == null) {
      _clock = AnimationController(vsync: this, duration: _cycle)..repeat();
    } else if (!run && _clock != null) {
      _clock!.dispose();
      _clock = null;
    }
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    MarkPainter painter(double? time) => MarkPainter(
      from: c.accent,
      to: c.accentAlt,
      glyph: widget.tile ? Colors.white : (widget.color ?? c.accent),
      tile: widget.tile,
      time: time,
      calm: calm,
    );
    final clock = _clock;
    return SizedBox.square(
      dimension: widget.size,
      child: clock == null
          ? CustomPaint(painter: painter(null))
          : AnimatedBuilder(
              animation: clock,
              builder: (context, _) => CustomPaint(
                painter: painter(clock.value * _cycle.inSeconds),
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
    this.time,
    this.calm = false,
  });

  final Color from;
  final Color to;
  final Color glyph;
  final bool tile;

  /// Seconds since the animation began, or null for a still mark.
  final double? time;

  /// Motion turned down: still water, pings at half speed (6 s).
  final bool calm;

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

    final t = time;
    // Connecting: the water drifts left, behind the glyph, in the plain frame
    // (the same geometry the web console and browser viewer use).
    if (t != null) _driftWater(canvas, box, calm ? 0 : t);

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

    // Sonar arcs from the lens. Still, the inner one is stronger; connecting,
    // three travel outward together and fade.
    const center = Offset(62, 30);
    const sweep = math.pi / 2.4;
    final arcs = t == null
        ? const <(double, double)>[(15, 0.95), (24, 0.55)]
        : <(double, double)>[
            for (var i = 0; i < 3; i++)
              () {
                final p = ((t / (calm ? 6 : 3)) + i / 3) % 1.0;
                return (7.5 + p * 37.5, _ping(p));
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

    // The still waterline the mast rises from (the drifting one, above, takes
    // its place while connecting).
    if (t == null) {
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
    }
    if (!tile) canvas.restore();
  }

  /// A ping's opacity over its life (0 to 1): quick in, held, then out, the
  /// same shape the web uses.
  double _ping(double t) {
    if (t < 0.1) return t / 0.1 * 0.95;
    if (t < 0.7) return 0.95 - (t - 0.1) / 0.6 * 0.45;
    return 0.5 * (1 - (t - 0.7) / 0.3);
  }

  /// Rounded cartoon waves drifting left, two layers with a light body under
  /// the front one. Each shifts by exactly one of its wavelengths per loop, so
  /// there is no seam, and is clipped to the frame so the ends never show.
  void _driftWater(Canvas canvas, Rect box, double t) {
    canvas.save();
    canvas.clipRect(box);
    // back, then front (with a filled body)
    _waterLayer(canvas, base: 83, w: 18, amp: 7, strokeWidth: 3.8, opacity: 0.4, seconds: 11, time: t, fill: false);
    _waterLayer(canvas, base: 80, w: 14, amp: 9, strokeWidth: 5, opacity: 0.9, seconds: 8, time: t, fill: true);
    canvas.restore();
  }

  void _waterLayer(
    Canvas canvas, {
    required double base,
    required double w,
    required double amp,
    required double strokeWidth,
    required double opacity,
    required double seconds,
    required double time,
    required bool fill,
  }) {
    final period = 2 * w;
    final from = -2 * period, to = 100 + 2 * period;
    final dx = -((time / seconds) % 1.0) * period; // leftward
    canvas.save();
    canvas.translate(dx, 0);

    final surface = Path()..moveTo(from, base);
    var up = true;
    for (var x = from; x < to - 0.001; x += w) {
      surface.quadraticBezierTo(x + w / 2, base + (up ? -amp : amp), x + w, base);
      up = !up;
    }

    if (fill) {
      final body = Path.from(surface)
        ..lineTo(to, 118)
        ..lineTo(from, 118)
        ..close();
      canvas.drawPath(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[glyph.withValues(alpha: 0.18), glyph.withValues(alpha: 0)],
          ).createShader(Rect.fromLTRB(from, base - amp, to, 118)),
      );
    }
    canvas.drawPath(
      surface,
      Paint()
        ..color = glyph.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = strokeWidth,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(MarkPainter old) =>
      old.from != from ||
      old.to != to ||
      old.glyph != glyph ||
      old.time != time ||
      old.calm != calm ||
      old.tile != tile;
}
