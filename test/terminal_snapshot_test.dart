import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/previews/preview_store.dart';
import 'package:periscope/features/terminal/ssh_screen.dart';
import 'package:xterm/xterm.dart';

void main() {
  test('a terminal snapshot is its last lines, without the blank tail', () {
    final t = Terminal()..resize(40, 10);
    t.write('first\r\nsecond\r\npapa@home-server:~\$ ');
    expect(terminalSnapshot(t), 'first\nsecond\npapa@home-server:~\$');
  });

  test('a snapshot keeps only the newest lines', () {
    final t = Terminal()..resize(40, 30);
    for (var i = 0; i < 20; i++) {
      t.write('line $i\r\n');
    }
    final lines = terminalSnapshot(t, maxLines: 5)!.split('\n');
    expect(lines, <String>[
      'line 15',
      'line 16',
      'line 17',
      'line 18',
      'line 19',
    ]);
  });

  // The web console's term-preview.test.mjs keeps the same screens.
  test('the same screen as the web keeps: right-trimmed, last fourteen', () {
    final t = Terminal()..resize(40, 10);
    t.write('pi@garage:~\$ uptime   \r\n 10:02 up 3 days\r\npi@garage:~\$ ');
    expect(
      terminalSnapshot(t),
      'pi@garage:~\$ uptime\n 10:02 up 3 days\npi@garage:~\$',
    );
    final many = Terminal()..resize(40, 30);
    for (var i = 1; i <= 20; i++) {
      many.write('line $i\r\n');
    }
    final kept = terminalSnapshot(many)!.split('\n');
    expect(kept.length, 14);
    expect(kept.first, 'line 7');
    expect(kept.last, 'line 20');
  });

  test('a blank screen has no snapshot', () {
    expect(terminalSnapshot(Terminal()..resize(40, 10)), isNull);
  });

  test('terminal text previews are saved, reloaded and forgotten', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-previews');
    final store = PreviewStore(directoryOverride: dir);
    await store.saveText('h1', 'hello');
    final reloaded = PreviewStore(directoryOverride: dir);
    expect(reloaded.textFor('h1'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(reloaded.textFor('h1'), 'hello');
    await reloaded.forget('h1');
    expect(File('${dir.path}/previews/h1.txt').existsSync(), isFalse);
  });
}
