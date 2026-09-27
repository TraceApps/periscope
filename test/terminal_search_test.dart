import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/terminal_search.dart';
import 'package:xterm/xterm.dart';

Terminal _terminal(String text, {int width = 20}) {
  final t = Terminal(maxLines: 1000)..resize(width, 5);
  t.write(text);
  return t;
}

void main() {
  test('finds every match, oldest first, ignoring case', () {
    final t = _terminal('error one\r\nfine\r\nERROR two\r\n');
    expect(findInTerminal(t.buffer, 'error'), const <TerminalMatch>[
      TerminalMatch(0, 0, 5, 0),
      TerminalMatch(0, 2, 5, 2),
    ]);
    expect(
      findInTerminal(t.buffer, 'error', matchCase: true),
      const <TerminalMatch>[TerminalMatch(0, 0, 5, 0)],
    );
  });

  test('finds what scrolled out of view', () {
    final t = _terminal(
      '${List<String>.generate(50, (i) => 'line $i').join('\r\n')}\r\n',
    );
    final m = findInTerminal(t.buffer, 'line 3');
    // line 3 and line 30..39.
    expect(m.length, 11);
    expect(m.first, const TerminalMatch(0, 3, 6, 3));
  });

  test('a match across a wrapped line is found, and ends on the next row', () {
    // Width 10: "0123456789" fills row 0, "abcdef" wraps onto row 1.
    final t = _terminal('0123456789abcdef', width: 10);
    expect(findInTerminal(t.buffer, '89ab'), const <TerminalMatch>[
      TerminalMatch(8, 0, 2, 1),
    ]);
  });

  test('wide characters take their two cells', () {
    final t = _terminal('日本語 text');
    // 日 at 0-1, 本 at 2-3, 語 at 4-5, space at 6, "text" at 7-10.
    expect(findInTerminal(t.buffer, '本語'), const <TerminalMatch>[
      TerminalMatch(2, 0, 6, 0),
    ]);
    expect(findInTerminal(t.buffer, 'text'), const <TerminalMatch>[
      TerminalMatch(7, 0, 11, 0),
    ]);
  });

  test('matches do not overlap, and an empty query finds nothing', () {
    final t = _terminal('aaaa');
    expect(findInTerminal(t.buffer, 'aa').length, 2);
    expect(findInTerminal(t.buffer, ''), isEmpty);
  });

  group('TerminalSearch', () {
    late Terminal t;
    late TerminalController c;
    late TerminalSearch search;

    setUp(() {
      t = _terminal('a match\r\nnothing\r\nb match\r\nc match\r\n');
      c = TerminalController();
      search = TerminalSearch(terminal: t, controller: c);
    });

    tearDown(() {
      search.dispose();
      c.dispose();
    });

    test('starts at the newest match and wraps both ways', () {
      search.search('match');
      expect(search.matches.length, 3);
      expect(search.current, 2);
      search.older();
      expect(search.current, 1);
      search.newer();
      search.newer();
      expect(search.current, 0, reason: 'past the newest is the oldest');
      search.older();
      expect(search.current, 2, reason: 'past the oldest is the newest');
    });

    test('every match is highlighted, and clearing removes them all', () {
      search.search('match');
      expect(c.highlights.length, 3);
      search.clear();
      expect(c.highlights, isEmpty);
      expect(search.current, isNull);
      // The anchors go with them, or every search leaves some behind.
      final anchors = t.buffer.lines.toList().fold<int>(
        0,
        (n, line) => n + line.anchors.length,
      );
      expect(anchors, 0);
    });

    test('new output is searched and the current match stays put', () {
      search.search('match');
      search.older(); // b match
      final was = search.currentMatch;
      t.write('d match\r\n');
      search.refresh();
      expect(search.matches.length, 4);
      expect(search.currentMatch, was);
    });

    test('no matches means nothing current and nothing highlighted', () {
      search.search('absent');
      expect(search.current, isNull);
      expect(c.highlights, isEmpty);
      search.older();
      expect(search.current, isNull);
    });
  });
}
