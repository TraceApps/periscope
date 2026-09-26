import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../view/desktop_view.dart';

/// The whole desktop in miniature, live, with the part on screen outlined:
/// where you are on a desktop too large to see at once. Dragging on it
/// moves the view there.
class DesktopMinimap extends StatelessWidget {
  const DesktopMinimap({
    required this.desktop,
    required this.view,
    required this.onMove,
    this.maxWidth = 150,
    this.maxHeight = 110,
    super.key,
  });

  /// The live picture of the desktop, usually its [Texture].
  final Widget desktop;
  final DesktopView view;

  /// Centers the view on this remote point.
  final ValueChanged<Offset> onMove;
  final double maxWidth;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final remote = view.remote;
    if (remote.isEmpty) return const SizedBox.shrink();
    final k = math.min(maxWidth / remote.width, maxHeight / remote.height);
    final size = remote * k;
    final seen = view.visibleRemote;
    final box = Rect.fromLTWH(
      seen.left * k,
      seen.top * k,
      seen.width * k,
      seen.height * k,
    );

    void move(Offset local) => onMove(local / k);

    return Semantics(
      label: context.l10n.sessionMinimap,
      child: GestureDetector(
        onPanDown: (d) => move(d.localPosition),
        onPanUpdate: (d) => move(d.localPosition),
        child: Container(
          width: size.width,
          height: size.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tk.radiusSm - 1),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                desktop,
                CustomPaint(painter: _Window(box, c.accent)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dims what is off screen and outlines what is on it.
class _Window extends CustomPainter {
  const _Window(this.box, this.color);

  final Rect box;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)));
    canvas.drawPath(
      outside,
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box.deflate(0.75), const Radius.circular(3)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Window old) => old.box != box || old.color != color;
}
