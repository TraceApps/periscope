// What's drawn in Draw, over the picture: this side's own strokes at once,
// and others' where the computer doesn't put them in its picture. Sized to
// the shown picture, so its zoom and pan move it too; it takes no input.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../draw/draw_logic.dart';
import '../../draw/draw_session.dart';

class DrawLayer extends StatefulWidget {
  const DrawLayer({required this.draw, super.key});

  final DrawSession draw;

  @override
  State<DrawLayer> createState() => _DrawLayerState();
}

class _DrawLayerState extends State<DrawLayer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => _frame());

  Timer? _wake;
  int _now = 0;

  @override
  void initState() {
    super.initState();
    widget.draw.strokes.addListener(_frame);
    _frame(build: false);
  }

  @override
  void didUpdateWidget(DrawLayer old) {
    super.didUpdateWidget(old);
    if (old.draw != widget.draw) {
      old.draw.strokes.removeListener(_frame);
      widget.draw.strokes.addListener(_frame);
      _frame(build: false);
    }
  }

  /// Redrawn while something fades; asleep otherwise, woken when the next
  /// fade is due or something new comes.
  void _frame({bool build = true}) {
    if (!mounted) return;
    final board = widget.draw.board;
    final now = widget.draw.now;
    board.prune(now);
    final next = board.nextChange(now);
    _wake?.cancel();
    _wake = null;
    if (next == null) {
      if (_ticker.isActive) _ticker.stop();
    } else if (next <= now) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      _wake = Timer(Duration(milliseconds: next - now), _frame);
    }
    if (build) {
      setState(() => _now = now);
    } else {
      _now = now;
    }
  }

  @override
  void dispose() {
    widget.draw.strokes.removeListener(_frame);
    _wake?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: DrawPainter(
          board: widget.draw.board,
          hidden: Set<int>.of(widget.draw.hidden),
          now: _now,
          revision: widget.draw.strokes.value,
        ),
      ),
    ),
  );
}

/// The board's strokes in picture pixels: x and y as fractions of the
/// shown picture, widths of its height.
class DrawPainter extends CustomPainter {
  DrawPainter({required this.board, required this.hidden, required this.now, required this.revision});

  final DrawBoard board;

  /// This side's strokes the picture has now.
  final Set<int> hidden;
  final int now;
  final int revision;

  static Color colorOf(String hex) => Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    Offset at(int x, int y) => Offset(x / drawScale * size.width, y / drawScale * size.height);
    for (final s in board.strokes) {
      if (s.from == 'me' && hidden.contains(s.id)) continue;
      if (s.points.isEmpty) continue;
      final alpha = board.alpha(s, now);
      if (alpha <= 0) continue;
      final color = colorOf(s.color);
      final w = math.max(1.5, s.width / drawScale * size.height);
      final paint = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final pts = <Offset>[for (final p in s.points) at(p.$1, p.$2)];
      switch (s.tool) {
        case DrawTool.laser:
          for (var i = 1; i < pts.length; i++) {
            final a = pointAlpha(s, i, now);
            if (a <= 0) continue;
            canvas.drawLine(pts[i - 1], pts[i], paint..color = color.withValues(alpha: a));
          }
          final head = pointAlpha(s, pts.length - 1, now);
          if (head > 0) {
            final fill = Paint()..isAntiAlias = true;
            canvas
              ..drawCircle(pts.last, 1.6 * w, fill..color = color.withValues(alpha: 0.3 * head))
              ..drawCircle(pts.last, 0.9 * w, fill..color = color.withValues(alpha: head));
          }
        case DrawTool.pen:
        case DrawTool.highlighter:
          paint.color = color.withValues(alpha: alpha * (s.tool == DrawTool.highlighter ? highlighterAlpha : 1));
          if (pts.length == 1) {
            canvas.drawCircle(pts.first, w / 2, Paint()..color = paint.color);
            continue;
          }
          // One path: a highlighter's overlaps aren't darker.
          final path = Path()..moveTo(pts.first.dx, pts.first.dy);
          for (final p in pts.skip(1)) {
            path.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(path, paint);
        case DrawTool.arrow:
          paint.color = color.withValues(alpha: alpha);
          final a = pts.first, b = pts.last;
          if (a == b) {
            canvas.drawCircle(a, w / 2, Paint()..color = paint.color);
            continue;
          }
          final path = Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy);
          for (final h in arrowHead(a.dx, a.dy, b.dx, b.dy, w)) {
            path
              ..moveTo(h.$1, h.$2)
              ..lineTo(h.$3, h.$4);
          }
          canvas.drawPath(path, paint);
        case DrawTool.box:
          paint.color = color.withValues(alpha: alpha);
          canvas.drawRect(Rect.fromPoints(pts.first, pts.last), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DrawPainter old) => old.now != now || old.revision != revision || old.board != board || !_sameSet(old.hidden, hidden);
}

bool _sameSet(Set<int> a, Set<int> b) => a.length == b.length && a.containsAll(b);
