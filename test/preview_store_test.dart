import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/previews/preview_store.dart';

/// A host's picture: this device's own when it has one, else the server's
/// (from the web desktop), asked again now and then.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-previews'));
  tearDown(() => dir.deleteSync(recursive: true));

  test("the server's picture for a host this device has none of", () async {
    final asked = <String>[];
    final store = PreviewStore(directoryOverride: dir)
      ..fromServer = (id) async {
        asked.add(id);
        return Uint8List.fromList(<int>[0x89, 0x50, 0x4e, 0x47]);
      };
    expect(store.previewFor('host-1'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(store.previewFor('host-1'), isNotNull);
    expect(asked, <String>['host-1']);
  });

  test("this device's own picture wins, and the server isn't asked", () async {
    File('${dir.path}/previews/host-2.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(<int>[1, 2, 3]);
    final asked = <String>[];
    final store = PreviewStore(directoryOverride: dir)
      ..fromServer = (id) async {
        asked.add(id);
        return null;
      };
    store.previewFor('host-2');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(store.previewFor('host-2'), <int>[1, 2, 3]);
    expect(asked, isEmpty);
  });

  test('the server is asked again after a while, not once for good', () async {
    var picture = false;
    var asks = 0;
    var clock = DateTime(2026, 10, 11, 12);
    final store = PreviewStore(directoryOverride: dir)
      ..now = (() => clock)
      ..fromServer = (id) async {
        asks++;
        return picture ? Uint8List.fromList(<int>[9]) : null;
      };
    store.previewFor('host-3');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(store.previewFor('host-3'), isNull);
    expect(asks, 1);
    // The web desktop sends one; a minute on, not asked yet.
    picture = true;
    clock = clock.add(const Duration(minutes: 1));
    store.previewFor('host-3');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(asks, 1);
    clock = clock.add(const Duration(minutes: 2));
    store.previewFor('host-3');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(asks, 2);
    expect(store.previewFor('host-3'), <int>[9]);
  });

  test('a host forgotten while the server is asked stays forgotten', () async {
    final store = PreviewStore(directoryOverride: dir)
      ..fromServer = (id) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return Uint8List.fromList(<int>[7]);
      };
    store.previewFor('host-4');
    await store.forget('host-4');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    // Nothing kept for it: asked afresh next time.
    var notified = false;
    store.addListener(() => notified = true);
    expect(store.previewFor('host-4'), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(notified, isTrue);
  });
}
