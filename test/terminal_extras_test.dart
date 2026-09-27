import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/snippets.dart';
import 'package:periscope/features/terminal/terminal_key_bar.dart';

void main() {
  group('snippets', () {
    test('Enter after a command that runs; none after one that does not', () {
      const run = Snippet(id: 'a', name: 'n', command: 'uptime');
      const wait = Snippet(id: 'b', name: 'n', command: 'sudo ', run: false);
      expect(run.payload, 'uptime\r');
      expect(wait.payload, 'sudo ');
    });

    test('several lines run one after another', () {
      const s = Snippet(
        id: 'a',
        name: 'n',
        command: 'cd /srv\r\nls -la\ndf -h',
      );
      expect(s.payload, 'cd /srv\rls -la\rdf -h\r');
    });

    test('kept across a restart', () async {
      final dir = Directory.systemTemp.createTempSync('periscope_snippets_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = SnippetStore(directoryOverride: dir);
      await store.load();
      final s = await store.add('Logs', 'journalctl -f', run: true);
      await store.update(s.copyWith(name: 'Follow Logs'));
      await store.add('Top', 'htop');
      final again = SnippetStore(directoryOverride: dir);
      await again.load();
      expect(again.snippets.map((s) => s.name), <String>['Follow Logs', 'Top']);
      await again.remove(s.id);
      expect(again.snippets, hasLength(1));
    });
  });

  group('Ctrl and Alt from the key bar', () {
    test('nothing held leaves typing alone', () {
      final m = TerminalModifiers();
      expect(m.apply('c'), 'c');
    });

    test(
      'Ctrl once turns the next letter into its control code, then lets go',
      () {
        final m = TerminalModifiers()..cycleCtrl();
        expect(m.apply('c'), '\x03');
        expect(m.ctrl, TermLatch.off);
        expect(m.apply('c'), 'c');
      },
    );

    test('capitals and brackets too', () {
      final m = TerminalModifiers()
        ..cycleCtrl()
        ..cycleCtrl(); // locked
      expect(m.apply('D'), '\x04');
      expect(m.apply('['), '\x1b');
      expect(m.apply(' '), '\x00');
      expect(m.ctrl, TermLatch.locked);
    });

    test('Alt prefixes Escape', () {
      final m = TerminalModifiers()..cycleAlt();
      expect(m.apply('b'), '\x1bb');
      expect(m.alt, TermLatch.off);
    });

    test('a paste or an escape sequence is not touched', () {
      final m = TerminalModifiers()..cycleCtrl();
      expect(m.apply('ls -la'), 'ls -la');
      expect(m.apply('\x1b[A'), '\x1b[A');
      expect(m.ctrl, TermLatch.once, reason: 'still waiting for a key');
    });
  });
}
