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
    await sync.check();
    await sync.check();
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
}
