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

  test('without a digest the file is turned away, never trusted on its size', () async {
    final file = File('${dir.path}/old')..writeAsBytesSync(<int>[1, 2, 3]);
    await expectLater(
      verifyDownload(file, asset(<int>[1, 2, 3])),
      throwsStateError,
    );
    expect(file.existsSync(), isFalse);
  });

  group('an update that is already downloaded', () {
    ReleaseAsset apk(List<int> bytes, {bool withDigest = true}) =>
        ReleaseAsset.fromJson(<String, dynamic>{
          'name': 'Periscope.apk',
          'size': bytes.length,
          if (withDigest) 'digest': 'sha256:${sha256.convert(bytes)}',
        });
    final bytes = List<int>.generate(4096, (i) => i % 251);

    test('is reused when it matches exactly', () async {
      final file = File('${dir.path}/periscope-1.0.0.apk')
        ..writeAsBytesSync(bytes);
      expect(await fileMatchesAsset(file, apk(bytes)), isTrue);
    });

    test('is fetched again when cut short or damaged', () async {
      final short = File('${dir.path}/short.apk')
        ..writeAsBytesSync(bytes.sublist(0, 100));
      expect(await fileMatchesAsset(short, apk(bytes)), isFalse);
      final damaged = File('${dir.path}/damaged.apk')
        ..writeAsBytesSync([...bytes]..[7] ^= 0xFF);
      expect(await fileMatchesAsset(damaged, apk(bytes)), isFalse);
    });

    test('is never reused without a published checksum', () async {
      final file = File('${dir.path}/periscope-1.0.0.apk')
        ..writeAsBytesSync(bytes);
      expect(
        await fileMatchesAsset(file, apk(bytes, withDigest: false)),
        isFalse,
      );
      expect(
        await fileMatchesAsset(File('${dir.path}/none.apk'), apk(bytes)),
        isFalse,
      );
    });
  });

  group('cleanup at launch', () {
    final now = DateTime(2026, 9, 28);
    bool spent(String name, {int ageDays = 0}) => stagedApkIsSpent(
      name,
      currentVersion: '1.0.0-dev04',
      modified: now.subtract(Duration(days: ageDays)),
      now: now,
    );

    test('keeps a newer download that was never installed', () {
      expect(spent('periscope-1.0.0-dev05.apk'), isFalse);
    });

    test('drops what is installed or older, and week-old leftovers', () {
      expect(spent('periscope-1.0.0-dev04.apk'), isTrue);
      expect(spent('periscope-1.0.0-dev03.apk'), isTrue);
      expect(spent('periscope-1.0.0-dev05.apk', ageDays: 8), isTrue);
    });

    test('drops the old fixed-name file and leaves anything else alone', () {
      expect(spent('periscope_update.apk'), isTrue);
      expect(spent('keys.json'), isFalse);
    });
  });
}
