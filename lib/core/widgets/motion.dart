import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Rises and fades in once, when first built. [index] staggers a list's
/// items so they arrive in reading order rather than all at once; items past
/// the first dozen arrive together, since nobody waits for the fortieth card.
///
/// Honors the system's reduce-motion setting by simply appearing.
class Entrance extends StatelessWidget {
  const Entrance({
    required this.child,
    this.index = 0,
    this.enabled = true,
    super.key,
  });

  final Widget child;
  final int index;

  /// False shows [child] as is, for items that appear after the screen has
  /// settled (scrolled into view, say), which should not make an entrance.
  final bool enabled;

  static const Duration _base = Duration(milliseconds: 320);
  static const Duration _step = Duration(milliseconds: 35);

  @override
  Widget build(BuildContext context) {
    if (!enabled || MediaQuery.disableAnimationsOf(context)) return child;
    final delay = _step * index.clamp(0, 12);
    final total = _base + delay;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 14),
          child: child,
        ),
      ),
    );
  }
}

/// Like [IndexedStack], keeping every child alive, but fading between them:
/// the outgoing one fades out as the incoming one fades in. Hidden children
/// take no pointer, focus, semantics or tickers.
class FadeIndexedStack extends StatelessWidget {
  const FadeIndexedStack({
    required this.index,
    required this.children,
    super.key,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.medium;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        for (var i = 0; i < children.length; i++)
          _Layer(
            key: ValueKey<int>(i),
            shown: i == index,
            duration: duration,
            child: children[i],
          ),
      ],
    );
  }
}

class _Layer extends StatelessWidget {
  const _Layer({
    required this.shown,
    required this.duration,
    required this.child,
    super.key,
  });

  final bool shown;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeFocus(
        excluding: !shown,
        child: ExcludeSemantics(
          excluding: !shown,
          // The fade sits outside TickerMode: inside, hiding a layer muted the
          // very animation that fades it out, so it stayed fully opaque on
          // top of the one being shown (Settings covering Hosts, say).
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: duration,
            curve: Tk.ease,
            child: TickerMode(enabled: shown, child: child),
          ),
        ),
      ),
    );
  }
}
