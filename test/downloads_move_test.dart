import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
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

  test('a name that would leave the folder, or that Windows refuses, stays '
      'one file in it', () async {
    final dir = Directory('${root.path}/out')..createSync();
    final temp = File('${root.path}/tmp.png')..writeAsStringSync('shot');
    final where = await moveInto(temp, '../web/prod 192.0.2.5:3390.png', dir);
    expect(where, '${dir.path}/prod 192.0.2.5_3390.png');
    expect(File(where).readAsStringSync(), 'shot');
  });

  group('keepRecording', () {
    late SettingsStore settings;
    late Directory folder;
    File recording() =>
        File('${root.path}/rec-tmp.mp4')..writeAsStringSync('video');

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      settings = SettingsStore(
        directoryOverride: Directory('${root.path}/settings')..createSync(),
      );
      await settings.load();
      folder = Directory('${root.path}/Files Folder')..createSync();
      await settings.setSharedFolderPath(folder.path);
    });

    test('one that ended by itself goes to the Files Folder without a '
        'question, even with Choose Where to Save on', () async {
      await settings.setChooseSaveFolder(true);
      final temp = recording();
      final where = await keepRecording(
        temp,
        'PC.mp4',
        settings: settings,
        asked: false,
      );
      expect(where, '${folder.path}/PC.mp4');
      expect(File(where!).readAsStringSync(), 'video');
    });

    test('Stop Recording with Choose Where to Save off: the Files Folder',
        () async {
      final where = await keepRecording(
        recording(),
        'PC.mp4',
        settings: settings,
        asked: true,
      );
      expect(where, '${folder.path}/PC.mp4');
    });

    test('asked where, and no place given (no dialog can be shown here): '
        'kept in the Files Folder, never lost', () async {
      await settings.setChooseSaveFolder(true);
      final temp = recording();
      final where = await keepRecording(
        temp,
        'PC.mp4',
        settings: settings,
        asked: true,
      );
      expect(where, '${folder.path}/PC.mp4');
      expect(File(where!).existsSync(), isTrue);
    });
  });
}
