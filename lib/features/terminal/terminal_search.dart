import 'package:flutter/widgets.dart';
import 'package:xterm/xterm.dart';

/// One place [query] was found: from ([startX], [startY]) up to, not
/// including, ([endX], [endY]), in buffer cells. A match can run over a
/// wrapped line, so the two rows may differ.
class TerminalMatch {
  const TerminalMatch(this.startX, this.startY, this.endX, this.endY);

  final int startX;
  final int startY;
  final int endX;
  final int endY;

  @override
  bool operator ==(Object other) =>
      other is TerminalMatch &&
      other.startX == startX &&
      other.startY == startY &&
      other.endX == endX &&
      other.endY == endY;

  @override
  int get hashCode => Object.hash(startX, startY, endX, endY);

  @override
  String toString() => 'TerminalMatch($startX,$startY → $endX,$endY)';
}

/// Every place [query] appears in [buffer], scrollback included, oldest
/// first. Lines the terminal wrapped are searched as the one line they were
/// written as, and each character maps back to the cell it's drawn in, so a
/// wide character (a CJK one, an emoji) counts as the one character it is.
/// Matches don't overlap. Letter case is ignored unless [matchCase].
List<TerminalMatch> findInTerminal(
  Buffer buffer,
  String query, {
  bool matchCase = false,
}) {
  if (query.isEmpty) return const <TerminalMatch>[];
  final needle = matchCase ? query : query.toLowerCase();
  final matches = <TerminalMatch>[];
  final lines = buffer.lines;
  var y = 0;
  while (y < lines.length) {
    // One written line: this row and the rows wrapped on from it.
    final text = StringBuffer();
    // The cell of each character in [text], as row << 16 | column (rows
    // and columns stay well under 65536 in a terminal).
    final cells = <int>[];
    var row = y;
    do {
      final line = lines[row];
      final width = line.length;
      for (var x = 0; x < width; x++) {
        final code = line.getCodePoint(x);
        if (code == 0) {
          // The second half of a wide character, or an untouched cell,
          // which reads as a space.
          if (x > 0 && line.getWidth(x - 1) == 2) continue;
          text.write(' ');
          cells.add(row << 16 | x);
          continue;
        }
        var char = String.fromCharCode(code);
        if (!matchCase) char = char.toLowerCase();
        text.write(char);
        // A character that lowercases to more than one unit maps each to
        // the same cell.
        for (var i = 0; i < char.length; i++) {
          cells.add(row << 16 | x);
        }
      }
      row++;
    } while (row < lines.length && lines[row].isWrapped);

    final haystack = text.toString();
    var from = 0;
    while (true) {
      final at = haystack.indexOf(needle, from);
      if (at < 0) break;
      final first = cells[at];
      final last = cells[at + needle.length - 1];
      final lastRow = last >> 16;
      final lastX = last & 0xFFFF;
      // The end is exclusive: just past the last character's cell (both
      // halves of a wide one).
      final lastWidth = lines[lastRow].getWidth(lastX).clamp(1, 2);
      matches.add(
        TerminalMatch(first & 0xFFFF, first >> 16, lastX + lastWidth, lastRow),
      );
      from = at + needle.length;
    }
    y = row;
  }
  return matches;
}

/// Find in a terminal's text, scrollback included: the matches, which one is
/// current, and their highlights on screen.
///
/// Starts at the newest match, since what is being looked for is usually
/// recent, and moves to [older] and [newer] ones, wrapping at either end.
/// Output arriving while it is open is searched too ([refresh]), and the
/// current match stays the one it was.
class TerminalSearch extends ChangeNotifier {
  TerminalSearch({required this.terminal, required this.controller});

  final Terminal terminal;
  final TerminalController controller;

  /// At most this many matches are highlighted, those nearest the current
  /// one: every highlight is looked at on every frame drawn.
  static const int maxHighlights = 500;

  String _query = '';
  bool _matchCase = false;
  List<TerminalMatch> _matches = const <TerminalMatch>[];
  int? _current;
  final List<TerminalHighlight> _highlights = <TerminalHighlight>[];
  Color _hit = const Color(0x66FFE08A);
  Color _currentHit = const Color(0xAAFFB347);

  String get query => _query;
  bool get matchCase => _matchCase;
  List<TerminalMatch> get matches => _matches;

  /// The index into [matches] of the current match, or null when none.
  int? get current => _current;
  TerminalMatch? get currentMatch =>
      _current == null ? null : _matches[_current!];

  /// Highlights in the terminal theme's own search colors, see-through so
  /// the text under them stays readable.
  void setColors(TerminalTheme theme) {
    _hit = theme.searchHitBackground.withValues(alpha: 0.4);
    _currentHit = theme.searchHitBackgroundCurrent.withValues(alpha: 0.7);
    _paint();
  }

  /// Searches for [query], starting again at the newest match.
  void search(String query, {bool? matchCase}) {
    _query = query;
    _matchCase = matchCase ?? _matchCase;
    _matches = findInTerminal(terminal.buffer, _query, matchCase: _matchCase);
    _current = _matches.isEmpty ? null : _matches.length - 1;
    _paint();
    notifyListeners();
  }

  /// Searches again after new output, keeping the current match current.
  void refresh() {
    final was = currentMatch;
    _matches = findInTerminal(terminal.buffer, _query, matchCase: _matchCase);
    if (_matches.isEmpty) {
      _current = null;
    } else if (was == null) {
      _current = _matches.length - 1;
    } else {
      // The same match if it's still there, otherwise the first after where
      // it was (output can scroll the oldest lines away, never reorder).
      final same = _matches.indexOf(was);
      _current = same >= 0
          ? same
          : _matches
                .indexWhere(
                  (m) =>
                      m.startY > was.startY ||
                      (m.startY == was.startY && m.startX >= was.startX),
                )
                .clamp(0, _matches.length - 1);
    }
    _paint();
    notifyListeners();
  }

  void older() => _step(-1);

  void newer() => _step(1);

  void _step(int by) {
    final i = _current;
    if (i == null || _matches.isEmpty) return;
    _current = (i + by) % _matches.length;
    _paint();
    notifyListeners();
  }

  /// Takes the highlights away and forgets the matches.
  void clear() {
    _query = '';
    _matches = const <TerminalMatch>[];
    _current = null;
    _paint();
    notifyListeners();
  }

  /// Removes the highlights, and the anchors they hold on buffer lines,
  /// which would otherwise stay attached to them.
  void _unpaint() {
    for (final h in _highlights) {
      h.dispose();
      h.p1.dispose();
      h.p2.dispose();
    }
    _highlights.clear();
  }

  void _paint() {
    _unpaint();
    final current = _current;
    if (current == null) return;
    final from = (current - maxHighlights ~/ 2).clamp(0, _matches.length);
    final to = (from + maxHighlights).clamp(0, _matches.length);
    final buffer = terminal.buffer;
    for (var i = from; i < to; i++) {
      final m = _matches[i];
      if (m.endY >= buffer.lines.length) continue;
      _highlights.add(
        controller.highlight(
          p1: buffer.createAnchor(m.startX, m.startY),
          p2: buffer.createAnchor(m.endX, m.endY),
          color: i == current ? _currentHit : _hit,
        ),
      );
    }
  }

  @override
  void dispose() {
    _unpaint();
    super.dispose();
  }
}
