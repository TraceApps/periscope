import 'dart:io';

/// Run as a Linux AppImage, installs a launcher entry and icon for Periscope
/// in the user's data folder.
///
/// On Wayland (KWin, Mutter) the taskbar and window switcher don't use a
/// window's own icon: they find the installed `.desktop` file whose name
/// matches the window's app ID and show its `Icon=`. A bare AppImage isn't
/// installed, so they found nothing and showed a generic one. The entry also
/// gives Periscope a normal launcher, and registers it for ssh://, vnc:// and
/// rdp:// links, with `Exec` pointing at this AppImage wherever it is.
///
/// Rewrites only what changed, and never fails startup. Does nothing except
/// in an AppImage.
Future<void> integrateAppImage({Map<String, String>? environment}) async {
  if (!Platform.isLinux) return;
  final env = environment ?? Platform.environment;
  final appImage = env['APPIMAGE']; // set only inside a running AppImage
  final appDir = env['APPDIR']; // where it is mounted
  final home = env['HOME'];
  if (appImage == null || appImage.isEmpty || home == null || home.isEmpty) {
    return;
  }
  const appId = 'app.periscope.remote';
  try {
    final data = (env['XDG_DATA_HOME']?.isNotEmpty ?? false)
        ? env['XDG_DATA_HOME']!
        : '$home/.local/share';

    // The icon, for Icon=app.periscope.remote to find in the theme.
    var iconChanged = false;
    final icon = File(
      '$appDir/usr/share/icons/hicolor/256x256/apps/$appId.png',
    );
    if (appDir != null && icon.existsSync()) {
      final target = File('$data/icons/hicolor/256x256/apps/$appId.png');
      // By content: a new icon can be the same size as the old one.
      final bytes = icon.readAsBytesSync();
      if (!target.existsSync() || !_same(target.readAsBytesSync(), bytes)) {
        target.parent.createSync(recursive: true);
        icon.copySync(target.path);
        iconChanged = true;
      }
    }

    // The launcher entry, pointing at this AppImage.
    final apps = Directory('$data/applications')..createSync(recursive: true);
    final entry = File('${apps.path}/$appId.desktop');
    final text =
        '[Desktop Entry]\n'
        'Type=Application\n'
        'Name=Periscope\n'
        'GenericName=Remote Desktop\n'
        'Comment=Connect to computers over RDP, VNC and SSH, and wake them up\n'
        'Exec="$appImage" %u\n'
        'Icon=$appId\n'
        'Terminal=false\n'
        'Categories=Network;RemoteAccess;\n'
        'Keywords=rdp;vnc;ssh;remote;desktop;terminal;sftp;wake;lan;\n'
        'StartupWMClass=$appId\n'
        'StartupNotify=true\n'
        'MimeType=x-scheme-handler/ssh;x-scheme-handler/vnc;x-scheme-handler/rdp;\n'
        'X-AppImage-Integrate=false\n';
    var changed = false;
    if (!entry.existsSync() || entry.readAsStringSync() != text) {
      entry.writeAsStringSync(text);
      changed = true;
    }

    // Entries left by the app ID Periscope had before, or by an AppImage
    // integrator: a second "Periscope" in the launcher, or one whose Exec
    // points at an AppImage that's gone.
    for (final e in apps.listSync()) {
      if (e is! File) continue;
      final name = e.path.split('/').last;
      final stale =
          name == 'app.periscope.periscope.desktop' ||
          (name != '$appId.desktop' &&
              name.toLowerCase().contains('appimagekit') &&
              name.contains('periscope'));
      if (stale) {
        try {
          e.deleteSync();
          changed = true;
        } catch (_) {}
      }
    }

    if (changed) {
      await Process.run('update-desktop-database', <String>[apps.path]);
    }
    if (iconChanged) {
      await Process.run('gtk-update-icon-cache', <String>[
        '-f',
        '-t',
        '$data/icons/hicolor',
      ]);
    }
  } catch (_) {
    // A nicety; never a reason for Periscope not to start.
  }
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
