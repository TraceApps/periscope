import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Where the session about to open was launched from: the host card that
/// was tapped, in global coordinates, for [LaunchReveal] to grow out of.
class LaunchOrigin {
  LaunchOrigin._();

  static Rect? _rect;
  static DateTime? _at;

  /// How long an origin stays good. Opening a session can wait on a wake
  /// first, and a card that long ago may have scrolled anywhere, so a late
  /// session simply fades in.
  static const Duration freshFor = Duration(seconds: 2);

  /// Records [context]'s widget as the origin.
  static void from(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    _rect = box.localToGlobal(Offset.zero) & box.size;
    _at = DateTime.now();
  }

  /// The origin if one was recorded moments ago, once: taking it clears it.
  static Rect? take() {
    final (rect, at) = (_rect, _at);
    _rect = null;
    _at = null;
    if (rect == null || at == null) return null;
    if (DateTime.now().difference(at) > freshFor) return null;
    return rect;
  }
}

/// Grows [child] out of the card a session was launched from: a rounded
/// window opening from the card's place and shape to the whole view, so the
/// session reads as that card, opened. [generation] changes each time a
/// session opens; without a fresh [LaunchOrigin] (a widget, a link, Quick
/// Connect) the child appears as it otherwise would.
///
/// Honors the system's reduce-motion setting by not running at all.
class LaunchReveal extends StatefulWidget {
  const LaunchReveal({
    required this.generation,
    required this.child,
    super.key,
  });

  final int generation;
  final Widget child;

  @override
  State<LaunchReveal> createState() => _LaunchRevealState();
}

class _LaunchRevealState extends State<LaunchReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: Tk.slow,
  )..value = 1;

  /// The card, in this widget's coordinates, while the reveal runs.
  Rect? _from;

  @override
  void didUpdateWidget(LaunchReveal old) {
    super.didUpdateWidget(old);
    if (widget.generation == old.generation) return;
    final origin = LaunchOrigin.take();
    final box = context.findRenderObject();
    if (origin == null ||
        box is! RenderBox ||
        !box.hasSize ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _from = box.globalToLocal(origin.topLeft) & origin.size;
    _t.forward(from: 0);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) {
        final from = _from;
        final opening = from != null && !_t.isCompleted;
        // Always the same widgets, clipping or not: wrapping the child only
        // while it opens rebuilt it from scratch at both ends, and a rebuilt
        // session disconnects and connects again.
        return ClipPath(
          clipBehavior: opening ? Clip.antiAlias : Clip.none,
          clipper: opening
              ? _Opening(from: from, t: Tk.ease.transform(_t.value))
              : null,
          child: child,
        );
      },
    );
  }
}

class _Opening extends CustomClipper<Path> {
  const _Opening({required this.from, required this.t});

  final Rect from;
  final double t;

  @override
  Path getClip(Size size) {
    final rect = Rect.lerp(from, Offset.zero & size, t)!;
    final radius = lerpDouble(Tk.radiusLg, 0, t)!;
    return Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  }

  @override
  bool shouldReclip(_Opening old) => old.t != t || old.from != from;
}
