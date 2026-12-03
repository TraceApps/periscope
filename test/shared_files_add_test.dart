// Shared Files' Add: a file goes in a piece at a time beside its place, so a
// copy that fails leaves the file it would replace as it was.
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/transfer/shared_files_sheet.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('periscope-shared'));
  tearDown(() => root.deleteSync(recursive: true));

  test('a file is added, and one replaced only with what was chosen', () async {
    final dir = Directory('${root.path}/shared')..createSync();
    final from = File('${root.path}/report.pdf')..writeAsStringSync('new');
    File('${dir.path}/report.pdf').writeAsStringSync('old');
    await addShared(XFile(from.path), dir, 'report (2).pdf');
    expect(File('${dir.path}/report (2).pdf').readAsStringSync(), 'new');
    expect(File('${dir.path}/report.pdf').readAsStringSync(), 'old');
    await addShared(XFile(from.path), dir, 'report.pdf');
    expect(File('${dir.path}/report.pdf').readAsStringSync(), 'new');
    expect(dir.listSync().map((e) => e.path.split('/').last).toSet(), <String>{
      'report.pdf',
      'report (2).pdf',
    });
  });

  test('a copy that fails harms nothing and leaves nothing behind', () async {
    final dir = Directory('${root.path}/shared')..createSync();
    File('${dir.path}/notes.txt').writeAsStringSync('kept');
    await expectLater(
      addShared(XFile('${root.path}/gone.txt'), dir, 'notes.txt'),
      throwsA(anything),
    );
    expect(File('${dir.path}/notes.txt').readAsStringSync(), 'kept');
    expect(dir.listSync().length, 1);
  });
}
