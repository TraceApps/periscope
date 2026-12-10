import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Working, how far unknown: the web console's and the browser viewer's
/// .loadbar, the same everywhere. A thin track with a bar 40% of its width
/// sliding across it from off its left edge to off its right every 1.1 s
/// (CSS ease-in-out); with motion turned down, the whole track lit at half
/// strength, still.
class PsLoadingBar extends StatefulWidget {
  const PsLoadingBar({this.height = 2, this.color, super.key});

  final double height;
  final Color? color;

  /// One pass, as the web's `loadbar 1.1s ease-in-out infinite`.
  static const Duration pass = Duration(milliseconds: 1100);

  /// CSS's ease-in-out.
  static const Curve curve = Cubic(0.42, 0, 0.58, 1);

  @override
  State<PsLoadingBar> createState() => _PsLoadingBarState();
}

class _PsLoadingBarState extends State<PsLoadingBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pass = AnimationController(
    vsync: this,
    duration: PsLoadingBar.pass,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pass.stop();
    } else if (!_pass.isAnimating) {
      _pass.repeat();
    }
  }

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final color = widget.color ?? c.accent;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: ClipRect(
          child: ColoredBox(
            color: c.surfaceHigh,
            child: still
                ? ColoredBox(color: color.withValues(alpha: 0.5))
                : AnimatedBuilder(
                    animation: _pass,
                    builder: (context, _) => LayoutBuilder(
                      builder: (context, box) {
                        final w = box.maxWidth * 0.4;
                        // translateX(-100%) to translateX(250%) of its own
                        // width: in from off the left, out past the right.
                        final x =
                            w *
                            (-1 +
                                3.5 *
                                    PsLoadingBar.curve.transform(_pass.value));
                        return Stack(
                          children: <Widget>[
                            Positioned(
                              left: x,
                              top: 0,
                              bottom: 0,
                              width: w,
                              child: ColoredBox(color: color),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
