import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/file_names.dart';
import '../../core/settings/settings_store.dart';
import '../transfer/transfer_folder.dart';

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

/// Keeps a finished download where the settings say: the Files Folder
/// ([folder] inside it, for files that came in one), or where the user
/// picks each time (Choose Where to Save). On a computer the Files Folder is
/// Periscope's in Downloads unless changed; on a phone, Downloads unless a
/// folder was picked. Resolves to where it went, or null if they canceled.
Future<String?> keepDownload(
  File temp,
  String name, {
  required SettingsStore settings,
  String? folder,
  bool? choose,
}) async {
  // [choose] over the setting: false keeps it without asking.
  choose ??= settings.chooseSaveFolder;
  if (Platform.isAndroid) {
    if (choose) {
      return leavingBriefly(
        () => const MethodChannel('app.periscope/documents')
            .invokeMethod<String>('create', <String, String>{
              'path': temp.path,
              'name': name,
              'mime': 'application/octet-stream',
            }),
      );
    }
    final tree = settings.phoneFilesFolder;
    if (tree != null) {
      try {
        final saved = await const MethodChannel('app.periscope/documents')
            .invokeMethod<String>('saveToFolder', <String, String>{
              'path': temp.path,
              'name': name,
              'tree': tree,
              'folder': ?folder,
            });
        return '${settings.phoneFilesFolderName ?? ''}/$saved';
      } on PlatformException {
        // The folder's gone, or its grant: Downloads, as before it was set.
      }
    }
    return saveDownload(temp, name, folder: folder);
  }
  if (choose) return saveDownload(temp, name);
  final base = await transferFolder(settings);
  final dir = Directory(
    folder == null
        ? base.path
        : p.joinAll(<String>[base.path, ...folder.split('/')]),
  );
  return moveInto(temp, name, dir);
}

/// Moves [temp] into [dir] as [name], or "name (2)" and so on when that's
/// taken, never over a file that's there. Resolves to where it went.
Future<String> moveInto(File temp, String name, Directory dir) async {
  // Never anywhere but [dir], and never a name the system refuses.
  name = safeFileName(name);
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

/// Keeps a finished session recording where the settings say, and never
/// loses it. [asked]: the person pressed Stop Recording, so with Choose
/// Where to Save on they're asked where; if they dismiss that, the
/// recording is kept in the Files Folder all the same (a dismissed dialog
/// used to delete it). Not [asked]: the recording ended by itself (the
/// connection dropped, the session closed), when a dialog would come up
/// unbidden, so it goes to the Files Folder without a question. Resolves to
/// where it went, for the caller to say.
Future<String?> keepRecording(
  File temp,
  String name, {
  required SettingsStore settings,
  required bool asked,
}) async {
  if (asked && settings.chooseSaveFolder) {
    try {
      final where = await keepDownload(temp, name, settings: settings);
      if (where != null || !temp.existsSync()) return where;
    } catch (_) {
      // The place picked couldn't be written, or no dialog could be shown:
      // the Files Folder, below.
    }
  }
  return keepDownload(temp, name, settings: settings, choose: false);
}

/// Asks for a folder on a phone for saved files (Settings, Files Folder),
/// which Android then lets the app keep saving into.
Future<void> pickPhoneFilesFolder(SettingsStore settings) async {
  final picked = await leavingBriefly(
    () =>
        const MethodChannel('app.periscope/documents')
            .invokeMapMethod<String, String>('pickFolder'),
  );
  final uri = picked?['uri'];
  if (uri != null) await settings.setPhoneFilesFolder(uri, picked?['name']);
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
