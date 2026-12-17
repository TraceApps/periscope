import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/file_names.dart';
import 'widgets/printed_card.dart';

/// The most printouts a session holds at once, and what they may take
/// together, as the browser viewer's PRINTOUTS_MOST and PRINTOUTS_BYTES:
/// one past either isn't kept (and the person is told).
const int printoutsMost = 10;
const int printoutsBytes = 256 << 20;

/// Whether one more printout of [size] bytes fits beside [held].
bool printoutFits(List<Printout> held, int size) =>
    held.length < printoutsMost &&
    held.fold<int>(0, (n, p) => n + p.pdf.length) + size <= printoutsBytes;

/// A printout's file name here: as the computer's agent and this app's
/// session cleaned it (periscope-stream's printout_name: no other kind but
/// .pdf, nothing that hides text), and once more for this device's file
/// system, still ending ".pdf".
String printoutFileName(String name) {
  final safe = safeFileName(name);
  return safe.toLowerCase().endsWith('.pdf') ? safe : '$safe.pdf';
}

/// Where a session's printouts are written to be printed, opened or saved:
/// a folder of its own that only this account can open (made new, 0700 on
/// Linux; the app's own cache on Android, under the `printed` folder its
/// FileProvider shares one file at a time from), never a shared folder
/// someone else could make first. Let go once the session ends, and any
/// left from a session before (the app quit) when the next one makes its
/// own.
class PrintoutFolder {
  Directory? _dir;

  /// Folders this old are left over from before.
  static const Duration _stale = Duration(hours: 1);

  /// Where folders are made: the app's cache on Android (for its
  /// FileProvider), the system's temporary folder elsewhere.
  static Future<Directory> _root() async {
    if (Platform.isAndroid) {
      final root = Directory('${(await getTemporaryDirectory()).path}/printed');
      await root.create(recursive: true);
      return root;
    }
    return Directory.systemTemp;
  }

  static const String _prefix = 'periscope-printed-';

  Future<Directory> _folder() async {
    final made = _dir;
    if (made != null && made.existsSync()) return made;
    final root = await _root();
    await _sweep(root);
    final dir = await root.createTemp(_prefix);
    _dir = dir;
    return dir;
  }

  /// Folders of ours left from before.
  static Future<void> _sweep(Directory root) async {
    try {
      await for (final e in root.list(followLinks: false)) {
        if (e is! Directory || !e.path.split(Platform.pathSeparator).last.startsWith(_prefix)) continue;
        try {
          if (DateTime.now().difference((await e.stat()).modified) > _stale) {
            await e.delete(recursive: true);
          }
        } on FileSystemException {
          // Someone else's, or still open: left alone.
        }
      }
    } on FileSystemException {
      // Nothing to look through.
    }
  }

  /// [p] written here under its name; on Windows marked as come from
  /// elsewhere (the Internet zone), so PDF apps treat it with care.
  Future<File> write(Printout p) async {
    final dir = await _folder();
    final file = File('${dir.path}${Platform.pathSeparator}${printoutFileName(p.name)}');
    await file.writeAsBytes(p.pdf, flush: true);
    if (Platform.isWindows) {
      try {
        await File('${file.path}:Zone.Identifier').writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n');
      } on FileSystemException {
        // A file system without streams (FAT): the file is fine as it is.
      }
    }
    return file;
  }

  /// The session is over: its folder goes, after [after] (a PDF app may
  /// still be opening what was handed to it).
  void forget({Duration after = const Duration(minutes: 2)}) {
    final dir = _dir;
    _dir = null;
    if (dir == null) return;
    unawaited(
      Future<void>.delayed(after, () async {
        try {
          await dir.delete(recursive: true);
        } on FileSystemException {
          // Still open in a PDF app (Windows): the next session's sweep.
        }
      }),
    );
  }
}
