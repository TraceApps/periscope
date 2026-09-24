import 'dart:async';
import 'dart:ui';

/// How one finger drives the remote pointer.
enum TouchMode {
  /// The finger is the pointer: tap where you want to click.
  direct,

  /// The screen is a laptop trackpad: drag to move a cursor, tap to click
  /// where it is. Slower, but precise on a phone-sized view of a desktop.
  trackpad,
}

/// What the gestures mean, delivered to whoever owns the session.
///
/// Positions are in local widget coordinates; turning them into remote
/// pixels is the viewport's job, not the interpreter's.
abstract interface class TouchActions {
  /// Direct mode: put the pointer here.
  void pointerAt(Offset local);

  /// Trackpad mode: move the cursor by this much.
  void pointerBy(Offset delta);

  void press(int button);
  void release(int button);

  /// A full click. [at] is where, in direct mode; null means where the
  /// pointer already is.
  void click(int button, {Offset? at});

  /// Two fingers moving together without pinching.
  void twoFingerDrag(Offset delta);

  /// Two fingers pinching. [scale] is relative to the previous call.
  void pinch(double scale, Offset focal, Offset focalDelta);

  /// A long press has been recognized; the user should feel it.
  void longPressArmed();

  void threeFingerTap();
}

/// Turns raw touch pointers into remote mouse actions.
///
/// Gestures, in both modes:
/// * tap: left click (a quick second tap near the first is snapped onto it so
///   the remote sees a double-click rather than two nearby clicks)
/// * long press, then lift: right click
/// * two-finger tap: right click
/// * two-finger drag: scroll (or pan, when the owner decides so)
/// * pinch: zoom
/// * three-finger tap: toggle the keyboard
///
/// Differences:
/// * direct: one-finger drag is a left-button drag; long press then slide
///   moves the pointer without a button, for hover
/// * trackpad: one-finger drag moves the cursor; tap then press and drag, or
///   long press then slide, is a left-button drag
class TouchInterpreter {
  TouchInterpreter(this.actions, {this.mode = TouchMode.direct});

  final TouchActions actions;
  TouchMode mode;

  static const double tapSlop = 12;
  static const Duration longPressDelay = Duration(milliseconds: 450);
  static const Duration multiTapWindow = Duration(milliseconds: 300);
  static const Duration doubleTapWindow = Duration(milliseconds: 350);
  static const double doubleTapSnap = 28;
  static const Duration dragDelay = Duration(milliseconds: 100);

  /// How far into a scroll the fingers' spread must have changed, relative
  /// to where it started, for the gesture to be taken as a pinch after all.
  static const double latePinchSpread = 0.3;

  final Map<int, _Touch> _touches = <int, _Touch>{};
  _Phase _phase = _Phase.idle;
  Timer? _longPress;
  bool _leftHeld = false;

  DateTime? _lastTapAt;
  Offset? _lastTapPos;
  bool _afterTap = false;

  DateTime _multiStart = DateTime.fromMillisecondsSinceEpoch(0);
  int _maxFingers = 0;
  Offset _lastCentroid = Offset.zero;
  double _lastSpan = 0;
  Offset _startCentroid = Offset.zero;
  double _startSpan = 0;

  /// Injected so tests can control time.
  DateTime Function() now = DateTime.now;

  void down(int pointer, Offset position) {
    _touches[pointer] = _Touch(position, now());
    _maxFingers = _touches.length > _maxFingers ? _touches.length : _maxFingers;

    if (_touches.length == 1) {
      _maxFingers = 1;
      _phase = _Phase.pending;
      final lastAt = _lastTapAt;
      _afterTap = lastAt != null && now().difference(lastAt) < doubleTapWindow;
      _longPress = Timer(longPressDelay, _onLongPress);
      return;
    }

    // Another finger joined.
    _cancelLongPress();
    switch (_phase) {
      case _Phase.pending:
        _phase = _Phase.multi;
        _multiStart = now();
      case _Phase.dragging when !_leftHeld:
        // Only a trackpad cursor move so far, and fingers seldom land
        // together, so this is most likely the start of a pinch or scroll.
        _phase = _Phase.multi;
        _multiStart = now();
      case _Phase.multi:
        break;
      case _Phase.dragging:
      case _Phase.armed:
      case _Phase.armedDrag:
      case _Phase.scrolling:
      case _Phase.pinching:
        // A finger landing mid-gesture should not turn it into another one.
        _releaseLeft();
        _phase = _Phase.ignoring;
      case _Phase.idle:
      case _Phase.ignoring:
        break;
    }
    _startCentroid = _lastCentroid = _centroid();
    _startSpan = _lastSpan = _span();
  }

  void move(int pointer, Offset position) {
    final touch = _touches[pointer];
    if (touch == null) return;
    final previous = touch.last;
    touch.last = position;
    touch.moved = touch.moved || (position - touch.start).distance > tapSlop;

    switch (_phase) {
      case _Phase.pending:
        if (!touch.moved) return;
        _cancelLongPress();
        // A direct drag presses the button, which cannot be taken back, so
        // give a second finger a moment to arrive and make this a pinch.
        if (mode == TouchMode.direct &&
            now().difference(touch.at) < dragDelay) {
          return;
        }
        _phase = _Phase.dragging;
        if (mode == TouchMode.direct) {
          actions.pointerAt(touch.start);
          _pressLeft();
          actions.pointerAt(position);
        } else {
          if (_afterTap) _pressLeft();
          actions.pointerBy(position - touch.start);
        }
      case _Phase.dragging:
        if (mode == TouchMode.direct) {
          actions.pointerAt(position);
        } else {
          actions.pointerBy(position - previous);
        }
      case _Phase.armed:
        if (!touch.moved) return;
        _phase = _Phase.armedDrag;
        if (mode == TouchMode.direct) {
          actions.pointerAt(position);
        } else {
          _pressLeft();
          actions.pointerBy(position - touch.start);
        }
      case _Phase.armedDrag:
        if (mode == TouchMode.direct) {
          actions.pointerAt(position);
        } else {
          actions.pointerBy(position - previous);
        }
      case _Phase.multi:
        _multiMove(undecided: true);
      case _Phase.scrolling:
        _multiMove(undecided: false);
      case _Phase.pinching:
        _multiMove(undecided: false);
      case _Phase.idle:
      case _Phase.ignoring:
        break;
    }
  }

  void _multiMove({required bool undecided}) {
    if (_touches.length < 2) return;
    final centroid = _centroid();
    final span = _span();
    final spreadPixels = (span - _startSpan).abs();
    if (undecided) {
      if (_maxFingers >= 3) return;
      final travel = (centroid - _startCentroid).distance;
      if (spreadPixels <= tapSlop && travel <= tapSlop) return;
      // Whichever the fingers are doing more of. Deciding on whichever
      // crossed a threshold first made most pinches scrolls: the midpoint of
      // two pinching fingers drifts a few pixels long before their spread
      // changes by any fixed fraction.
      _phase = spreadPixels >= travel * 0.5
          ? _Phase.pinching
          : _Phase.scrolling;
      // Deliver the movement that decided it, so nothing is lost to the
      // threshold.
      _lastCentroid = _startCentroid;
      _lastSpan = _startSpan;
    } else if (_phase == _Phase.scrolling &&
        _startSpan > 0 &&
        (span / _startSpan - 1).abs() > latePinchSpread &&
        spreadPixels > tapSlop * 3) {
      // Began as a scroll, but the fingers have since clearly spread or
      // closed: a pinch that started with a slide. The spread since the last
      // scroll step is delivered as the first zoom.
      _phase = _Phase.pinching;
    }
    if (_phase == _Phase.pinching) {
      final scale = _lastSpan <= 0 ? 1.0 : span / _lastSpan;
      actions.pinch(scale, centroid, centroid - _lastCentroid);
    } else {
      actions.twoFingerDrag(centroid - _lastCentroid);
    }
    _lastCentroid = centroid;
    _lastSpan = span;
  }

  void up(int pointer) => _lift(pointer, canceled: false);

  void cancel(int pointer) => _lift(pointer, canceled: true);

  void _lift(int pointer, {required bool canceled}) {
    final touch = _touches.remove(pointer);
    if (touch == null) return;

    if (canceled) {
      _cancelLongPress();
      _releaseLeft();
      _phase = _touches.isEmpty ? _Phase.idle : _Phase.ignoring;
      return;
    }

    switch (_phase) {
      case _Phase.pending:
        _cancelLongPress();
        if (!touch.moved) {
          _tap(touch.start);
        } else if (mode == TouchMode.direct) {
          // A flick too quick to have started a drag still was one.
          actions.pointerAt(touch.start);
          actions.press(0);
          actions.pointerAt(touch.last);
          actions.release(0);
        }
      case _Phase.dragging:
      case _Phase.armedDrag:
        _releaseLeft();
      case _Phase.armed:
        if (mode == TouchMode.direct) {
          actions.click(2, at: touch.start);
        } else {
          actions.click(2);
        }
      case _Phase.multi:
        if (_touches.isEmpty) {
          final quick = now().difference(_multiStart) < multiTapWindow * 2;
          if (quick && _maxFingers == 2) {
            if (mode == TouchMode.direct) {
              actions.click(2, at: _startCentroid);
            } else {
              actions.click(2);
            }
          } else if (quick && _maxFingers == 3) {
            actions.threeFingerTap();
          }
        } else {
          // Wait for the rest; a two-finger tap is judged when all are up.
          return;
        }
      case _Phase.scrolling:
      case _Phase.pinching:
        if (_touches.isNotEmpty) {
          // Lifting one of two fingers ends the gesture; the last finger
          // must not suddenly start dragging the pointer.
          _phase = _Phase.ignoring;
          return;
        }
      case _Phase.idle:
      case _Phase.ignoring:
        break;
    }
    if (_touches.isEmpty) _phase = _Phase.idle;
  }

  void _tap(Offset at) {
    final t = now();
    final lastAt = _lastTapAt;
    final lastPos = _lastTapPos;
    var target = at;
    final isSecond =
        lastAt != null &&
        lastPos != null &&
        t.difference(lastAt) < doubleTapWindow &&
        (at - lastPos).distance < doubleTapSnap;
    if (isSecond && mode == TouchMode.direct) target = lastPos;

    if (mode == TouchMode.direct) {
      actions.click(0, at: target);
    } else {
      actions.click(0);
    }
    // A third tap should not snap onto the second; a double-click is two.
    _lastTapAt = isSecond ? null : t;
    _lastTapPos = isSecond ? null : target;
  }

  void _onLongPress() {
    _longPress = null;
    if (_phase != _Phase.pending) return;
    _phase = _Phase.armed;
    actions.longPressArmed();
  }

  void _pressLeft() {
    if (_leftHeld) return;
    _leftHeld = true;
    actions.press(0);
  }

  void _releaseLeft() {
    if (!_leftHeld) return;
    _leftHeld = false;
    actions.release(0);
  }

  void _cancelLongPress() {
    _longPress?.cancel();
    _longPress = null;
  }

  Offset _centroid() {
    if (_touches.isEmpty) return Offset.zero;
    var sum = Offset.zero;
    for (final t in _touches.values) {
      sum += t.last;
    }
    return sum / _touches.length.toDouble();
  }

  double _span() {
    if (_touches.length < 2) return 0;
    final c = _centroid();
    var total = 0.0;
    for (final t in _touches.values) {
      total += (t.last - c).distance;
    }
    return total / _touches.length;
  }

  void dispose() {
    _cancelLongPress();
  }
}

enum _Phase {
  idle,
  pending,
  dragging,
  armed,
  armedDrag,
  multi,
  scrolling,
  pinching,
  ignoring,
}

class _Touch {
  _Touch(this.start, this.at) : last = start;

  final Offset start;
  final DateTime at;
  Offset last;
  bool moved = false;
}
