import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../lock/app_lock.dart';

/// Moves a finished download to where the user wants it. Resolves to a
/// description of where it went, or null if they canceled.
///
/// Desktop platforms ask with a save dialog. Android has none, so the file
/// goes to Downloads through the platform side (see MainActivity).
///
/// [folder], on Android, puts it in a folder inside Downloads (`/`-separated),
/// for files that arrived in one.
Future<String?> saveDownload(File temp, String name, {String? folder}) async {
  if (Platform.isAndroid) {
    return const MethodChannel('app.periscope/downloads').invokeMethod<String>(
      'save',
      <String, String>{'path': temp.path, 'name': name, 'folder': ?folder},
    );
  }
  final location = await leavingBriefly(
    () => getSaveLocation(suggestedName: name),
  );
  if (location == null) return null;
  final target = File(location.path);
  try {
    await temp.rename(target.path);
  } on FileSystemException {
    // Different filesystem from the temp directory: copy instead.
    await temp.copy(target.path);
    await temp.delete();
  }
  return target.path;
}

/// Keeps a finished download: in Downloads ([folder] inside it, for files
/// that came in one), or where the user picks when [choose] (see Settings,
/// Choose Where to Save). Resolves to where it went, or null if they
/// canceled.
Future<String?> keepDownload(
  File temp,
  String name, {
  required bool choose,
  String? folder,
}) async {
  if (Platform.isAndroid) {
    if (!choose) return saveDownload(temp, name, folder: folder);
    return leavingBriefly(
      () => const MethodChannel('app.periscope/documents')
          .invokeMethod<String>('create', <String, String>{
            'path': temp.path,
            'name': name,
            'mime': 'application/octet-stream',
          }),
    );
  }
  if (choose) return saveDownload(temp, name);
  final base =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final dir = Directory(
    folder == null
        ? base.path
        : p.joinAll(<String>[base.path, ...folder.split('/')]),
  );
  await dir.create(recursive: true);
  var target = File(p.join(dir.path, name));
  for (var n = 2; target.existsSync(); n++) {
    target = File(
      p.join(
        dir.path,
        '${p.basenameWithoutExtension(name)} ($n)${p.extension(name)}',
      ),
    );
  }
  try {
    await temp.rename(target.path);
  } on FileSystemException {
    await temp.copy(target.path);
    await temp.delete();
  }
  return target.path;
}

/// "1.4 MB" and the like, for sizes and progress.
String formatBytes(int bytes) {
  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}
