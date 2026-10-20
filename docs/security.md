# Security and backups

## What Periscope keeps, and where

- **Passwords, SSH keys and tokens** are kept by the system's own secure
  storage (the Android Keystore, the Secret Service on Linux, Windows' data
  protection), never in Periscope's plain files.
- **Hosts and settings** are in Periscope's app folder.
- **Trusted identities**: the RDP certificates and SSH host keys you've
  accepted, listed under **Settings > Security**, where you can forget one.

## Periscope Agent and Server

- **Every agent connection is encrypted end to end** (WebRTC's DTLS and
  SRTP) between your device and the computer. Each side has a lasting
  identity: the app pins the computer's the first time, as it does an RDP
  certificate, and the computer knows your device by its own.
- **Pairing** uses the six-digit code the computer shows for a key exchange
  (SPAKE2): the code never crosses the network, and a wrong guess learns
  nothing.
- **Relayed connections** pass through your server still encrypted; it
  can't see or change them.
- **Your server account** can have [two-step verification](server.md#two-step-verification).
- **The agent's settings page** answers only on the computer itself, and
  only to its own tray icon's link.
- **Help codes** (Help Someone) work once and for an hour, and guessing is
  limited; the person being helped needs no account, and is asked before
  anyone sees their screen. They can stop any file on its way, from the
  agent's tray menu or the phone. Sharing from the browser is watch-only
  by design: the page can't take control of anything, and it shares only
  the screen or window they pick, until they stop. **Periscope Help** (for
  control on Windows) installs nothing and changes no settings, runs only
  for the one help link it was downloaded with, asks before anyone
  connects, and ends when its window is closed. **Keep Periscope Agent**,
  offered when a browser help session ends, installs nothing unless the
  person chooses it (its install link runs out within the hour), what it
  installs asks every time before anyone connects, and Activity says the
  computer was kept after being helped. The link is appended to
  the program as your server hands it out: a copy carries only that link,
  and it still asks before anyone connects. A helper's session offers
  Connect to it only when your server says it was handed over from the
  person they're watching.
- **Block Keyboard and Mouse** is only for a computer's owner and admins
  (never through a share, never on a computer someone is being helped on),
  an admin can turn it off, and **Ctrl+Alt+Del** at the computer always
  gives them back. It ends when the viewer disconnects, and Activity
  records it.

## App lock

**Settings > Security > Lock Periscope** asks for a PIN (and, if you like,
your fingerprint or face) to open the app. **Lock After** chooses how long it
can be in the background first: immediately, 1, 5 or 15 minutes. Open
sessions keep running while it's locked, and on Android 13 and later Recent
Apps shows no picture of it.

A forgotten PIN can't be recovered. The only way back in is **Erase
Everything**, which removes all of Periscope's data from the device.

## Sync passphrase

The passphrase that locks your synced connections can be made for you:
**Generate a Strong One** in the sync passphrase box makes a 25-character key
(about 125 bits, no look-alike characters) to write down or keep in a password
manager. **Account > Synced Connections > Sync Passphrase** shows the one this device
holds, to copy, save to a file, or type on another device. Nobody, the server's
admins included, can reset it: without it the synced connections can't be opened
(the hosts you still have on a device are untouched).

## Backup and restore

**Settings > Backup and Import > Save a Backup File** saves your hosts, and
if you choose, their passwords, SSH keys and settings, to one file. Backups
are **always encrypted** with a password you pick (a host list is a map of
your machines). Keep that password safe: nobody can open the backup without
it, including you.

**On the server.** Signed in to a Periscope Server, **Synced Connections >
Sync to the Server** keeps the same encrypted copy there (locked with a **sync passphrase** you
choose, which the server and its admins never see), **Restore from the Server**
brings back the latest or one of the last five versions, and **Delete from the
Server** removes them. A new phone signs in, then restores.

**Keep in Sync Automatically** does that for you: after a change (a few
seconds later), when the app opens or comes back, and every ten minutes, the
app pulls what the server has, merges it with what's on the device and
pushes the result. It merges host by host: a host added, edited or deleted on
one device goes to the others, a delete holds unless another device edited that
host, and a host edited on two devices keeps the server's and asks you:
Account > Synced Connections shows "N Changes to Review", with what differs, and
you use this device's, use the server's, or keep both (this device's as "(this device)"). By default it carries hosts, their saved
passwords, SSH keys and snippets (you choose whether passwords and keys go);
the app's look, wake, session and terminal settings follow you too, the newest
choice winning (Sync App Settings, on by default; text size, folders, the app
lock and the signed-in account stay per device). See [the server's
guide](server.md#syncing-connections).

**Restore a Backup File** brings the hosts in on this or another device,
alongside what's there or replacing it. The app lock and the updater's
GitHub token are never included.
