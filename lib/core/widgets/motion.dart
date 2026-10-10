import 'package:flutter/material.dart';

import '../theme/tokens.dart';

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
        : Tk.move;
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
