# Security and backups

## What Periscope keeps, and where

- **Passwords, SSH keys and tokens** are kept by the system's own secure
  storage (the Android Keystore, the Secret Service on Linux, Windows' data
  protection), never in Periscope's plain files.
- **Hosts and settings** are in Periscope's app folder.
- **Trusted identities**: the RDP certificates and SSH host keys you've
  accepted, listed under **Settings > Security**, where you can forget one.

## App lock

**Settings > Security > Lock Periscope** asks for a PIN (and, if you like,
your fingerprint or face) to open the app. **Lock After** chooses how long it
can be in the background first: immediately, 1, 5 or 15 minutes. Open
sessions keep running while it's locked, and on Android 13 and later Recent
Apps shows no picture of it.

A forgotten PIN can't be recovered. The only way back in is **Erase
Everything**, which removes all of Periscope's data from the device.

## Backup and restore

**Settings > Backup and Restore > Back Up Periscope** saves your hosts, and
if you choose, their passwords, SSH keys and settings, to one file. Backups
are **always encrypted** with a password you pick (a host list is a map of
your machines). Keep that password safe: nobody can open the backup without
it, including you.

**Restore From a Backup** brings the hosts in on this or another device,
alongside what's there or replacing it. The app lock and the updater's
GitHub token are never included.
