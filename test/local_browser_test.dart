import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:periscope/features/files/local_browser.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-local-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('lists folders first and alphabetically', () async {
    File(p.join(dir.path, 'b.txt')).writeAsStringSync('bb');
    File(p.join(dir.path, 'A.txt')).writeAsStringSync('a');
    Directory(p.join(dir.path, 'zeta')).createSync();
    final b = LocalBrowser(start: dir.path, root: dir.path);
    final entries = await b.list(dir.path);
    expect(entries.map((e) => e.name), <String>['zeta', 'A.txt', 'b.txt']);
    expect(entries.last.size, 2);
    expect(entries.first.isDirectory, isTrue);
  });

  test('stays inside its root', () {
    final b = LocalBrowser(start: dir.path, root: dir.path);
    expect(b.isRoot(dir.path), isTrue);
    expect(b.parent(dir.path), dir.path);
    final sub = p.join(dir.path, 'x');
    expect(b.parent(sub), dir.path);
  });

  test('picks a free name', () {
    File(p.join(dir.path, 'a.txt')).writeAsStringSync('');
    File(p.join(dir.path, 'a (2).txt')).writeAsStringSync('');
    expect(LocalBrowser.freeName(dir.path, 'a.txt'), 'a (3).txt');
    expect(LocalBrowser.freeName(dir.path, 'new'), 'new');
  });
}
