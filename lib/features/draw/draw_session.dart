// Draw in a session, this side's: the mode, the tool and color, the stroke
// being drawn (sent about every 33 ms), Undo, Clear and Keep, and the board
// drawn over the picture. The rules themselves are draw_logic.dart's, the
// same as the browser viewer's and the agent's.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'draw_logic.dart';

/// How long this side's copy of a finished stroke stays when the computer
/// puts strokes in its picture too: by then the picture shows it.
const Duration drawInPictureHandoff = Duration(milliseconds: 400);

/// Draw for one session. [send] takes each "D" message's JSON for the
/// computer; [clock] is the time in milliseconds (a test's own).
class DrawSession extends ChangeNotifier {
  DrawSession({required this.send, int Function()? clock}) : _clock = clock ?? _wallClock;

  final void Function(String json) send;
  final int Function() _clock;

  static int _wallClock() => DateTime.now().millisecondsSinceEpoch;

  int get now => _clock();

  /// The computer shows strokes (its About's draws): Draw is offered.
  bool offered = false;

  /// The strokes are in the computer's picture too (About.draws_in_picture):
  /// this side's own go once each ends, and nobody else's are drawn.
  bool inPicture = false;

  /// In Draw: the pointer, touch and wheel draw instead of reaching the
  /// computer.
  bool on = false;

  /// The tool, Laser each time a session starts, the last one kept while it
  /// lasts.
  DrawTool tool = DrawTool.laser;

  /// This person's color, one of [drawPalette].
  String color = drawPalette.first;

  /// Strokes stay until it's off (theirs only).
  bool keep = false;

  /// The color picker is open over the swatch.
  bool picking = false;

  /// Everyone's strokes as shown here ('me' for this side's own).
  final DrawBoard board = DrawBoard();

  /// This side's own strokes no longer drawn here (the picture has them),
  /// though still there to Undo until they fade.
  final Set<int> hidden = <int>{};

  /// Counts up when what's drawn changes (the layer repaints).
  final ValueNotifier<int> strokes = ValueNotifier<int>(0);

  StrokeOut? _stroke;
  bool _strokeSent = false;
  Timer? _batch;
  int _nextId = 1;
  final Map<int, Timer> _handoffs = <int, Timer>{};

  /// A stroke is being drawn.
  bool get drawing => _stroke != null;

  /// What the computer said it can do, on every About (a reconnect's too):
  /// Keep, when on, is said again.
  void about({required bool draws, required bool inPicture}) {
    offered = draws;
    this.inPicture = inPicture;
    if (!draws && on) setOn(false);
    if (draws && keep) _send(<String, Object?>{'keep': true});
    if (inPicture) board.strokes.removeWhere((s) => s.from != 'me');
    notifyListeners();
    _changed();
  }

  void setOn(bool value) {
    if (on == value || (value && !offered)) return;
    if (!value) end();
    on = value;
    picking = false;
    notifyListeners();
  }

  void toggle() => setOn(!on);

  void setTool(DrawTool t) {
    tool = t;
    picking = false;
    notifyListeners();
  }

  void setColor(String c) {
    color = c;
    picking = false;
    notifyListeners();
  }

  void setPicking(bool open) {
    if (picking == open) return;
    picking = open;
    notifyListeners();
  }

  /// A stroke begins at [at] (fractions of the shown picture).
  void begin(Offset at) {
    if (!on) return;
    end();
    picking = false;
    final s = StrokeOut(_nextId++, tool, color);
    _stroke = s;
    _strokeSent = false;
    _point(s, at);
    _batch = Timer.periodic(const Duration(milliseconds: drawBatchMs), (_) => _flush());
    notifyListeners();
  }

  /// The stroke goes on to [at].
  void move(Offset at) {
    final s = _stroke;
    if (s == null) return;
    _point(s, at);
  }

  /// The stroke being drawn is done: what's left goes at once.
  void end() {
    final s = _stroke;
    if (s == null) return;
    _batch?.cancel();
    _batch = null;
    s.end();
    _flush();
    _stroke = null;
    board.apply(_local(s, const <int>[], ended: true), 'me', now);
    if (inPicture) {
      _handoffs[s.id] = Timer(drawInPictureHandoff, () {
        _handoffs.remove(s.id);
        hidden.add(s.id);
        _changed();
      });
    }
    _changed();
  }

  /// The stroke being drawn is dropped (a second finger came: it's a pinch
  /// or a pan), taken back there if any of it was sent.
  void drop() {
    final s = _stroke;
    if (s == null) return;
    _batch?.cancel();
    _batch = null;
    _stroke = null;
    if (_strokeSent) _send(<String, Object?>{'undo': s.id});
    board.apply(<String, Object?>{'undo': s.id}, 'me', now);
    _changed();
  }

  /// This side's newest stroke still on the board, or null.
  int? get newest {
    board.prune(now);
    return board.strokes.where((s) => s.from == 'me').lastOrNull?.id;
  }

  void undo() {
    final id = newest;
    if (id == null) return;
    _sendAndApply(<String, Object?>{'undo': id});
  }

  void clear() {
    end();
    _sendAndApply(<String, Object?>{'clear': 1});
  }

  void setKeep(bool value) {
    keep = value;
    _sendAndApply(<String, Object?>{'keep': value});
    notifyListeners();
  }

  /// Another viewer's drawing (the agent's "D" with "from" and "name"):
  /// drawn here only when the picture doesn't have it already.
  void remote(String json) {
    if (inPicture) return;
    final Object? msg;
    try {
      msg = jsonDecode(json);
    } on FormatException {
      return;
    }
    if (msg is! Map) return;
    final from = msg['from'];
    if (from is! String || from.isEmpty) return;
    board.apply(msg.cast<String, Object?>(), 'r:$from', now);
    _changed();
  }

  /// The connection dropped: nothing drawn is left here (the computer's
  /// own goes with this viewer). Keep stays, to be said again.
  void reset() {
    _batch?.cancel();
    _batch = null;
    _stroke = null;
    for (final t in _handoffs.values) {
      t.cancel();
    }
    _handoffs.clear();
    hidden.clear();
    board.strokes.clear();
    board.keep.removeWhere((k, _) => k != 'me');
    _changed();
  }

  void _point(StrokeOut s, Offset at) {
    s.add(at.dx, at.dy);
    // Drawn here at once, not with the next batch.
    final q = <int>[quantize(at.dx), quantize(at.dy)];
    final shown = board.strokes.where((x) => x.from == 'me' && x.id == s.id).firstOrNull;
    final List<int> p;
    if (s.tool.isShape) {
      final first = shown == null || shown.points.isEmpty ? q : <int>[shown.points.first.$1, shown.points.first.$2];
      p = <int>[...first, ...q];
    } else {
      final last = shown?.points.lastOrNull;
      if (last != null && last.$1 == q[0] && last.$2 == q[1]) return;
      p = q;
    }
    board.apply(_local(s, p), 'me', now);
    _changed();
  }

  Map<String, Object?> _local(StrokeOut s, List<int> p, {bool ended = false}) => <String, Object?>{
    's': s.id,
    't': s.tool.name,
    'c': s.color,
    'w': s.width,
    'p': p,
    if (ended) 'e': 1,
  };

  void _flush() {
    final m = _stroke?.take();
    if (m == null) return;
    _strokeSent = true;
    _send(m);
  }

  void _sendAndApply(Map<String, Object?> msg) {
    _send(msg);
    board.apply(msg, 'me', now);
    _changed();
  }

  void _send(Map<String, Object?> msg) {
    try {
      send(jsonEncode(msg));
    } catch (_) {
      // The session's over.
    }
  }

  void _changed() {
    hidden.removeWhere((id) => !board.strokes.any((s) => s.from == 'me' && s.id == id));
    strokes.value++;
  }

  @override
  void dispose() {
    _batch?.cancel();
    for (final t in _handoffs.values) {
      t.cancel();
    }
    strokes.dispose();
    super.dispose();
  }
}
