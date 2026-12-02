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

  test('a rename never lands on something already there', () async {
    final a = File(p.join(dir.path, 'a.txt'))..writeAsStringSync('A');
    final other = File(p.join(dir.path, 'b.txt'))..writeAsStringSync('B');
    Directory(p.join(dir.path, 'folder')).createSync();
    final b = LocalBrowser(start: dir.path, root: dir.path);
    // A plain rename would have replaced b.txt with a.txt, silently.
    await expectLater(b.rename(a.path, other.path), throwsA(isA<NameTaken>()));
    await expectLater(b.rename(a.path, p.join(dir.path, 'folder')), throwsA(isA<NameTaken>()));
    expect(a.readAsStringSync(), 'A');
    expect(other.readAsStringSync(), 'B');
    // A free name goes through.
    await b.rename(a.path, p.join(dir.path, 'c.txt'));
    expect(File(p.join(dir.path, 'c.txt')).readAsStringSync(), 'A');
    // Where capitals tell names apart (Linux, Android), another file whose
    // name differs only by them is still another file: never replaced.
    final upper = File(p.join(dir.path, 'C.txt'))..writeAsStringSync('OTHER');
    if (upper.readAsStringSync() == 'OTHER' && File(p.join(dir.path, 'c.txt')).readAsStringSync() == 'A') {
      await expectLater(b.rename(p.join(dir.path, 'c.txt'), upper.path, caseless: false), throwsA(isA<NameTaken>()));
      expect(upper.readAsStringSync(), 'OTHER');
      upper.deleteSync();
    }
    // Where they don't (Windows, macOS), a change of capitals only is a
    // rename of the same thing: not refused.
    await b.rename(p.join(dir.path, 'c.txt'), p.join(dir.path, 'C.txt'), caseless: true);
    expect(File(p.join(dir.path, 'C.txt')).readAsStringSync(), 'A');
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
