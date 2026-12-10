import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Every dialog arrives rather than appears, and leaves quickly, as the web
/// console's and the browser viewer's: in over Tk.move on Tk.ease, up 12
/// and from 98% as it fades in, its scrim fading with it; out over
/// Tk.quick on Tk.exit, a fade where it stands. At once with motion turned
/// down. (Flutter's own is a 150 ms fade both ways.)
Widget psDialogTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  final going = animation.status == AnimationStatus.reverse;
  final t = going
      ? Tk.exitReverse.transform(animation.value)
      : Tk.ease.transform(animation.value);
  return Opacity(
    opacity: t,
    child: going
        ? child
        : Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: Transform.scale(scale: 0.98 + 0.02 * t, child: child),
          ),
  );
}

/// [showDialog] on Periscope's motion ([psDialogTransition]).
Future<T?> showPsDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  bool useRootNavigator = true,
  bool useSafeArea = true,
  RouteSettings? routeSettings,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final still = MediaQuery.disableAnimationsOf(context);
  return navigator.push<T>(
    PsDialogRoute<T>(
      context: context,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierColor:
          barrierColor ??
          Theme.of(context).dialogTheme.barrierColor ??
          Colors.black54,
      barrierDismissible: barrierDismissible,
      settings: routeSettings,
      useSafeArea: useSafeArea,
      still: still,
    ),
  );
}

/// A [DialogRoute] on Periscope's motion.
class PsDialogRoute<T> extends DialogRoute<T> {
  PsDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierColor,
    super.barrierDismissible,
    super.settings,
    super.useSafeArea,
    this.still = false,
  });

  /// Motion turned down: it comes and goes at once.
  final bool still;

  @override
  Duration get transitionDuration => still ? Duration.zero : Tk.move;

  @override
  Duration get reverseTransitionDuration => still ? Duration.zero : Tk.quick;

  // The scrim fades on the same curve as the dialog.
  @override
  Curve get barrierCurve => Tk.ease;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AnimatedBuilder(
    animation: animation,
    builder: (context, child) =>
        psDialogTransition(context, animation, secondaryAnimation, child!),
    child: child,
  );
}

/// A bottom sheet's motion, as the web console's and the viewer's phone
/// sheets: up over Tk.move on Tk.ease, back down over Tk.quick on Tk.exit;
/// at once with motion turned down. For showModalBottomSheet's
/// sheetAnimationStyle.
AnimationStyle psSheetStyle(BuildContext context) {
  final still = MediaQuery.disableAnimationsOf(context);
  return AnimationStyle(
    duration: still ? Duration.zero : Tk.move,
    reverseDuration: still ? Duration.zero : Tk.quick,
    curve: Tk.ease,
    reverseCurve: Tk.exitReverse,
  );
}
