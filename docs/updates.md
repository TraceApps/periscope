# Updates

Periscope checks for new releases and offers them from **Settings >
About**, under Updates.

- **Android** downloads the new APK and hands it to Android's installer. The
  first time, Android asks you to allow Periscope to install apps.
- **Linux** replaces the AppImage you're running and restarts it.
- **Windows** replaces its own folder (installed or portable) and restarts.

Your hosts, passwords, keys and settings are kept.

## Private releases

While Periscope's repository is private, the updater needs a GitHub token to
see releases. Create a fine-grained token with read access to the
repository's contents, then add it under **Settings > About > GitHub
Token**. It's stored in the system keychain and is never included in
backups.
