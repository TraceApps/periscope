import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/settings/settings_store.dart';

/// Whether a remote desktop (RDP) session here can share the transfer folder
/// as a drive: not in the Windows app, whose RDP has no drive back end
/// (periscope-rdp's drive_backend), so Share a Folder and Shared Files
/// aren't offered there.
bool get rdpSharesFolder => !Platform.isWindows;

/// The folder a remote desktop sees as a drive, for moving files between
/// this device and the remote.
///
/// On a phone it is Periscope's own folder: Android does not let an app
/// share the rest of storage without an "all files" permission, and a
/// remote computer should not see a phone's photos anyway. Files go in and
/// out through the Shared Files panel. On a computer it is a Periscope
/// folder in Downloads, where a file manager can reach it too, unless the
/// user picked another in Settings.
Future<Directory> transferFolder(SettingsStore settings) async {
  final custom = settings.sharedFolderPath;
  if (custom != null && !Platform.isAndroid && Directory(custom).existsSync()) {
    return Directory(custom);
  }
  final Directory base;
  if (Platform.isAndroid || Platform.isIOS) {
    base = await getApplicationDocumentsDirectory();
  } else {
    base =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
  }
  final dir = Directory(
    '${base.path}${Platform.pathSeparator}${Platform.isAndroid ? 'Transfer' : 'Periscope'}',
  );
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

/// Where the remote finds the folder: Windows lists it under This PC as
/// "Periscope on {computer}", and `\\tsclient\Periscope` reaches it too.
const String transferDriveName = 'Periscope';
