import 'package:flutter/widgets.dart';

/// A sideways scroller whose ends fade out where there's more to scroll,
/// so a row of keys cut off at the screen's edge reads as "more this way"
/// rather than as the last one being clipped.
class EdgeFade extends StatefulWidget {
  const EdgeFade({required this.child, this.extent = 28, super.key});

  /// The scrollable, scrolling sideways.
  final Widget child;

  /// How far in from each end the fade reaches.
  final double extent;

  @override
  State<EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<EdgeFade> {
  bool _before = false;
  bool _after = false;

  bool _update(ScrollMetrics m) {
    if (m.axis != Axis.horizontal) return false;
    final before = m.extentBefore > 0.5;
    final after = m.extentAfter > 0.5;
    if (before != _before || after != _after) {
      setState(() {
        _before = before;
        _after = after;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _update(n.metrics),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            final f = rect.width <= 0
                ? 0.0
                : (widget.extent / rect.width).clamp(0.0, 0.5);
            const clear = Color(0x00000000);
            const solid = Color(0xFF000000);
            return LinearGradient(
              colors: <Color>[
                _before ? clear : solid,
                solid,
                solid,
                _after ? clear : solid,
              ],
              stops: <double>[0, f, 1 - f, 1],
            ).createShader(rect);
          },
          child: widget.child,
        ),
      ),
    );
  }
}
