# Updates

Periscope checks for new releases and offers them from **Settings >
About**, under Updates.

- **Android** downloads the new APK and hands it to Android's installer. The
  first time, Android asks you to allow Periscope to install apps.
- **Linux** replaces the AppImage you're running and restarts it. If
  Periscope can't write to the AppImage's folder, it says so: download the
  new version from the releases page instead.
- **Windows** unpacks the new version beside its own folder first (a damaged
  download or a folder it can't write next to is said then, and nothing
  changes), then swaps the two folders as it closes and restarts, keeping the
  installer's uninstaller so Settings > Apps can still remove it. If the swap
  can't happen (something still holds a file in the folder), or the new
  version closes as soon as it starts, the version you had is put back and
  started again, and Updates says what happened on the next start.

A download that goes a minute without a byte stops with Try Again rather than
waiting for good. Your hosts, passwords, keys and settings are kept.

## Private releases

While Periscope's repository is private, the updater needs a GitHub token to
see releases. Create a fine-grained token with read access to the
repository's contents, then add it under **Settings > About > GitHub
Token**. It's stored in the system keychain and is never included in
backups.
