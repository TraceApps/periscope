import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/updates/app_installer.dart';
import 'package:periscope/features/updates/app_updates.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('periscope-update-'));
  tearDown(() => dir.deleteSync(recursive: true));

  ReleaseAsset asset(List<int> bytes, {String? digest}) =>
      ReleaseAsset.fromJson(<String, dynamic>{
        'name': 'Periscope-x86_64.AppImage',
        'size': bytes.length,
        'digest': ?digest,
      });

  test('reads GitHub digests', () {
    expect(asset(<int>[1], digest: 'sha256:ABCD').sha256, 'abcd');
    expect(asset(<int>[1], digest: 'sha1:abcd').sha256, isNull);
    expect(asset(<int>[1]).sha256, isNull);
  });

  test('a matching download passes', () async {
    final bytes = List<int>.generate(4096, (i) => i % 251);
    final file = File('${dir.path}/ok')..writeAsBytesSync(bytes);
    await verifyDownload(
      file,
      asset(bytes, digest: 'sha256:${sha256.convert(bytes)}'),
    );
    expect(file.existsSync(), isTrue);
  });

  test('an altered download is refused and removed', () async {
    final bytes = List<int>.generate(4096, (i) => i % 251);
    final file = File('${dir.path}/bad')
      ..writeAsBytesSync(<int>[...bytes.take(4095), 0]);
    await expectLater(
      verifyDownload(
        file,
        asset(bytes, digest: 'sha256:${sha256.convert(bytes)}'),
      ),
      throwsStateError,
    );
    expect(file.existsSync(), isFalse);
  });

  test('without a digest only the size is checked', () async {
    final file = File('${dir.path}/old')..writeAsBytesSync(<int>[1, 2, 3]);
    await verifyDownload(file, asset(<int>[1, 2, 3]));
    expect(file.existsSync(), isTrue);
  });
}
