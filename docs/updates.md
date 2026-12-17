# Updates

Periscope checks for new releases and offers them from **Settings >
About**, under Updates. When a newer one is out, a card at the top of the app
says so, with **View**; closing it hides it for that version, and a dot stays
on Settings until it's installed.

- **Update Channel**: **Stable** offers only full releases; **Dev** offers
  the pre-release builds too (previews such as `1.0.0-preview.1`, and the
  dev test builds). Until you choose, a pre-release build follows **Dev** and a full release follows **Stable**, so a
  test build is always offered the next one. Choosing **Stable** on a test build
  waits for the next full release.
- **Automatic Update Checks** (on by default) and **How Often**: **Every
  Launch** (the default), **Daily** or **Weekly**. **Check for Updates** looks
  now.
- **Download & Install** fetches the file for this device and checks it
  against the size and SHA-256 checksum GitHub has for that release before
  anything installs it. A file that doesn't match is deleted and your
  current version kept.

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

## Periscope Agent and Periscope Server

The agent and the server don't update through the app. An admin updates
computers' agents from the server (**Deploy**, **Update All**: see
[Keeping agents up to date](server.md#keeping-agents-up-to-date)), and the
server is updated by pulling its new image
(see [Backups and updates](server.md#backups-and-updates)).

## Private Releases

Periscope's releases are public, so checking for and downloading updates
needs no GitHub account or token. **GitHub Token**, under Private Releases
in **Settings > About**, is only for releases GitHub won't show without
one; leave it empty. A token added there is stored in the system keychain
and never included in backups.
