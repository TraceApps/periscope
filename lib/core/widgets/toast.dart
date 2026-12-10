import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ps_icons.g.dart';
import '../theme/tokens.dart';

/// How far from the window's left edge a message starts on a wide window:
/// past the sidebar, which the app's shell sets as it lays out. 0 on a
/// phone, where a message goes across the bottom.
final ValueNotifier<double> toastStart = ValueNotifier<double>(0);

/// The widest a message gets on a wide window, as the web console's.
const double toastMaxWidth = 440;

/// How long a message stays: a little longer for one that went wrong.
const Duration toastDuration = Duration(seconds: 4);
const Duration toastErrorDuration = Duration(seconds: 6);

/// The window width from which messages sit bottom left at most
/// [toastMaxWidth] wide, rather than across the bottom.
const double _wide = 600;

/// A short message that comes and goes, as the web console's toast():
/// bottom left beside the sidebar on a wide window (at most 440 wide),
/// across the bottom on a phone, with an X to dismiss it. [error]: one that
/// went wrong, marked with the warning icon and a red edge, and kept for
/// 6 seconds instead of 4. Replaces the one showing.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showToast(
  BuildContext context,
  String message, {
  bool error = false,
  SnackBarAction? action,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  messenger.hideCurrentSnackBar();
  return messenger.showPsSnackBar(
    toastBar(
      context,
      message,
      error: error,
      action: action,
      duration: duration,
    ),
  );
}

/// The [SnackBar] [showToast] shows, for a caller that shows it itself.
/// [leading]: in place of the warning icon (a spinner while it works).
SnackBar toastBar(
  BuildContext context,
  String message, {
  bool error = false,
  SnackBarAction? action,
  Duration? duration,
  Widget? leading,
}) {
  final c = PsColors.of(context);
  final width = MediaQuery.sizeOf(context).width;
  final EdgeInsets margin;
  if (width >= _wide) {
    final left = toastStart.value + Tk.s4;
    margin = EdgeInsets.fromLTRB(
      left,
      0,
      math.max(Tk.s4, width - left - toastMaxWidth),
      Tk.s4,
    );
  } else {
    margin = const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s4);
  }
  return SnackBar(
    content: Row(
      children: <Widget>[
        if (leading != null || error) ...<Widget>[
          leading ?? Icon(PsIcons.warningCircle, size: 18, color: c.danger),
          const SizedBox(width: 10),
        ],
        Expanded(child: Text(message)),
      ],
    ),
    action: action,
    margin: margin,
    duration: duration ?? (error ? toastErrorDuration : toastDuration),
    shape: error
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Tk.radius),
            side: BorderSide(
              color: Color.lerp(c.danger, c.borderStrong, 0.45) ?? c.danger,
            ),
          )
        : null,
  );
}

/// [showToast] from a messenger held across an await, as most callers
/// keep one: `messenger.toast(l.saved)`, `messenger.toast(why, error: true)`.
extension Toasts on ScaffoldMessengerState {
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> toast(
    String message, {
    bool error = false,
    SnackBarAction? action,
    Duration? duration,
    Widget? leading,
  }) {
    hideCurrentSnackBar();
    return showPsSnackBar(
      toastBar(
        context,
        message,
        error: error,
        action: action,
        duration: duration,
        leading: leading,
      ),
    );
  }

  /// [showSnackBar] that keeps still with motion turned down (Reduce
  /// Motion, or the system's), as the web console's toast: a snackbar
  /// otherwise plays its rise and fade regardless.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showPsSnackBar(
    SnackBar bar,
  ) => showSnackBar(
    bar,
    snackBarAnimationStyle: MediaQuery.maybeDisableAnimationsOf(context) == true
        ? AnimationStyle.noAnimation
        : null,
  );
}
