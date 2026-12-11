// Draw's input in a session: which pointer draws, a second finger turning
// the stroke into a pinch or a pan, and the keys (D and Esc). The browser
// viewer's does the same.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'draw_session.dart';

/// What a key does to Draw.
enum DrawKey { none, toggle, leave, closePicker }

/// D toggles Draw where keys don't reach the computer ([keysToComputer]
/// false: only watching); Esc closes the color picker while it's open
/// ([picking]), else leaves Draw. With Ctrl, Alt, Meta or Shift held,
/// neither. The browser viewer's keys do the same.
DrawKey drawKeyFor(
  LogicalKeyboardKey key, {
  required bool on,
  required bool offered,
  required bool keysToComputer,
  required bool modifiers,
  bool picking = false,
}) {
  if (modifiers) return DrawKey.none;
  if (key == LogicalKeyboardKey.escape && on) return picking ? DrawKey.closePicker : DrawKey.leave;
  if (key == LogicalKeyboardKey.keyD && offered && !keysToComputer) return DrawKey.toggle;
  return DrawKey.none;
}

/// The picture's pointer events while in Draw. [at] maps a position on the
/// picture to fractions of the shown picture (as pointer input maps it);
/// [pinch] zooms and moves the view as two fingers do.
class DrawInput {
  DrawInput(this.draw, {required this.at, required this.pinch});

  final DrawSession draw;
  final Offset Function(Offset local) at;
  final void Function(double scale, Offset focal, Offset focalDelta) pinch;

  /// Pointers that went down in Draw: Draw's to the end, even once it's
  /// left, so the computer never gets an up without its down.
  final Set<int> _owned = <int>{};

  /// Fingers down, where each is.
  final Map<int, Offset> _touches = <int, Offset>{};

  /// The pointer drawing now.
  int? _drawing;

  /// Whether [e] was Draw's (and so goes nowhere else).
  bool handle(PointerEvent e) {
    if (!draw.on && !_owned.contains(e.pointer)) return false;
    final touch = e.kind == PointerDeviceKind.touch;
    switch (e) {
      case PointerDownEvent():
        if (!draw.on) return true;
        _owned.add(e.pointer);
        if (touch) {
          _touches[e.pointer] = e.localPosition;
          if (_touches.length == 1) {
            _drawing = e.pointer;
            draw.begin(at(e.localPosition));
          } else {
            // A second finger: a pinch or a pan, not a stroke.
            draw.drop();
            _drawing = null;
          }
        } else if (e.kind != PointerDeviceKind.mouse || e.buttons == 0 || e.buttons & kPrimaryButton != 0) {
          // The main button, a pen or a stylus; right and middle do nothing.
          _drawing = e.pointer;
          draw.begin(at(e.localPosition));
        } else {
          draw.setPicking(false);
        }
      case PointerMoveEvent():
        if (touch && _touches.containsKey(e.pointer)) {
          if (_touches.length >= 2) {
            _pinch(e.pointer, e.localPosition);
          } else {
            _touches[e.pointer] = e.localPosition;
          }
        }
        if (e.pointer == _drawing) draw.move(at(e.localPosition));
      case PointerUpEvent():
        if (e.pointer == _drawing) {
          draw
            ..move(at(e.localPosition))
            ..end();
          _drawing = null;
        }
        _touches.remove(e.pointer);
        _owned.remove(e.pointer);
      case PointerCancelEvent():
        if (e.pointer == _drawing) {
          draw.end();
          _drawing = null;
        }
        _touches.remove(e.pointer);
        _owned.remove(e.pointer);
      default:
    }
    return true;
  }

  void _pinch(int pointer, Offset to) {
    final ids = _touches.keys.take(2).toList();
    if (!ids.contains(pointer)) {
      _touches[pointer] = to;
      return;
    }
    final a0 = _touches[ids[0]]!, b0 = _touches[ids[1]]!;
    _touches[pointer] = to;
    final a1 = _touches[ids[0]]!, b1 = _touches[ids[1]]!;
    final span0 = (a0 - b0).distance, span1 = (a1 - b1).distance;
    final c0 = (a0 + b0) / 2, c1 = (a1 + b1) / 2;
    pinch(span0 <= 0 ? 1 : span1 / span0, c1, c1 - c0);
  }
}
