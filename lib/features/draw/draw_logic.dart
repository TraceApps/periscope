// Draw: what every side works out the same way, once. Strokes are sent as
// they're drawn, about every 33 ms ("D" and JSON on the input channel),
// with points as whole numbers from 0 to 10000 across and down the shown
// picture; each person has a color of six; a laser's trail fades in under
// a second, and every other stroke 4 s after it ends unless Keep is on. The
// web console's draw.js, the browser viewer's <draw-logic> copy and the
// agent's src/stage/draw.rs do the same; all are held to
// design/draw-cases.json by their tests.
import 'dart:convert';
import 'dart:math' as math;

/// Points and widths are sent as fractions of the shown picture, times this.
const int drawScale = 10000;

/// How often a stroke being drawn is sent.
const int drawBatchMs = 33;

/// How long a laser's point stays (its trail).
const int laserTrailMs = 700;

/// How long a finished stroke stays before it fades, unless Keep is on.
const int fadeAfterMs = 4000;

/// How long it takes to fade.
const int fadeMs = 600;

/// The six colors, one per person: the design's people colors.
const List<String> drawPalette = <String>['#e2b451', '#5fb4ff', '#f06a7e', '#3dd9a4', '#c58bff', '#ff9a52'];

/// The tools, by the names sent.
enum DrawTool {
  laser,
  pen,
  highlighter,
  arrow,
  box;

  /// Its width, in 1/10000 of the shown picture's height.
  int get width => switch (this) {
    DrawTool.laser => 60,
    DrawTool.highlighter => 180,
    _ => 40,
  };

  /// An arrow or a box: its two ends, sent whole each time.
  bool get isShape => this == DrawTool.arrow || this == DrawTool.box;

  static DrawTool? byName(Object? name) {
    for (final t in DrawTool.values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// How see-through a highlighter is.
const double highlighterAlpha = 0.35;

/// An arrow's head: each side this many widths long, this far (radians)
/// off the line.
const double arrowHeadWidths = 5;
const double arrowHeadAngle = 0.5;

/// A fraction of the picture as sent: a whole number from 0 to 10000.
int quantize(double f) {
  if (!f.isFinite) return 0;
  return (f * drawScale).round().clamp(0, drawScale);
}

/// A person's own color, the same wherever they are: by their name.
String colorFor(String? name) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode((name ?? '').trim().toLowerCase())) {
    h ^= b;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return drawPalette[h % drawPalette.length];
}

/// A stroke being drawn here: points added as they come, sent in batches.
class StrokeOut {
  StrokeOut(this.id, this.tool, this.color, [int? width]) : width = width ?? tool.width;

  final int id;
  final DrawTool tool;
  final String color;
  final int width;
  final List<int> _queue = <int>[];
  List<int>? _first;
  List<int>? _last;
  bool _changed = false;
  bool ended = false;
  bool _endSent = false;

  /// A point, as fractions of the picture.
  void add(double x, double y) {
    final q = <int>[quantize(x), quantize(y)];
    final last = _last;
    final same = last != null && last[0] == q[0] && last[1] == q[1];
    if (tool.isShape) {
      _first ??= q;
      if (!same) {
        _last = q;
        _changed = true;
      }
      return;
    }
    if (same) return;
    _queue.addAll(q);
    _last = q;
  }

  /// Done (the button or finger is up).
  void end() => ended = true;

  /// What to send now: the points since the last time (an arrow or box:
  /// both its ends), with "e" once it's done; null when nothing's new.
  Map<String, Object?>? take() {
    if (_endSent) return null;
    List<int> p;
    if (tool.isShape) {
      final first = _first;
      if (first == null || (!_changed && !ended)) return null;
      p = <int>[...first, ...(_last ?? first)];
      _changed = false;
    } else {
      if (_queue.isEmpty && !ended) return null;
      p = List<int>.of(_queue);
      _queue.clear();
    }
    final msg = <String, Object?>{'s': id, 't': tool.name, 'c': color, 'w': width, 'p': p};
    if (ended) {
      msg['e'] = 1;
      _endSent = true;
    }
    return msg;
  }
}

/// Whether a stroke being drawn is due to be sent again.
bool batchDue(int lastAt, int now) => now - lastAt >= drawBatchMs;

/// A stroke on the board: [points] as (x, y in 0 to 10000, when in ms).
class Stroke {
  Stroke(this.from, this.id, this.tool, this.color, this.width);

  final String from;
  final int id;
  final DrawTool tool;
  final String color;
  final int width;
  List<(int, int, int)> points = <(int, int, int)>[];
  int? end;
}

/// The strokes shown: everyone's, in the order they began.
class DrawBoard {
  final List<Stroke> strokes = <Stroke>[];
  final Map<String, bool> keep = <String, bool>{};

  bool keeps(String from) => keep[from] ?? false;

  /// A "D" message from [from] (a viewer; 'me' for this side's own) at
  /// [now] (ms).
  void apply(Map<String, Object?> msg, String from, int now) {
    if (_truthy(msg['clear'])) {
      strokes.removeWhere((s) => s.from == from);
      return;
    }
    if (msg['undo'] != null) {
      final id = msg['undo'];
      strokes.removeWhere((s) => s.from == from && s.id == id);
      return;
    }
    final k = msg['keep'];
    if (k is bool || k == 0 || k == 1) {
      final on = _truthy(k);
      keep[from] = on;
      // Off: what was kept has its 4 s from now.
      if (!on) {
        for (final s in strokes) {
          if (s.from == from && s.end != null) s.end = now;
        }
      }
      return;
    }
    final id = msg['s'];
    final tool = DrawTool.byName(msg['t']);
    if (id is! int || tool == null) return;
    var s = strokes.where((x) => x.from == from && x.id == id).firstOrNull;
    if (s == null) {
      final w = msg['w'];
      s = Stroke(from, id, tool, _color(msg['c']), w is num && w.isFinite ? w.round().clamp(1, 1000) : tool.width);
      strokes.add(s);
    }
    if (s.end != null) return;
    final p = msg['p'];
    final pts = <(int, int, int)>[];
    if (p is List) {
      for (var i = 0; i + 1 < p.length; i += 2) {
        final x = p[i];
        final y = p[i + 1];
        if (x is num && y is num && x.isFinite && y.isFinite) {
          pts.add((x.round().clamp(0, drawScale), y.round().clamp(0, drawScale), now));
        }
      }
    }
    if (s.tool.isShape) {
      if (pts.isNotEmpty) s.points = <(int, int, int)>[pts.first, pts.last];
    } else {
      s.points.addAll(pts);
    }
    if (_truthy(msg['e'])) s.end = now;
  }

  /// Everything [from] drew goes (they left).
  void clearFrom(String from) => strokes.removeWhere((s) => s.from == from);

  /// How see-through a whole stroke is now, from 1 (as drawn) to 0 (gone):
  /// a laser's is its head's (each of its points: [pointAlpha]).
  double alpha(Stroke s, int now) {
    final end = s.end;
    if (s.tool == DrawTool.laser) {
      if (end == null) return 1;
      return math.max(0, 1 - (now - end) / laserTrailMs);
    }
    if (end == null || keeps(s.from)) return 1;
    final t = now - end;
    if (t < fadeAfterMs) return 1;
    return math.max(0, 1 - (t - fadeAfterMs) / fadeMs);
  }

  /// The strokes still to show at [now], dropping those gone (and a
  /// laser's points that have faded, all but its head).
  List<Stroke> prune(int now) {
    strokes.removeWhere((s) => alpha(s, now) <= 0);
    for (final s in strokes) {
      if (s.tool != DrawTool.laser) continue;
      var drop = 0;
      while (drop < s.points.length - 1 && pointAlpha(s, drop, now) <= 0) {
        drop++;
      }
      if (drop > 0) s.points.removeRange(0, drop);
    }
    return strokes;
  }

  /// When the board next changes by itself (ms), or null.
  int? nextChange(int now) {
    int? at;
    void take(int t) {
      if (at == null || t < at!) at = t;
    }

    for (final s in strokes) {
      if (s.tool == DrawTool.laser) {
        if (s.points.length > 1 || s.end != null) take(now);
      } else if (s.end != null && !keeps(s.from)) {
        take(math.max(now, s.end! + fadeAfterMs));
      }
    }
    return at;
  }
}

/// A laser point's: its trail fades in under a second; the last point (the
/// head) stays while the laser is held.
double pointAlpha(Stroke s, int index, int now) {
  final head = index == s.points.length - 1;
  if (head && s.end == null) return 1;
  final since = head ? math.max(s.points[index].$3, s.end ?? 0) : s.points[index].$3;
  return (1 - (now - since) / laserTrailMs).clamp(0.0, 1.0);
}

/// An arrow's two head lines, from its tip back ([x0], [y0] its tail; [w]
/// its width; all in one unit): (x, y, x, y) each.
List<(double, double, double, double)> arrowHead(double x0, double y0, double x1, double y1, double w) {
  final len = arrowHeadWidths * w;
  final a = math.atan2(y1 - y0, x1 - x0);
  (double, double, double, double) side(double d) => (x1, y1, x1 - len * math.cos(a + d), y1 - len * math.sin(a + d));
  return <(double, double, double, double)>[side(arrowHeadAngle), side(-arrowHeadAngle)];
}

bool _truthy(Object? v) => v == true || (v is num && v != 0);

String _color(Object? c) => c is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(c) ? c.toLowerCase() : drawPalette[0];
