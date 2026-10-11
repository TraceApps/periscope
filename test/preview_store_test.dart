import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/previews/preview_store.dart';

/// A host's picture: this device's own when it has one, else the server's
/// (from the web desktop), asked once.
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
}
