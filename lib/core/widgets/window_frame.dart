import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../l10n/l10n.dart';
import '../platform/picture_in_picture.dart';
import '../platform/full_screen.dart';
import '../theme/tokens.dart';

/// The height of [WindowFrame]'s bar.
const double windowBarHeight = 34;
const double _buttonWidth = 46;

/// Whether this platform gets [WindowFrame]: the desktops where the system's
/// own title bar is turned off (linux/runner/my_application.cc, and
/// [FullScreen.install] on Windows).
bool get hasWindowFrame => !kIsWeb && (Platform.isLinux || Platform.isWindows);

/// Periscope's own title bar, in place of the system's: see-through over the
/// app, with somewhere to drag the window by (double-click maximizes) and
/// minimize, maximize and close at the right, as Fathom has it.
///
/// The app below gets the bar's height as top padding, so its own bars and
/// buttons sit below the window's. In full screen the bar goes, and with it
/// the padding. The child stays at the same depth either way: rewrapping it
/// would rebuild the app, and every open session with it.
class WindowFrame extends StatelessWidget {
  const WindowFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!hasWindowFrame) return child;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        FullScreen.instance,
        PictureInPicture.instance,
      ]),
      builder: (context, _) {
        // The small picture-in-picture window has no title bar either.
        final fullScreen =
            FullScreen.instance.value || PictureInPicture.instance.value;
        final mq = MediaQuery.of(context);
        final top = fullScreen ? 0.0 : windowBarHeight;
        return Stack(
          children: <Widget>[
            MediaQuery(
              data: mq.copyWith(
                padding: mq.padding.copyWith(top: mq.padding.top + top),
                viewPadding: mq.viewPadding.copyWith(
                  top: mq.viewPadding.top + top,
                ),
              ),
              child: child,
            ),
            if (!fullScreen)
              const Positioned(top: 0, left: 0, right: 0, child: _WindowBar()),
          ],
        );
      },
    );
  }
}

class _WindowBar extends StatefulWidget {
  const _WindowBar();

  @override
  State<_WindowBar> createState() => _WindowBarState();
}

class _WindowBarState extends State<_WindowBar> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager
        .isMaximized()
        .then((m) {
          if (mounted) setState(() => _maximized = m);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  Future<void> _toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // The app's name in the middle, always, as a window's title is: one
    // place, wherever the sidebar is and however wide it's open. The whole
    // bar is a place to drag by; the name lets the drag through.
    return SizedBox(
      height: windowBarHeight,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: _toggleMaximize,
              child: const DragToMoveArea(child: SizedBox.expand()),
            ),
          ),
          Center(
            child: IgnorePointer(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'Periscope',
                    // Styled in full: the bar sits above the app's
                    // Material, so nothing is inherited.
                    style: Theme.of(context).textTheme.labelMedium!.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: PsColors.of(context).textSecondary,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _WindowButton(
                  icon: PsIcons.minus,
                  tooltip: l.windowMinimize,
                  onPressed: windowManager.minimize,
                ),
                _WindowButton(
                  icon: _maximized
                      ? PsIcons.cards
                      : PsIcons.square,
                  iconSize: _maximized ? 13 : 15,
                  tooltip: _maximized ? l.windowRestore : l.windowMaximize,
                  onPressed: _toggleMaximize,
                ),
                _WindowButton(
                  icon: PsIcons.x,
                  tooltip: l.windowClose,
                  danger: true,
                  onPressed: windowManager.close,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 17,
    this.danger = false,
  });

  final IconData icon;

  /// What the button does, for screen readers.
  final String tooltip;
  final Future<void> Function() onPressed;
  final double iconSize;

  /// Red on hover, as a close button is everywhere.
  final bool danger;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final red = widget.danger && _hover;
    // Labeled for screen readers rather than with a tooltip: the frame sits
    // above the app's Navigator, so there is no Overlay for one to show in
    // (and a tooltip there fails to build, taking the bar with it).
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () => widget.onPressed(),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Tk.quick,
            curve: Tk.ease,
            width: _buttonWidth,
            height: windowBarHeight,
            color: red
                ? const Color(0xFFE81123)
                : _hover
                ? c.textPrimary.withValues(alpha: 0.10)
                : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: red ? Colors.white : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
