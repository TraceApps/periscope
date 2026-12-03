import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/updates/app_installer.dart';
import 'package:periscope/features/updates/app_updates.dart';

/// A Windows file system and process list in memory, for the update's swap.
/// Files are `folder\name` strings; a folder is there while it's in [folders].
class _Fs implements SwapSystem {
  _Fs(this.folders, {Set<String>? files}) : files = files ?? <String>{};
  final Set<String> folders;
  final Set<String> files;
  bool stillRunning = false;

  /// Builds that exit as soon as they start (by folder they're started from
  /// when it held them: the new one).
  bool newCrashes = false;
  String? crashingFrom;

  /// Folders a rename can't move (a file held open in them).
  final Set<String> held = {};
  final List<String> started = [];
  final List<String> notes = [];

  @override
  Future<bool> exited(int pid, Duration limit) async => !stillRunning;

  @override
  Future<bool> copyInstallerFiles(String from, String to) async {
    for (final f in files.where((f) => f.startsWith('$from\\unins')).toList()) {
      files.add('$to\\${f.split('\\').last}');
    }
    return true;
  }

  @override
  Future<bool> rename(String from, String to) async {
    if (held.contains(from) || !folders.contains(from)) return false;
    folders
      ..remove(from)
      ..add(to);
    for (final f in files.where((f) => f.startsWith('$from\\')).toList()) {
      files
        ..remove(f)
        ..add('$to\\${f.substring(from.length + 1)}');
    }
    if (from.endsWith('.new')) crashingFrom = to;
    return true;
  }

  @override
  Future<void> remove(String path) async {
    folders.remove(path);
    files.removeWhere((f) => f.startsWith('$path\\'));
  }

  @override
  Future<bool> start(String exe, String dir) async {
    if (!folders.contains(dir)) return false;
    started.add(dir);
    return !(newCrashes && crashingFrom == dir && files.contains('$dir\\new-build'));
  }

  @override
  Future<void> note(String what) async => notes.add(what);
}

void main() {
  const app = r'C:\Users\Jay\Periscope';
  Future<String> swap(_Fs fs) =>
      windowsSwap(fs, appDir: app, exe: 'periscope.exe', pid: 42);

  group('Windows update swap (the plan the helper script follows)', () {
    test('goes in: the new folder takes the old one\'s place and starts, '
        'keeping the uninstaller', () async {
      final fs = _Fs(
        {app, '$app.new'},
        files: {'$app\\unins000.exe', '$app\\unins000.dat', '$app\\old.dll', '$app.new\\periscope.exe'},
      );
      expect(await swap(fs), 'ok');
      expect(fs.folders, {app});
      expect(fs.started, [app]);
      // Settings > Apps can still remove Periscope; the old build's files are gone.
      expect(fs.files, {'$app\\unins000.exe', '$app\\unins000.dat', '$app\\periscope.exe'});
    });

    test('a new build that closes at once: the old one is put back and started',
        () async {
      final fs = _Fs(
        {app, '$app.new'},
        files: {'$app\\periscope.exe', '$app.new\\new-build'},
      )..newCrashes = true;
      expect(await swap(fs), 'failed: crashed');
      expect(fs.folders, {app});
      expect(fs.files, {'$app\\periscope.exe'});
      expect(fs.started, [app, app]);
      expect(windowsUpdateNoteWords('failed: crashed'), contains('put back'));
    });

    test('a folder held open: the old build stays and is started again',
        () async {
      final fs = _Fs({app, '$app.new'})..held.add(app);
      expect(await swap(fs), 'failed: in-use');
      expect(fs.folders, {app});
      expect(fs.started, [app]);
      expect(windowsUpdateNoteWords(fs.notes.single), isNotNull);
    });

    test('the new one won\'t move in: the old one is put back and started',
        () async {
      final fs = _Fs({app, '$app.new'})..held.add('$app.new');
      expect(await swap(fs), 'failed: swap');
      expect(fs.folders, contains(app));
      expect(fs.folders, isNot(contains('$app.old')));
      expect(fs.started, [app]);
    });

    test('Periscope never closed: nothing is touched', () async {
      final fs = _Fs({app, '$app.new'})..stillRunning = true;
      expect(await swap(fs), 'failed: still-running');
      expect(fs.folders, {app});
      expect(fs.started, isEmpty);
    });

    test('there is always a Periscope to start unless both renames fail',
        () async {
      final fs = _Fs({app, '$app.new'})
        ..held.addAll({'$app.new', '$app.old'});
      expect(await swap(fs), 'failed: lost');
      // Started from where the old build still is.
      expect(fs.started, ['$app.old']);
      expect(windowsUpdateNoteWords('failed: lost'), contains('release page'));
    });
  });

  test('the helper script is written so PowerShell 5.1 reads any name', () {
    final script = windowsSwapScript(
      appDir: r'C:\Users\Zoë\AppData\Local\Programs\Periscope',
      exe: 'periscope.exe',
      pid: 7,
      log: r'C:\Users\Zoë\AppData\Local\Temp\periscope_update.log',
      note: r'C:\Users\Zoë\AppData\Local\Temp\periscope_update_result.txt',
    );
    final bytes = utf8.encode(windowsScriptBytes(script));
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    expect(utf8.decode(bytes.skip(3).toList()), contains(r'C:\Users\Zoë\AppData'));
  });

  test('the helper script does the same steps, in order, quoted', () {
    final script = windowsSwapScript(
      appDir: r"C:\Users\O'Brien\Periscope",
      exe: 'periscope.exe',
      pid: 42,
      log: r'C:\Temp\periscope_update.log',
      note: r'C:\Temp\periscope_update_result.txt',
    );
    int at(String s) {
      final i = script.indexOf(s);
      expect(i, isNonNegative, reason: s);
      return i;
    }

    // Never a copy over the running folder; the old one kept until the new
    // one has started.
    expect(script, isNot(contains(RegExp(r'Copy-Item \(Join-Path'))));
    // Only the installer's own files are copied, into the new folder.
    expect(RegExp('Copy-Item').allMatches(script).length, 1);
    expect(script, contains("-Filter 'unins*'"));
    final steps = [
      'Get-Process -Id 42',
      "Note 'failed: still-running'",
      r"Installer 'C:\Users\O''Brien\Periscope' 'C:\Users\O''Brien\Periscope.new'",
      r"Rename 'C:\Users\O''Brien\Periscope' 'C:\Users\O''Brien\Periscope.old'",
      "Note 'failed: in-use'",
      r"Rename 'C:\Users\O''Brien\Periscope.new' 'C:\Users\O''Brien\Periscope'",
      "Note 'failed: swap'",
      r"if (Run 'C:\Users\O''Brien\Periscope') { Remove 'C:\Users\O''Brien\Periscope.old'; Note 'ok'",
      "Note 'failed: crashed'",
    ];
    for (var i = 1; i < steps.length; i++) {
      expect(at(steps[i - 1]), lessThan(at(steps[i])), reason: steps[i]);
    }
    expect(script, startsWith(r'Set-Location -LiteralPath $env:TEMP'));
    final unpack = windowsUnpackCommand(
      zip: r'C:\Temp\periscope_update.zip',
      next: r'C:\Apps\Periscope.new',
      exe: 'periscope.exe',
    );
    expect(unpack, contains('exit 2'));
    expect(unpack, contains('exit 3'));
    expect(unpack, contains(r"'C:\Apps\Periscope.new.unzip'"));
  });

  test('a note from the helper is said in words once, then gone', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-update-note');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(windowsUpdateNotePath(dir.path)).writeAsStringSync('\uFEFFfailed: in-use\r\n');
    expect(await takeWindowsUpdateNote(tmp: dir), contains('started again'));
    expect(await takeWindowsUpdateNote(tmp: dir), isNull);
    File(windowsUpdateNotePath(dir.path)).writeAsStringSync('ok');
    expect(await takeWindowsUpdateNote(tmp: dir), isNull);
  });

  test('a download that goes quiet stops with words instead of hanging',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) {
      r.response
        ..statusCode = 200
        ..contentLength = 1000
        ..add(List<int>.filled(100, 1));
      unawaited(r.response.flush());
      // ...and nothing more.
    });
    final dir = Directory.systemTemp.createTempSync('periscope-update-dl');
    addTearDown(() => dir.deleteSync(recursive: true));
    final asset = ReleaseAsset(
      name: 'periscope.AppImage',
      url: 'http://127.0.0.1:${server.port}/asset',
      apiUrl: '',
      size: 1000,
    );
    final got = downloadAsset(
      asset,
      File('${dir.path}/x'),
      idle: const Duration(milliseconds: 300),
    );
    await expectLater(
      got,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('nothing arrived'),
        ),
      ),
    );
  });

  test('a failure other than ours is said in words, not as an exception', () {
    final words = installFailureWords(
      const FileSystemException(
        'Cannot open file',
        '/opt/Periscope.AppImage.new',
        OSError('Permission denied', 13),
      ),
    );
    expect(words, contains('/opt/Periscope.AppImage.new'));
    expect(words, isNot(contains('errno')));
    expect(installFailureWords(StateError('as said')), 'as said');
    expect(installFailureWords(Exception('x')), contains('release page'));
  });
}
