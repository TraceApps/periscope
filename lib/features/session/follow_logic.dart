// Follow Remote Cursor and Follow Remote Window Focus: when a session shows
// another of the computer's monitors by itself. The agent says which screen
// its pointer and the window in use are on ("F c f"); this decides, the
// same as the browser viewer's follow-logic block (viewer.html), against
// the shared cases in design/follow-cases.json.

/// A change counts once it has stayed this long: no flapping at an edge.
const followSettleMs = 300;

/// A monitor picked by hand pauses following this long (or until the
/// pointer is moved here), so the person isn't fought.
const followPauseMs = 3000;

/// The screens in an "F c f" line (null for "-"), or null for another line.
({int? cursor, int? focus})? followParse(String line) {
  final parts = line.split(' ');
  if (parts.length != 3 || parts[0] != 'F') return null;
  int? screen(String s) => s == '-' ? null : int.tryParse(s);
  for (final s in parts.skip(1)) {
    if (s != '-' && int.tryParse(s) == null) return null;
  }
  return (cursor: screen(parts[1]), focus: screen(parts[2]));
}

/// The screens a view can show by itself: the monitors, and a virtual
/// display once there is one.
int followScreens(int monitors, {required bool virtual}) =>
    monitors + (virtual ? 1 : 0);

/// Whether the Follow rows are in the Monitors menu: from two screens
/// (switching to the virtual display is a choice too), the same count
/// following uses.
bool followRowsShown(int screens) => screens >= 2;

/// What a session is doing, for [FollowLogic.decide]: which kinds to
/// follow, the screen shown (-1 for All Monitors), how many screens there
/// are (the monitors and a virtual display) and whether this viewer
/// chooses what's shown (not while watching).
class FollowOptions {
  const FollowOptions({
    required this.cursor,
    required this.focus,
    required this.shown,
    required this.screens,
    required this.mayPick,
  });

  final bool cursor;
  final bool focus;
  final int shown;
  final int screens;
  final bool mayPick;
}

class _Kind {
  int? seen;
  int since = 0;
  // The last screen settled on and dealt with; unset when not followed,
  // so turning it on shows where it is.
  int? acted;
  bool actedSet = false;
}

class FollowLogic {
  final _cursor = _Kind();
  final _focus = _Kind();
  int _paused = 0;

  /// What the agent said ("F c f"), at [now] in ms.
  void report(int now, int? cursor, int? focus) {
    for (final (k, v) in <(_Kind, int?)>[(_cursor, cursor), (_focus, focus)]) {
      if (k.seen == v) continue;
      k
        ..seen = v
        ..since = now;
    }
  }

  /// A monitor picked by hand: following pauses.
  void picked(int now) => _paused = now + followPauseMs;

  /// The pointer moved here: the pause is over.
  void moved() => _paused = 0;

  /// The screen to show now, or null to stay.
  int? decide(int now, FollowOptions o) {
    int? to;
    var toSince = -1;
    for (final (k, on) in <(_Kind, bool)>[
      (_cursor, o.cursor),
      (_focus, o.focus),
    ]) {
      if (!on) {
        k.actedSet = false;
        continue;
      }
      final v = k.seen;
      if (v == null || now - k.since < followSettleMs) continue;
      if (k.actedSet && k.acted == v) continue;
      k
        ..acted = v
        ..actedSet = true;
      if (k.since >= toSince) {
        to = v;
        toSince = k.since;
      }
    }
    if (to == null ||
        o.shown < 0 ||
        o.screens < 2 ||
        !o.mayPick ||
        now < _paused ||
        to >= o.screens ||
        to == o.shown) {
      return null;
    }
    return to;
  }

  /// How long until a change waiting to settle counts (call [decide] then),
  /// or null when none is waiting.
  int? due(int now, FollowOptions o) {
    int? soonest;
    for (final (k, on) in <(_Kind, bool)>[
      (_cursor, o.cursor),
      (_focus, o.focus),
    ]) {
      final v = k.seen;
      if (!on || v == null || k.actedSet && k.acted == v) continue;
      final wait = (k.since + followSettleMs - now).clamp(0, followSettleMs);
      if (soonest == null || wait < soonest) soonest = wait;
    }
    return soonest;
  }
}
