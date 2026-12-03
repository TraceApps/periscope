// Shared Files' Add: a file goes in a piece at a time beside its place, so a
// copy that fails leaves the file it would replace as it was.
import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/transfer_cancel.dart';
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

  test('a file replaced is never gone in between, and one that can\'t be '
      'is put back', () async {
    final dir = Directory('${root.path}/shared')..createSync();
    final target = '${dir.path}/report.pdf';
    File(target).writeAsStringSync('old');
    // A rename that replaces in one step (here): the new one, nothing aside.
    final part = File('${dir.path}/.report.pdf.part')..writeAsStringSync('new');
    await replaceWith(part, target);
    expect(File(target).readAsStringSync(), 'new');
    expect(dir.listSync().length, 1);
    // A move that fails (the part is gone): the file there is untouched.
    await expectLater(
      replaceWith(File('${dir.path}/.gone.part'), target),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(target).readAsStringSync(), 'new');
  });

  test('whether a folder tells capitals apart is found out there', () async {
    final dir = Directory('${root.path}/shared')..createSync();
    // This test's own folder (Linux: tells them apart).
    expect(await folderIgnoresCase(dir), Platform.isMacOS || Platform.isWindows);
    expect(dir.listSync(), isEmpty, reason: 'the probe is cleared');
  });

  test('a file going in says how far along, and Cancel leaves the one it '
      'would replace as it was, nothing half-copied', () async {
    final dir = Directory('${root.path}/shared')..createSync();
    final from = File('${root.path}/movie.mkv')
      ..writeAsBytesSync(List<int>.filled(3 << 20, 1));
    File('${dir.path}/movie.mkv').writeAsStringSync('old');
    final heard = <int>[];
    await addShared(XFile(from.path), dir, 'movie (2).mkv', onProgress: heard.add);
    expect(heard.last, 3 << 20);
    expect(heard.length, greaterThan(1), reason: 'heard a piece at a time');
    expect(File('${dir.path}/movie (2).mkv').lengthSync(), 3 << 20);

    final cancel = TransferCancel();
    await expectLater(
      addShared(
        XFile(from.path),
        dir,
        'movie.mkv',
        cancel: cancel,
        onProgress: (_) => cancel.cancel(),
      ),
      throwsA(isA<TransferCancelled>()),
    );
    expect(File('${dir.path}/movie.mkv').readAsStringSync(), 'old');
    expect(dir.listSync().map((e) => e.path.split('/').last).toSet(), <String>{
      'movie.mkv',
      'movie (2).mkv',
    });
  });
  test('files added while the last one is finishing go in the same loop, '
      'never two at once', () async {
    // As the sheet: each file copied, then the list looked at again (the
    // moment Add's picker could return with the queue empty).
    final queue = OneAtATime<String>();
    final looking = Completer<void>();
    final order = <String>[];
    var going = 0;
    var most = 0;
    Future<void> step(String name) async {
      going++;
      most = most > going ? most : going;
      await Future<void>.delayed(Duration.zero);
      order.add(name);
      going--;
      if (name == 'a.txt') await looking.future;
    }

    queue.waiting.add('a.txt');
    final first = queue.drain(step);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(queue.waiting, isEmpty, reason: 'the last one is finishing');
    queue.waiting.add('b.txt');
    expect(await queue.drain(step), isFalse, reason: 'left to the loop going');
    looking.complete();
    expect(await first, isTrue);
    expect(order, <String>['a.txt', 'b.txt']);
    expect(most, 1);
    expect(queue.running, isFalse);
  });
}
