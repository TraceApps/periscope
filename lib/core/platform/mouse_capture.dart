import 'package:flutter/widgets.dart';

/// Whether a session has the mouse captured on a computer (Capture Mouse;
/// see remote_session_screen.dart). Set by the session, read by
/// [MouseCaptureShield].
final ValueNotifier<bool> mouseCaptured = ValueNotifier<bool>(false);

/// The whole window while the mouse is captured: it takes no clicks (the
/// hidden pointer still moves over it, so the title bar's Close or a dialog
/// could be pressed), and asks for no cursor of its own, so Flutter doesn't
/// put an arrow back over a pointer the system has locked (Wayland). The
/// clicks go to the computer through the raw input alone. Its shape never
/// changes, so nothing under it is rebuilt from scratch when it turns on.
class MouseCaptureShield extends StatelessWidget {
  const MouseCaptureShield({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: mouseCaptured,
    builder: (context, captured, child) => MouseRegion(
      cursor: captured ? SystemMouseCursors.none : MouseCursor.defer,
      child: IgnorePointer(ignoring: captured, child: child),
    ),
    child: child,
  );
}
