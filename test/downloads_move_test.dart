import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/downloads.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('periscope-move'));
  tearDown(() => root.deleteSync(recursive: true));

  test('a recording is moved into the folder, made if need be, and its '
      'temporary copy is gone', () async {
    final temp = File('${root.path}/tmp.mp4')..writeAsStringSync('video');
    final dir = Directory('${root.path}/Periscope/Recordings');
    final where = await moveInto(temp, 'Studio PC 2026-12-01.mp4', dir);
    expect(where, '${dir.path}/Studio PC 2026-12-01.mp4');
    expect(File(where).readAsStringSync(), 'video');
    expect(temp.existsSync(), isFalse);
  });

  test('never over a file that is there: (2), then (3)', () async {
    final dir = Directory('${root.path}/out')..createSync();
    for (final expected in ['a.mp4', 'a (2).mp4', 'a (3).mp4']) {
      final temp = File('${root.path}/tmp.mp4')..writeAsStringSync(expected);
      final where = await moveInto(temp, 'a.mp4', dir);
      expect(where, '${dir.path}/$expected');
    }
    expect(File('${dir.path}/a.mp4').readAsStringSync(), 'a.mp4');
  });
}
