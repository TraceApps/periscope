import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/snippets.dart';

// What a snippet types, as the web console's payload()
// (web/tests/snippet.test.mjs uses the same input).
void main() {
  Snippet s(String command, {required bool run}) =>
      Snippet(id: 'x', name: 'x', command: command, run: run);

  test('a snippet that runs ends with Enter; lines use terminal line ends', () {
    expect(s('cd /srv\r\nls -la', run: true).payload, 'cd /srv\rls -la\r');
    expect(s('git commit -m "', run: false).payload, 'git commit -m "');
    expect(s('a\nb', run: false).payload, 'a\rb');
  });
}
