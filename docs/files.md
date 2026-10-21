# Files

Periscope moves files four ways. Which to use depends on the machine:

| | Works with | Best for |
| --- | --- | --- |
| [Periscope Agent](#with-periscope-agent) | Computers with [Periscope Agent](agent.md) | Everything: browsing, drag and drop, copy and paste |
| [File browser](#file-browser) | Anything with SSH: Linux, Macs, Windows with OpenSSH | Browsing, and moving lots of files |
| [Copy and paste](#copy-and-paste-over-rdp) | Windows over RDP | A few files, right from the desktop |
| [Shared folder](#shared-folder) | Windows over RDP | A folder the remote sees as a drive |

## With Periscope Agent

A computer with [Periscope Agent](agent.md) moves files over the session's
own connection: no SSH, no shared folder, and it works through your
[Periscope Server](server.md) from anywhere.

- **Browse Files** (the session's menu) opens the computer's folders in the
  file browser below, over the session.
- **Send Files** sends files straight to the computer's Downloads folder,
  or to the folder you picked with **Send Files Here by Default** (the file
  browser's menu, in that folder). With **Choose Where to Send** on, it
  opens the computer's folders for you to pick one, with **Send Here**.
- **Drag and drop** (on a computer): drop files or folders on the session's
  picture and they're pasted where you drop them, in the folder window
  under the pointer or on the desktop.
- **Copy and paste:** copy files in your file manager (Linux or Windows) and
  paste them on the computer with its own Paste. Files copied on the
  computer paste in your file manager on Linux; otherwise a card offers to
  **Save** them.

The same all works in a browser: see [In a Browser](browser.md#files).

## Transfers

Every file on its way shows in **Transfers** (at the bottom of the file
browser) with how far it's come, and so do files dropped into a session or
saved from one, in their notice. **Cancel** stops one: nothing half-written
is left behind, here or on the other side. An upload over SFTP is written
beside its place and takes the name only once all of it has arrived, so a
stopped or failed one never leaves a cut-off file where the old one was.

The person at the other end can stop a transfer too: someone at a computer
with Periscope Agent (its tray menu, see
[Periscope Agent](agent.md#the-tray-icon-and-settings)), or a phone being
helped (see [Help Someone](server.md#help-someone)). It then says
**Stopped**, with "They stopped this transfer.", rather than Failed, in the
app, and for uploads in the web console's file browser (its downloads go to
the browser's own). A transfer that failed says
why when you point at (or long-press) its **Failed**.

## Where saved files go

**Settings > Remote Desktop > Files Folder** is where files saved from a
remote computer go, from RDP or Periscope Agent alike:

- **On a computer**, Periscope's folder in Downloads unless you pick
  another. It's also the folder RDP shares.
- **On a phone**, Downloads unless you pick a folder once; Android then
  lets Periscope keep saving into it.

**Choose Where to Save** asks for a place each time instead, and **Choose
Where to Send** does the same for files sent to a computer with Periscope
Agent.

## File browser

The **Files** tab lists every machine you can browse, once each, with the
file browsers you have open at the top. **Browse Files** is also in every
host's menu, in the RDP and VNC session menu, and on the terminal's toolbar. It connects over SFTP (part of SSH), so the
machine needs SSH turned on:

- **Linux**: install and start OpenSSH (`sshd`).
- **Mac**: System Settings > General > Sharing > **Remote Login**.
- **Windows**: Settings > System > Optional features > **OpenSSH Server**.

For an RDP or VNC host, Periscope uses a saved SSH host for the same
machine if there is one (at the same address, and not one whose key says
it's another machine behind the same router), and otherwise the same address on port 22 with the
host's own username and password.

**On a phone** you see the remote's files. Tap a file to save it to
**Downloads**; **Upload Files** sends files from the phone. Rename, delete
and new folders are in each file's menu.

**On a wide screen** (an unfolded foldable, a tablet, a computer) this
device's files sit beside the remote's, like FileZilla. Tap a file, or drag
it across, to copy it to the folder open on the other side; folders copy
with everything in them. Copies never overwrite: a name that's taken gets a
number. On a phone or tablet, "this device" is Periscope's own folder; use
**+** to bring files in and **Save to Downloads** to take them out.

Opened from a terminal, the browser starts in the folder the terminal is in.

The web console's file browser works the same way: **Refresh**, **Download**
in each file's menu, a row for each file in Transfers (sent, Failed or
Canceled, the rest of the queue still sent after one fails), and a folder
that won't open says so with **Try Again**.

## Copy and paste over RDP

With a **Windows** machine, files copy and paste like text:

- **Remote to here**: copy files or folders in Explorer.
  - On Linux they're on your clipboard straight away: paste them in your
    file manager. Nothing comes over until you paste, and then only what
    you pasted, so copying a big file to paste elsewhere on the remote costs
    nothing.
  - Elsewhere, a card appears saying what was copied; tap **Save**. On a
    phone they go to **Downloads**, keeping folders; on a computer, to
    Periscope's folder in Downloads.
- **Here to remote**: on a Linux or Windows computer, copy files or folders
  in your file manager and paste them in Explorer (Ctrl+V), or drag them
  onto the session: they're pasted where you drop them, into the folder
  window or onto the desktop under the pointer (dropped on a folder's icon,
  they go in the folder that window shows). Anywhere, **Send Files** in the session menu
  picks files to send; paste them in Explorer, or tap **Paste Now**.

KDE's Remote Desktop shares text only, and VNC has no file transfer; use the
file browser for those.

## Shared folder

**Share a Folder** (Settings > Remote Desktop, or per host) shows a folder
from this device to a Windows remote as a drive: it appears under This PC as
*Periscope on (your device)*, and at `\\tsclient\Periscope`. Files go in and
out through **Shared Files** in the session menu. On a computer the folder
is Periscope's folder in Downloads unless you choose another. (Periscope
on Windows can't share a folder yet.)
