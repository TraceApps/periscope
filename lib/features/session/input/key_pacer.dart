import 'dart:async';
import 'dart:collection';

/// Sends keyboard events one at a time, spaced out the way fingers space
/// them, instead of all at once.
///
/// KDE's krdp hands keys to KWin through xdg-desktop-portal, and the portal
/// handles every D-Bus call on its own worker thread. Two calls that arrive
/// together, a key's press and its release, can reach KWin in either order.
/// When the release wins, the key is left held and the desktop repeats it:
/// typing "Welcome" at the lock screen gave "eeeeeeee". A finger holds a
/// key for tens of milliseconds, which is why other clients never hit this.
///
/// So every event waits at least [spacing] after the one before, and a tap
/// holds its key down for [hold]. One queue for all keyboard events keeps
/// their order too: a latched Ctrl is released after the key it modifies,
/// never before.
class KeyPacer {
  KeyPacer({
    this.hold = const Duration(milliseconds: 45),
    this.spacing = const Duration(milliseconds: 15),
  });

  final Duration hold;
  final Duration spacing;

  final Queue<(void Function(), Duration)> _queue =
      Queue<(void Function(), Duration)>();
  Timer? _timer;

  /// Queues [event], to be followed by [after] (at least [spacing]) before
  /// the next one.
  void add(void Function() event, {Duration after = Duration.zero}) {
    _queue.add((event, after > spacing ? after : spacing));
    if (_timer == null) _next();
  }

  /// A key pressed, held, and released: [down] then [up], [hold] apart.
  void tap(void Function() down, void Function() up) {
    add(down, after: hold);
    add(up);
  }

  void _next() {
    if (_queue.isEmpty) {
      _timer = null;
      return;
    }
    final (event, after) = _queue.removeFirst();
    event();
    _timer = Timer(after, _next);
  }

  /// Drops anything still waiting; for a session that has ended.
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _queue.clear();
  }
}
