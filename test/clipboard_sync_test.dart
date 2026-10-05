import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/clipboard_sync.dart';

void main() {
  late String? local;
  late List<String> sent;
  late ClipboardSync sync;

  setUp(() {
    local = null;
    sent = <String>[];
    sync = ClipboardSync(read: () async => local, send: sent.add);
  });

  test('sends a local copy once', () async {
    local = 'hello';
    expect(await sync.check(), isTrue);
    expect(await sync.check(), isFalse);
    expect(sent, <String>['hello']);
  });

  test('does not bounce remote text back', () async {
    sync.remoteChanged('from remote');
    local = 'from remote';
    await sync.check();
    expect(sent, isEmpty);
  });

  test('a new local copy after a remote one is sent', () async {
    sync.remoteChanged('from remote');
    local = 'mine';
    await sync.check();
    expect(sent, <String>['mine']);
  });

  test('empty and unreadable clipboards are ignored', () async {
    local = '';
    await sync.check();
    final failing = ClipboardSync(
      read: () async => throw Exception('denied'),
      send: sent.add,
    );
    await failing.check();
    expect(sent, isEmpty);
  });

  group('files', () {
    late List<String> localFiles;
    late List<List<String>> sentFiles;

    setUp(() {
      localFiles = <String>[];
      sentFiles = <List<String>>[];
      sync = ClipboardSync(
        read: () async => local,
        send: sent.add,
        readFiles: () async => localFiles,
        sendFiles: (paths) async => sentFiles.add(paths),
        fromRemote: (p) => p.startsWith('/run/user/1000/periscope/'),
      );
    });

    test('files copied here are offered once, and not as text', () async {
      localFiles = <String>['/home/me/a.txt', '/home/me/photos'];
      // A file manager puts the paths on as text too.
      local = '/home/me/a.txt\n/home/me/photos';
      await sync.check();
      await sync.check();
      expect(sentFiles, <List<String>>[
        <String>['/home/me/a.txt', '/home/me/photos'],
      ]);
      expect(sent, isEmpty);
    });

    test("the remote's own files are not offered back", () async {
      localFiles = <String>['/run/user/1000/periscope/clip/1/report.pdf'];
      await sync.check();
      expect(sentFiles, isEmpty);
    });

    test('after files, a text copy is text again', () async {
      localFiles = <String>['/home/me/a.txt'];
      await sync.check();
      localFiles = <String>[];
      local = 'just words';
      await sync.check();
      expect(sent, <String>['just words']);
      // And copying the same files again offers them again.
      localFiles = <String>['/home/me/a.txt'];
      await sync.check();
      expect(sentFiles.length, 2);
    });
  });
}
