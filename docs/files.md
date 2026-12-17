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
  computer paste in your file manager on Linux (up to 200 MB, fetched as
  you copy them, with how far along and **Cancel**); otherwise a card offers
  to **Save** them.
- **Printouts:** what a program on the computer prints to the printer named
  **Periscope** comes to you as a PDF, with **Save** and **Print** (see
  [Remote Printing](agent.md#remote-printing)).

The same all works in a browser: see [In a Browser](browser.md#files).

## Transfers

Every file on its way shows in **Transfers** (at the bottom of the file
browser) with how far it's come, files waiting their turn too (**Waiting**,
each with its own Cancel), and so do files dropped into a session, copied to
it or saved from one, in their notice ("Saving 2 of 5"), which stays until
they're through even when another notice shows for a moment. **Cancel**
stops one: nothing half-written is left behind, here or on the other side,
and a transfer that fails or loses its connection stops at both ends at
once. A disk here slower than the connection holds a computer with
Periscope Agent back rather than piling the file up in memory, in the app
as in the browser. Files picked while others are still going wait their turn and go to
the folder that was open when you picked them. An upload is written beside
its place under a hidden name (`.report.pdf.periscope-part`, never listed)
and takes the name only once all of it has arrived, so a stopped or failed
one never leaves a cut-off file where the old one was.

Leaving the file browser while files are on their way asks first (**Stop
Transfers?**); leaving stops them. In the web console, closing or reloading
the tab asks too (in the browser's own words), and a terminal's Files panel
keeps its transfers going while it's closed, until the session ends.

A folder copied across in the app's two-pane view is one transfer: its row
counts the files ("214 of 2,000", **Counting…** while it's still looking),
and its **Cancel** stops the whole folder, keeping the files that were
already through. Files in it that couldn't be copied are named when it
ends, and the rest still go. If the connection drops part way, it stops
there with **The connection was lost.**; one copied to this device and
canceled while it's still counting leaves no empty folders behind.

If the SSH connection drops while the app's file browser is open (the
device slept, the network changed, the server restarted), it says **The
connection was lost.** with **Reconnect**, which signs in again and comes
back to the folder you were in, as the web console's does.

The person at the other end can stop a transfer too: someone at a computer
with Periscope Agent (its tray menu, see
[Periscope Agent](agent.md#the-tray-icon-and-settings)), or a phone being
helped (see [Help Someone](server.md#help-someone)). It then says
**Stopped**, with "They stopped this transfer.", rather than Failed, in the
app, and for uploads in the web console's file browser (its downloads go to
the browser's own). A transfer that failed says
why when you point at (or long-press) its **Failed**.

## Sending a file that's already there

A file sent to a folder that already has one by its name is never replaced
without asking. **Replace or Keep Both?** offers **Skip** (leave it out),
**Keep Both** (send this one under a numbered name, `report (2).pdf`) and
**Replace**. When several of the files you picked are already there, tick
**Do the Same for the Rest** to answer once. The file browser asks this way
in the app, in the web console and in the browser viewer's Files panel.
Files picked or dropped while one question is open wait their turn, and a
name already on its way to that folder counts as there, so the same new
file sent twice is asked about too. On a Windows computer names are the
same whatever their capitals (`Report.pdf` is `report.pdf`), over SFTP
too.

## Where saved files go

**Settings > Remote Desktop > Files Folder** is where files saved from a
remote computer go, from RDP or Periscope Agent alike:

- **On a computer**, Periscope's folder in Downloads unless you pick
  another. It's also the folder RDP shares.
- **On a phone**, Downloads unless you pick a folder once; Android then
  lets Periscope keep saving into it.

**Choose Where to Save** asks for a place each time instead, and **Choose
Where to Send** does the same for files sent to a computer with Periscope
Agent. Saving never replaces what's already in the folder: a file or folder
by the same name is saved under a numbered one (`report (2).pdf`), and
**Cancel** removes only the part-saved copy.

Screenshots, recordings and saved printouts from a session go the same way: the Files Folder,
with a notice saying where, or a place you're asked for with **Choose Where
to Save** on. A recording that ends by itself (the connection dropped) is
never asked about: it goes to the Files Folder. Dismissing the question
after **Stop Recording** keeps the recording there too; a recording is never
deleted.

## File browser

The **Files** tab lists every machine you can browse, once each, in one
list (the server's computers, then your saved hosts), with the file browsers
you have open at the top. Each says how it's reached, or why it can't be
opened (**Offline**, or a computer that asks someone first). **Browse Files** is also in every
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

On a computer, files dragged in from your desktop onto the file browser are
sent to the folder open on the remote ("Drop to send to Desk"); folders are
left out (send the files in them). Names with `/` or `\` are refused, here and
in the web console.

**On a wide screen** (an unfolded foldable, a tablet, a computer) this
device's files sit beside the remote's, like FileZilla. Tap a file, or drag
it across, to copy it to the folder open on the other side; folders copy
with everything in them. A copy to this device never overwrites: a name
that's taken gets a number. A copy to the remote asks first (see
[Sending a file that's already there](#sending-a-file-thats-already-there)).
On a phone or tablet, "this device" is Periscope's own folder; use
**+** to bring files in and **Save to Downloads** to take them out.

Opened from a terminal, the browser starts in the folder the terminal is in.

The path along the top opens any folder on the way to this one (on a
Windows computer, starting from its drive). Where there's room, the list has
**Name**, **Size** and **Modified** columns: click one to sort by it, again
to turn it around; folders always come first. On a phone each row shows its
size and age under its name, and **Sort** is next to the path. The sort is
kept for next time. A linked folder (a shortcut to a folder elsewhere) has
its own folder icon, and each file the icon of its kind. Uploading, a
folder that's still loading keeps its list with a bar at the top, and
files dragged over the list show a dashed outline where they'll drop.

Renaming something, or making a folder, with a name that's already taken
is refused with "Something by that name is already there.", in the app,
the web console and the browser viewer. In a Windows folder a change of
capitals only (`report.pdf` to `Report.pdf`) is a rename and goes through.

The web console's file browser works the same way: titled **Files on**
the machine's name, **Refresh**, **Download** in each file's menu, a row for
each file in Transfers (sent, Failed or Canceled, the rest of the queue
still sent after one fails), "report.pdf sent to Desk." once they're
through, and a folder that won't open says so with **Try Again**. Connecting
shows its steps with **Cancel**; a host that can't be reached says
**Couldn't Connect** in plain words, with **Details**, **Try Again** and
**Wake and Connect**; and a connection that drops says so with
**Reconnect** and **Change Sign-In**, as the web terminal does. Uploads
through the web console go up to 100 MB each to a computer with Periscope
Agent (1 GB to a saved host over SFTP); a bigger file is marked Failed with
"Up to 100 MB at a time." before anything is sent.

A computer's **Files** in the web console opens its folders through the
server without opening its screen, for a computer that lets people in right
away and for people it's shared with who may use files (see
[Files in the browser](server.md#files-in-the-browser)). Each download,
upload and change made in the web console's file browser, a saved host's
included, is listed in **Activity**.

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
out through **Shared Files** in the session menu: **Add Files** puts them in
one at a time with how far along and **Cancel** (a canceled one leaves
nothing behind), the rest **Waiting** with their own Cancel, in the same
rows as the file browser's Transfers, as the web console's Send Files.
Adding a file whose name is already there asks first (**Skip**, **Keep
Both** or **Replace**). Each file has **Save a Copy** and **Delete**, which
asks first (**Delete File?**) and says why if it can't; **Refresh** looks
again for files the computer saved there. The web console's Shared Files
works the same way, with a folder the server makes for that one session:
only the person who opened the session can use it, it lists the files at
its top (not what the remote puts in subfolders), it takes up to 200 MB a
file and 1 GB in all, and it's deleted, with everything in it, when the
session ends. Save what you want to keep before you disconnect. On a
computer the folder
is Periscope's folder in Downloads unless you choose another. The Windows
app can't share a folder with a remote desktop, so it doesn't offer Share a
Folder or Shared Files (Settings says why); send files with Periscope Agent
or over SSH instead.
