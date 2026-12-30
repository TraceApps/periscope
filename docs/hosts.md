# Adding Hosts

A **host** is one way into one machine: its address, the protocol (RDP, VNC
or SSH), the port, and how to sign in. One computer often has more than one,
such as RDP for its desktop and SSH for a terminal; Periscope knows they're
the same machine when the address matches, and shares what it learns (the
MAC address for waking it, what it runs) between them. Not when the keys
say otherwise: two entries of one kind at the address (say SSH on port 22
and on 2222) trusted with different keys are two machines behind one
router, and then nothing learned there goes beyond its own entry. One
machine's several entries (SSH and RDP, an RDP server per screen, a VNC
display each) still share.

The sidebar has **Computers** (your hosts, and a server's computers once
you've signed in to one), **Sessions** and **Files**. Under you, at its foot,
are **Settings**, **Keyboard Shortcuts** and signing in to a Periscope Server
(then **Account**). On a phone these are four tabs: Computers, Sessions,
Files and **You**.

## The command bar

**Ctrl+K** opens the command bar from anywhere outside a session (in the web
console, **Ctrl+K** or **/**). Type a computer's name, part of its address or
one of its tags, and Enter connects to it. Put a word first to do something
else:

- **wake** kitchen: wake it.
- **files** media (or **browse**): its files.
- **page** garage (or **info**): a server computer's page.
- **share** studio: who it's shared with.
- **ssh**, **rdp**, **vnc** or **open** pi: connect, as with nothing first.

A word alone lists everything it can be done to ("wake" lists what's asleep
and can be woken). An address that matches nothing offers to connect to it
as typed (in the web console, to add it as a host). With nothing typed, the
bar lists what you used last and the places to go to. The arrows move
between lines, and Esc closes it. Ctrl+F still goes to the search on the
Computers screen.

## Add a host

**Add** on the Computers screen offers Add Computer (once you're signed in to
a server), Add Host, Import Hosts and Find on This Network. With nothing
listed yet, the screen shows those choices itself, with Quick Connect under
them. **Add Host** asks for:

- **Protocol**: SSH (a terminal, plus files and tunnels), SFTP (files only,
  for accounts with no shell, or a machine you use as a file server), RDP or
  VNC. The port fills in with the usual one (22, 3389, 5900); change it if
  the server listens elsewhere.
- **Address**: a hostname, an IP address, or a Tailscale name. Paste
  `jay@desk.example.com:2222` or `ssh://desk.example.com` and the app puts
  each part in its own field.
- **Username and password**: optional. Anything left empty is asked for when
  you connect. Passwords are kept in the system keychain, never in a file.
  Leaving the password empty while editing keeps the saved one; **Forget
  Saved Password** clears it when you save.
- **Group**: the section the Computers list shows it under ("Home", "Work",
  "Lab"). Tap a group's heading to fold it away; its **...** menu renames
  or ungroups it. A host's own menu has **Move to Group**, and on a
  computer you can drag a host onto a group's heading. Remmina's groups
  come across as groups when you import.
- **Tags**: labels to filter by, from the **Tags** menu above the list. A
  host has one group and up to 20 tags (more are refused, with why, not
  dropped). A tag is kept the same way everywhere (hosts and computers, the
  app and the web console): lower-case letters (with their accents and
  marks, so `हिन्दी` and `ห้องนั่งเล่น` stay as written), digits, dashes and
  dots, up to 40 characters, so "Home Lab" becomes `home-lab` as you add it
  and the one filter chip finds both.
- **Notes**: anything that helps tell your machines apart ("Living room PC,
  BIOS is F2"). The first line shows on the card, and search finds it. Notes
  aren't kept in the keychain, so they're no place for passwords.

The **This Host Only** section overrides app-wide settings, such as picture
quality or the remote keyboard layout, for this host alone.

Editing one of your RDP or VNC hosts while you're signed in to a server
shows a tip under Protocol: what Periscope Agent would add on that computer
(a sharper, faster picture, files, sound and chat, reached through your
server from anywhere), with **Add Agent** (Add Computer, for another
computer) and **Dismiss**, which hides it on this device for good. The web
console's editor has the same, per browser. It never shows in a session.

Closing the editor with something changed (Cancel, the X, Escape, a click
beside it, or the back gesture) asks **Discard Changes?** first, in the app and the web
console; in the web console, so do the browser's Back and Forward, going to
another page, and closing or reloading the tab. An address pasted with its
user, port or kind (`jay@desk.lan:2222`, `ssh://desk.lan`) goes into those
fields. **Delete Host** in the editor asks the same question as the card's
menu: its saved password, preview and port forwards go with it (and, when
your hosts show in the web console, it's deleted there too, as the question
says), and the question names any hosts that connect through it (a jump host) and any
hosts and computers that wake through it (Wake Through), which stop working
until they're changed.

## Quick Connect

To connect without saving anything, type an address in the search bar at
the top of the Computers screen and choose **Connect to** it.

## Links

Periscope opens `ssh://`, `vnc://` and `rdp://` links, such as
`ssh://jay@192.0.2.10` or Microsoft's `rdp://full%20address=s:desk:3389`
form. A link to a machine you've saved connects to it; any other link opens
in Quick Connect so you can check it first. On Android, links open
Periscope directly. On Linux, it offers itself for them once installed (set
the default in System Settings). On Windows, pick it for them under
**Settings > Apps > Default Apps > Periscope**.

## Find Hosts

**Find Hosts** (**Add > Find on This Network** on the Computers screen)
looks for SSH, RDP and VNC servers:

- **This Network** scans the network you're on.
- **Tailscale** lists your Tailscale devices, from the Tailscale client on a
  computer, or through a Tailscale **API Access Token** on a phone (Tailscale's
  access tokens last at most 90 days; **Forget Token** clears it).

Tap **Add** next to one to start a host from it. One you've saved already
says so ("Saved as Desk"), with its system's mark where Periscope
knows what it runs, and offers **Connect** instead.

## Import from other apps

Periscope reads:

- **`.rdp` files** from Windows' Remote Desktop and most RDP apps. On a
  phone, opening a `.rdp` file offers it to Periscope.
- **Remmina** profiles. On Linux, Periscope also finds the ones in Remmina's
  own folder.
- **aRDP and bVNC** exports (their settings XML).
- **SSH configs** (`~/.ssh/config`). On a computer, **Settings > Backup and Import >
  Import from SSH Config** reads yours directly, following its `Include`s,
  and can bring in the key files your hosts sign in with (a passphrase is
  asked once; a key you've already saved is reused). Each host comes with its
  user, port, port forwards and agent forwarding, resolved the way `ssh`
  resolves them, `Host *` defaults included. A `ProxyJump` naming another
  host becomes its **Connect Through**. Settings Periscope can't carry out,
  such as a `ProxyCommand` or a chain of jumps, are listed in the preview
  rather than dropped silently. A file that isn't UTF-8 (a Windows comment,
  say) is still read, one that can't be read is named, and a second `Host`
  for the same machine and account is merged into the first, port forwards
  and key included. A config picked on a phone comes without its keys, which stay on
  the computer.

- **Periscope host lists**, the JSON file the app's or the web console's
  **Export Hosts** saves.

**Settings > Backup and Import > Import Hosts** picks the files (on Linux,
**Import from Remmina** there brings in every connection saved in Remmina).
Import shows what it found before adding anything, and skips hosts you
already have. Passwords come along only from aRDP and bVNC exports (into
this device's keychain); Remmina keeps its own locked to the machine that
made them, so those hosts ask when you connect. A host that goes through a
[Remote Desktop Gateway](rdp.md#remote-desktop-gateway) keeps it.

**Export Hosts** (in the same place, and in the web console) saves your
hosts as a Periscope host list, to bring into the web console or another
device. It has no passwords, keys, jump hosts or tunnels; to keep
everything, use [Save a Backup File](security.md#backup-and-restore).

## The Computers list

**Computers** lists everything you can reach, as the web console does: your
hosts and, signed in to a Periscope Server, its computers, side by side in
your groups (a host's group and a computer's of the same name are one),
help sessions first and what others shared with you last (an admin sees
everyone else's computers too, under each person's name). The summary
counts them all: "11 computers, 5 online, 2 asleep".

**How a saved host's status is checked:** a host is Online when the port
it's opened with takes a connection (from this device in the app; from the
server in the web console, where its session will come from). A remote
desktop that isn't known to be Windows is pinged first and its port tried
only when the ping goes unanswered: KDE's RDP server, among others, starts
a screen-sharing session for anything that connects, so a status check
would fill that desktop's tray with sessions nobody opened. Hosts are
checked that way when the list opens (the app: **Settings > Connections >
Check Hosts Automatically**, on unless turned off; pull down or **Recheck All Hosts**
asks again, at the end of the filters, or under **More** on a phone, in
the app and the web console). Each minute while the list is showing, and when you come back
to it, they're checked again more gently: a ping where ping works, and the
port only when the ping can't tell (the address has never answered one, or
a host that was down answers again), since a knock on SSH every minute is
what sshguard and fail2ban in their stricter modes ban for. Where ping
can't run (on this device, or on the server for the web console), a remote
desktop that would be pinged first reads **Unknown** until the next Recheck
All rather than being knocked on each minute.
The server checks each address once a minute at most for everyone,
however many tabs and people have the list open, and Recheck All at most
once in fifteen seconds. Waiting for a host after **Wake**, its port is
tried each time: a machine answers ping seconds before its desktop or SSH
is ready. The server's own computers say for themselves whether they're
on.

- **Filters:** search, **Status** (All, Online, In Use, Asleep, Offline),
  **Kind** (Agent, RDP, VNC, SSH, SFTP) and **Tags**. The search box takes
  the web console's terms too: `tag:office`, `group:"Home Lab"`,
  `os:windows`, `owner:jay`, `status:asleep` (or `online`, `offline`,
  `in-use`, `shared`, `mine`, `help`) and `agent:old`; put `-` before one to
  turn it around. An address in it offers Quick Connect.
- **Add** offers **Add Computer** (installing Periscope, signed in to a
  server), **Add Host** (SSH, SFTP, RDP or VNC), **Import Hosts** and **Find on This
  Network**. **Help Someone** sits beside it when you're signed in.
- **Select** in a host's or a server computer's menu picks it; pick more
  with a tap (**Select All** takes every one shown), and a bar acts on them
  together: **Wake** (computers), **Move**, **Add Tag**, **Remove Tag**,
  **Update Agent** (computers, for admins), **Run Command** (computers you
  manage, see [Run Command](server.md#run-command)), and **Remove** for
  computers or **Delete** for hosts (pick only one kind to remove them), as
  on the web.
- A group's **Rename** renames it for your hosts and computers in it alike.
- Tap a server's computer to connect; asleep, it's woken first (if you
  manage it); off, its page opens. Its menu has **Share**, **Update Agent**
  and **Remove** too, as on the web.

- **View**, after Sort, picks how the list looks: **Grid** (cards with
  previews), **List** (rows with a thumbnail), **Compact** (one line per
  host, for a long list, with its status and **Connect** or **Wake**) or **Automatic** (a grid when there's room).
  It also turns previews and groups on or off; **Show Groups** off gives
  one list, sorted as chosen. Settings > Appearance has the same options.
- **Previews** show each desktop as you last saw it, and the picture shows
  the machine's state too: as it is when it's online, dimmed and tinted
  blue when it's asleep, and only its system's logo when it's off or there's
  no picture yet (or previews are off). Under it, the status in words, and
  the address; asleep, **Wake** takes the address's place. Under that,
  whose it is ("Shared by Alex", "Shared with 2 people") and its tags,
  wrapping onto more lines rather than cut off; tap a tag to show only
  what has it. The web console's cards look the same.
- **What it runs**: once Periscope knows a machine's operating system, its
  logo sits in the bottom-right corner of the preview and its name is on the
  card, and **Edit Host > System** shows the details (name, version, kernel
  and architecture). Periscope finds this out
  over SSH when there's a saved login for the machine (and the web console's
  terminal asks the same way once you're signed in), and otherwise from
  what the server says about itself. Routers and NAS boxes show their maker
  and model: ASUS, Ubiquiti, MikroTik, pfSense, OPNsense, Synology, QNAP,
  Firewalla, DD-WRT, and OpenWrt on TP-Link, NETGEAR, Linksys, GL.iNet and
  others.
- **Favorites** stay at the top. **Sort** by **Recently Used**, **Name**,
  **Online First** or **Order Added**; ties go by name, the same rule as
  the web console's.
- On a phone, Status and Tags are menus and Sort and View share one;
  **Clear Filters** shows whenever a filter is on. With eight tags or fewer,
  each is a chip under the filters. **Wake** at the top shows only when
  something can be woken; on a wide window, Wake-on-LAN opens as a dialog.
- An admin signed in to a server with no computers yet sees **Add This
  Computer**, as the web console's first page: the command for this
  computer, ready to copy, waiting for it to check in, then **Connect**.
- **Connected** shows on a card while a session to it is open, and its menu
  then offers **Go to Session** and **Disconnect**.
- **A card's menu** (the ⋮ button, a right-click, or a long press) has
  everything else: **Connect**, **Wake** (or **Set Up Wake-on-LAN**),
  **Files**, **Power**, **Port Forwards** (SSH), **Favorite**, **Move to
  Group**, **Select**, **Edit**, **Duplicate** (a copy that isn't a
  favorite, said as "Duplicated as …" with **Edit**), **Share** (signed in
  to a server), **Add to Home Screen** on Android, and **Delete**.
- **Shared with you:** a host someone shared through the server shows
  "Shared by Alex"; you connect with your own password, and **Save a Copy**
  in its menu makes it one of your own hosts on this device. Sharing hosts
  and whole groups is in
  [Hosts and the web terminal](server.md#hosts-and-the-web-terminal).
- **The same machine twice:** when a saved host is the same machine as one
  of the server's computers (by address, MAC address or name), the host's
  menu offers **Connect Through** the server (while that computer is on,
  from anywhere), and the computer's offers **Also Saved on This Device**.

On Android, the app icon's shortcuts list your recent hosts, and a Quick
Settings tile wakes a machine.

## Sessions

Each connection opens in a tab, so you can have several machines open and
switch between them. On a computer or an unfolded foldable, the sidebar's
top button (or Ctrl+B) opens it out to list your open sessions under
**Sessions**, one click from anywhere, and your favorite hosts, one click
to connect. Sessions stay connected while you use other apps; on Android a
notification shows what's open, with **Disconnect All**. If a connection
drops, Periscope reconnects on its own (**Settings > Connections >
Reconnect Automatically**). After **Power > Restart** on one of your
server's computers, the session waits for it instead, and connects again
once it's back ([Restart and Reconnect](wake.md#restart-and-reconnect)).

### Moving and Grouping Tabs

Drag a tab along the bar to move it. By touch, hold it for a moment first; a
swipe scrolls the bar.

To keep some together, right-click a tab (or hold it and let go) and choose
**New Group**, then give the group a name and a color. Other tabs join it with
**Add to** its name in the same menu, or by being dragged in among its tabs.

- **A click on a group's name** puts its tabs away, and another brings them back.
  The tab you're looking at stays in sight, and the sessions carry on either way.
- **Dragging the name** moves the whole group.
- **Its menu** has **Edit Group**, **Ungroup Tabs** and **Close Group**.

With the keyboard, **Shift+F10** opens the menu of the tab that's focused, with
**Move Left** and **Move Right**. A group lasts as long as it has a tab open.

The web console's terminal has the same tabs and groups.
