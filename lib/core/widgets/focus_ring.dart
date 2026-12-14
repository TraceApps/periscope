import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/tokens.dart';

/// Where the keyboard is, on every control: the web console's
/// `:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px }`.
///
/// Material's own focus is a faint tint (10% here), easy to lose on a
/// tablet with a keyboard. This draws one ring around whatever holds focus,
/// over everything (dialogs and sheets too), only while the keyboard is in
/// use: a touch or a click puts it away, as a browser's focus-visible does.
///
/// Left out: text fields (their own edge lights up, as on the web) and
/// anything as big as a work area (a session's picture, a terminal), where
/// a ring around the whole screen would say nothing.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});

  final Widget child;

  /// A focused area at least this share of the screen isn't a control.
  static const double workArea = 0.5;

  /// The ring's place for a control at [box] on a screen of [screen]:
  /// 2 px out from it, or null when it gets none.
  static Rect? ringFor(Rect box, Size screen, {required bool textField}) {
    if (textField || box.isEmpty || screen.isEmpty) return null;
    if (box.width * box.height >= workArea * screen.width * screen.height) {
      return null;
    }
    return box.inflate(_gap + _width / 2);
  }

  static const double _width = 2;
  static const double _gap = 2;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  final _key = GlobalKey();
  final _ring = ValueNotifier<Rect?>(null);
  bool _watching = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_mode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_changed);
    FocusManager.instance.removeHighlightModeListener(_mode);
    _ring.dispose();
    super.dispose();
  }

  void _mode(FocusHighlightMode _) => _changed();

  bool get _keyboard =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  void _changed() {
    if (!mounted) return;
    if (!_keyboard) {
      _ring.value = null;
      return;
    }
    _measure();
    // Follow the control while things scroll or move, a frame at a time,
    // for as long as the keyboard is in use.
    if (!_watching) {
      _watching = true;
      SchedulerBinding.instance.addPostFrameCallback(_follow);
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  void _follow(Duration _) {
    if (!mounted || !_keyboard) {
      _watching = false;
      if (mounted) _ring.value = null;
      return;
    }
    _measure();
    SchedulerBinding.instance.addPostFrameCallback(_follow);
  }

  void _measure() {
    final node = FocusManager.instance.primaryFocus;
    final here = _key.currentContext?.findRenderObject();
    final there = node?.context?.findRenderObject();
    if (node == null ||
        node is FocusScopeNode ||
        here is! RenderBox ||
        there is! RenderBox ||
        !here.attached ||
        !there.attached ||
        !there.hasSize) {
      _ring.value = null;
      return;
    }
    final topLeft = here.globalToLocal(there.localToGlobal(Offset.zero));
    final box = topLeft & there.size;
    final textField =
        node.context!.findAncestorWidgetOfExactType<EditableText>() != null;
    final ring = FocusRing.ringFor(box, here.size, textField: textField);
    if (ring != _ring.value) _ring.value = ring;
  }

  @override
  Widget build(BuildContext context) {
    final accent = PsColors.of(context).accent;
    return Stack(
      key: _key,
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _RingPainter(_ring, accent)),
          ),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.ring, this.color) : super(repaint: ring);

  final ValueNotifier<Rect?> ring;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = ring.value;
    if (r == null) return;
    // Rounded as the controls are, never past a pill.
    final radius = (Tk.radius + FocusRing._gap).clamp(0.0, r.shortestSide / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(radius)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = FocusRing._width,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.color != color || old.ring != ring;
}
