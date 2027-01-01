# Troubleshooting

## Sending a log

Most problems are quickest to solve from a log:

1. **Settings > About > Diagnostics**, turn on **Diagnostic Logging**.
2. Make the problem happen again.
3. Back in Diagnostics, under **Logs**, open the session it happened in
   and **Copy**, **Save** or **Share** it (by email, message or any app).

Each session gets its own log (from the first tab you open until a little
after the last one closes), and the time between sessions gets one too.
Each is at most 256 KB: past that, its start and its newest lines are kept,
so a log is always small enough to paste whole into a message or an
issue. The logs record each step of every connection. They hold host
addresses but never passwords or keys, and stay on your device (the newest
20 sessions, a few MB at most) unless you share one. **Clear Logs** deletes
them.

## Windows and antivirus warnings

Periscope, Periscope Agent and Periscope Help aren't signed with a
code-signing certificate, so Windows and some antivirus programs don't
know them.

**The browser says a download isn't commonly downloaded, or Windows says
it protected the PC.** Microsoft Defender SmartScreen warns about programs
it hasn't seen much. In Edge, open the download's **...** menu and choose
**Keep**, then **Keep anyway** (other browsers ask much the same); when it
opens, choose **More info**, then **Run anyway**. Periscope Help warns every
time, since each download carries its own help link. The agent's install
command in PowerShell downloads the agent itself, so the browser's warning
doesn't come up there.

**An antivirus program flags Periscope or the agent.** Remote-access
programs are often flagged, because scammers misuse them, and an unsigned
one more so. Check the file is the released one
([Checking a download](install.md#checking-a-download)); the Windows agent
comes from your own server. Each release is checked with VirusTotal before
it's published. If yours still flags it, report it to
the antivirus vendor as a false positive (most have a form for that), and
open an issue with the antivirus program's name and what it said.

## RDP

**Connecting to a KDE (krdp) machine gets stuck before the desktop
appears.** krdp can wait for something from the client before it starts
drawing, especially when the machine's screens are asleep. Periscope nudges
it automatically; if it still sticks, move a finger on the screen, or back
out and connect again.

**"The server closed the connection right after sign-in" with KDE.** Set **Authentication** to **TLS Only**
in Edit Host, and check the username and password set in KDE's Remote
Desktop settings.

**A host can't have both a Remote Desktop Gateway and Connect Through.**
Choose one in Edit Host.

**Windows says the credentials didn't work.** Set **Authentication** to
**NLA**. For a Microsoft account, sign in with its email address
and the account password, not the PIN.

**A failed connection says what's wrong.** The app and the web console put
the computer's answer in words with the way forward: it requires NLA or
TLS (change **Authentication** in its settings), the username or password
was turned down, the password expired, the account is locked, turned off or
not allowed to use Remote Desktop, it only offers the older security layer
or Microsoft Entra sign-ins (neither of which Periscope uses), licensing, or
the Remote Desktop Gateway refused. **Details** has the protocol's own
words. None of these is tried again by itself: the same again gets the same
answer, and trying a turned-down password again can lock the account.

**The computer ended the session.** It says why in a sentence: someone else
connected to the PC ("Someone else connected to Desk, which ended this
session."), it was idle too long, its time limit ran out, the session was
signed out, an administrator ended it, or it was shutting down. **Details**
has the protocol's own words.

**"Periscope stopped this session after an internal error."** Something in
the session went wrong on this device (a message from the computer it
couldn't read, say). **Reconnect** starts it again; if it keeps happening,
send a log (see [Sending a log](#sending-a-log)).

## VNC

**A Mac says it needs a username.** Enter the Mac's own username and
password in Edit Host. See [VNC and Macs](vnc.md).

**UltraVNC's Windows sign-in (MS-Logon II)** protects the password only
weakly and doesn't encrypt the session. Use it on a network you trust, or
connect through an SSH host (Edit Host > Network > Connect Through).

**Accented letters, other scripts or emoji paste wrong over VNC.** The
server lacks the extended clipboard and takes Latin-1 only (see
[VNC](vnc.md)). An x11vnc built on libvncserver 0.9.14 or older drops such
text.

**Pasting into an x11vnc desktop right after connecting pastes what the
computer already had.** x11vnc ignores a viewer's clipboard for its first
15 seconds. Wait a moment and paste again.

**"Asks for a kind of sign-in Periscope doesn't support."** Some servers
only offer encrypted types (VeNCrypt, RealVNC's). Set a plain VNC password
on the server, or connect through SSH (Edit Host > Network).

## Periscope Agent

**Something's wrong and you're not at the computer.** On your server, open
the computer's page: turn on **Diagnostics > Detailed Logging**, try again,
then **Get Logs** and open the session it happened in. The log says what reached the computer (every few
seconds: how much input, and where the pointer went) and how the picture
and the network were doing.

**A pen draws without pressure, or works as a mouse.** Open the session's
More menu: **Pen Pressure** says why when the computer can't take a pen (an
agent from before it, a Linux agent without `/dev/uinput`, Windows before
1809), and turns it back on if it was turned off. The agent's log says at
start whether a pen goes as a pen ("pen: ready") or why not. On Linux, the
program has to take a drawing tablet's pressure (Krita and GIMP do; in GIMP,
set the "Periscope Pen" device to Screen in **Edit > Input Devices** if it
draws without it). If the pen lands on the wrong monitor, the desktop's
tablet settings map "Periscope Pen" to one screen: map it to the whole
desktop (all screens) instead. On a phone or tablet, a browser that reports
the pen as a finger sends it as touch: the app sends it as a pen.

**There's no Draw on the session's toolbar.** The computer can't show
strokes right now, so it isn't offered: an agent from before Draw (update it:
**Deploy > Update All**), or a Linux agent installed as the system service
with nobody signed in on a Wayland desktop (the sign-in screen has no
desktop the agent can draw on; once someone signs in and the agent runs in
their session, Draw is there). If the agent's log says "no layer at the
computer", the desktop refused its see-through window (no X server, or a
Wayland desktop with neither an overlay layer nor Xwayland); its reason is
on that line.

**Strokes on a Linux computer are solid and don't fade.** The X11 desktop has
no compositor, so no window can be see-through: the agent cuts its window to
the strokes' shape instead, and a stroke shows in full until it's gone.
Turn the desktop's compositor on (most desktops have one) for see-through,
fading strokes.

**The tray icon is blank.** Older agents drew a dark icon that disappears on
a dark panel; update the agent (on the server, **Deploy > Update All**).

**The Linux install says "No hardware video here".** Nothing is wrong and
the install carries on: most virtual machines have no VA-API, so the agent
encodes in software. With NVIDIA's own driver it says that it uses that
instead. If the
computer has a Wayland desktop and the install is for the **Whole
Computer**, the picture may still not come; see the next entry. Older agents
said "No VA display found" and "no GPU path: no VAAPI device" instead.

**"The GPU path isn't available, which reading the screen needs"** (newer
agents: "this computer's graphics driver can't read a Wayland screen").
The agent is installed for the **Whole Computer** on a Wayland desktop, and
it can't read that computer's display. A virtual machine with VMware's
display (VirtualBox's VMSVGA is the same) has this limit. NVIDIA's own driver
and other virtual machines (Proxmox, Unraid, virt-manager and others on QEMU
and KVM) need an agent newer than 1.0.0-preview.1; if a newer one still says
this with an NVIDIA card, please report it with what
`sudo /usr/local/libexec/periscope-agent/periscope-agent drm-info` prints. Install it with
**Just Me** instead: remove the computer from its page, with **Also
uninstall Periscope Agent from it** on, then **Add Computer**, **Linux**,
**Just Me**. That one goes through the desktop's own screen sharing.

**"… couldn't share its screen", or the picture never comes.** The computer
let you in but couldn't give its screen; **Details** has its reason. The
agent needs the desktop's remote desktop portal. On KDE Plasma, only one
program can control the desktop remotely at a time: if KDE's own Remote
Desktop (krdp) is running, the agent takes over when someone connects. The
first connection after installing may show a prompt on the computer asking
to allow screen sharing; allow it once and it's remembered. Other reasons:
no monitor; the share refused at the computer, or stopped there with the
desktop's own **Stop** ("sharing was stopped at the computer"); the desktop
not answering within 15 seconds (a minute while it asks someone there); no
session bus for the agent to reach the desktop through. The agent takes the
screen again the next time someone connects.

**The clipboard isn't shared.** The agent needs the desktop's data control
protocol, which KDE Plasma, Sway and Hyprland have and GNOME doesn't.
**Type Clipboard Text** in the session menu types what you copied instead.

**The picture is soft or the frame rate drops.** The agent keeps the
picture moving on a slow network by lowering the frame rate, then the size;
the signal icon turns gold and a note says so. Tap the icon for the
numbers. If the icon is red on a fast line and **Loss** is 0%, update the
agent and the server: older ones took a round trip that only wobbled (a
server behind an HTTPS tunnel or proxy) for a full network. The
agent's log has a "network: N kbit/s, was M" line each time it changes what
it sends. On the same network, check the computer's graphics card is AMD or
Intel (VA-API): without one the agent encodes in software (OpenH264),
which is slower at big sizes. The agent's log (`journalctl --user -u
periscope-agent`) says which it's using ("encoding in software" for
OpenH264).

**The app uses a lot of processor on a big picture.** In the Linux and
Windows app, check **Settings > Remote Desktop > Hardware Video Decoding** is
on, then **Show Performance**: it should say "hardware" beside the codec
("H.265, hardware"). Without it the app decodes in software, which is slower
at 4K. On Linux the app needs VA-API (AMD or Intel; NVIDIA with its VA-API
driver); without it, decoding stays in software and nothing else changes.

**The picture is black or frozen in the Linux app, while the browser shows
it.** Pictures go straight from the graphics card to the screen on Wayland.
If a graphics driver doesn't take that, start the app with
`PERISCOPE_ZERO_COPY=0` set to send them through memory as before, and send
the app's log (see [Sending a log](#sending-a-log)).

**Block Keyboard and Mouse isn't in the menu.** It's only for the computer's
owner and admins, with the agent installed as the service on Windows, or as
the system service on Linux with an X11 desktop (not on Wayland), and never
on a computer someone is being helped on. An admin may also have turned it off in
**Server > Features**. If it's blocked and you need it back at the computer,
press **Ctrl+Alt+Del**.

**Privacy Mode is grayed in the menu.** The menu says why. It's for the
computer's owner and admins, on Windows 10 (version 2004) and later with the
agent installed as the service, and never on a computer someone is being
helped on; an admin may have turned it off in **Server > Features**; an
older agent needs updating first. It isn't on Linux: X11 can't leave a
window out of the picture, so the page would hide the desktop from you too.
If it's on and you're at the
computer, press **Ctrl+Alt+Del**: it ends and the computer locks.

**Privacy Mode: limits worth knowing.** A few things at the computer stay
outside the page:
- **The pointer:** Windows draws the mouse pointer above every window
  (the graphics card's own pointer), so it shows over the page, moving
  where you move it. Nothing under it shows.
- **Windows' own bands:** the Start menu, search and some of
  Windows' own pop-ups sit in a band above every program's windows that
  only signed programs may use. Periscope Agent isn't code-signed, so
  if one of those opens while Privacy Mode is on it can show above the page
  for as long as it stays open.
- **Ending by force:** if the agent is killed outright, its page goes with
  it; the service notices at once and locks the computer, a fraction of a
  second later.

**Netflix (or another streaming service) plays as a black box.** Those
services protect their video, and the computer then hands any screen
capture a black area where the video plays, while the rest of the screen
shows as usual. It's the service's copy protection working as intended, the
same for screen recorders and other remote desktop apps, and Periscope
doesn't get around it. Watch it in the service's own app on the device
you're holding instead.

**"Another device connected to …"** On a computer with an older
agent, someone (or another of your devices, or another tab of
this browser) connected to the same computer and chose to take it over; one
connection at a time is shown the screen there. The session that was taken
over never takes it back by itself: **Connect Here** does, when you mean it,
and the other one is then told the same way.

**"… Is In Use"** when you connect. Someone else is connected. With a
current agent you're offered **Join**, to watch beside them (and **Take
Over** for the computer's owner and admins), and nobody is disconnected;
see [Together](#together-several-people-on-one-computer). An older agent
takes one person at a time, so connecting ends their session, and you're
asked first (**Connect Anyway** or **Cancel**); a second tab of the same
browser asks **Use This Tab** there. The web console asks before it opens
the tab, and Connect there brings forward a tab already showing that
computer instead of opening a second.

**"… didn't let this browser in"** (or this device). Someone at the
computer (or the phone) said no, or didn't answer in time. Nothing is
asked again by itself: **Try Again** asks once more.

**It asks about a device every time.** Pair it: **Pair This Device** in the
app, then type the code the computer shows. Or turn off **Ask Every Time**
in the agent's settings (its tray icon).

**The chat card opens in the middle of the screen or behind other
windows.** Wayland desktops place and stack windows themselves. On KDE
Plasma the agent asks KWin to place it, and on GNOME it opens through
Xwayland, which lets it ask; other Wayland desktops (Sway, Hyprland and the
like) may put it anywhere, so a notification also comes for each message
there. Without Xwayland on GNOME, the same is true. With the agent
installed as the service on Windows, the card comes from the tray icon:
if the icon isn't running (it was quit), messages are notifications.

**Uninstalling the service says it couldn't be removed.** Nothing else was
undone, so the service still runs. Remove it at the computer with `sudo
periscope-agent uninstall-service` (Linux), or `periscope-agent
uninstall-service` from an administrator's prompt (Windows).

**A Linux service's update fails with "Read-only file system".** It was
installed by a much older agent, which can't update itself.
Run the install command from **Add Computer** on it once (or `sudo
periscope-agent install-service` with the new agent); later updates work.
See [Keeping agents up to date](server.md#keeping-agents-up-to-date).

**The web console shows a computer Asleep while it's on** (its saved host,
reached over the network, shows it online). Its agent lost the server while
the computer woke and didn't connect again; a current agent gives up
on a connection that stops answering within seconds and tries again. Restart
the agent (or the computer) once, so it connects, then update it (on the
server, **Deploy > Update All**).

**An agent stops connecting, and its log says the server "doesn't know this
computer any more".** The server answered it as if the computer had been
removed. If it's still listed there, a sign-in proxy in front of the server
(Authelia, Authentik, Cloudflare Access) answered instead, and the agent
stopped trying. Take the login page off Periscope Server (see
[No login page in front of it](server.md#no-login-page-in-front-of-it)), then
restart the agent.

**An install command says "This computer is on this server already".** The
computer is in your list, and the agent running the command couldn't show
it's that same computer (an agent from before it could prove that; a server
never gives a listed computer's place to a link alone). Update the agent
from **Deploy** and run the command again, or remove the computer from
**Computers** and add it as new. If it says the computer's clock is more than
a day off, set the clock and run it again. The computer stays connected as it
was either way.

**An agent can't join a server on a private certificate authority.** The
agent trusts only the public certificate authorities it carries, not the
computer's own list, so a certificate from your own authority (or a
self-signed one) is refused. Give the server a certificate from a public
authority (Caddy and most reverse proxies get one from Let's Encrypt by
themselves).

**On a Linux computer with firewalld or ufw, sessions go through the
relay** on the same network. Those firewalls drop UDP that comes in unasked,
as Windows Firewall does, and the agent doesn't open them for itself, so a
session uses the slower relay. It works; to connect straight across, let in
UDP from your own network (in firewalld, add your network to the `trusted`
zone; in ufw, `sudo ufw allow from <your network> proto udp`).

**The Linux system service shows a black or empty sign-in screen on
NVIDIA's own driver.** Agents up to 1.0.0-preview.1 can't read a Wayland
screen there, before or after signing in; update the agent. Newer ones read
it through NVIDIA's driver, which works on a signed-in KDE Plasma desktop but
isn't tried on a sign-in screen yet. If it still fails, use **Just Me**, which can't show the sign-in screen, and
please report it (see "this computer's graphics driver can't read a Wayland
screen" above).

**On Windows with the service, the tray icon has no One-Time Code... or
Uninstall....** Those belong to the service there: use the agent's settings
page (administrators only) or run `periscope-agent code` in an
administrator's terminal.

**Where the Linux service keeps its log and settings.** Its log is in
`journalctl -u periscope-agent-system`, and its environment (such as
`PERISCOPE_X11_DISPLAY`) in `/var/lib/periscope-agent/environment`.

**Leave a Note isn't offered.** It isn't on a phone or browser being
helped, or on a computer that's only here for a help session. The agent
running as the Linux system service with nobody signed in has no desktop to
show a note on, so it isn't offered there either; once someone signs in, it
is. An older agent says "Update the agent on Desk for notes."

**A note I left hasn't shown.** It shows only once nobody's connected to
the computer, and only to someone signed in at it: Notes Left on the
computer's page says **Waiting** until the agent has it and **Delivered**
once it has. A computer that's off or asleep gets it when it's back. A
note the computer doesn't take within 30 days is deleted. The agent
running as the Linux system service, with nobody signed in, can't show
one, and an older agent needs updating first.

**Power says a Windows PC can't go to sleep** ("its system says it has no
way to"). Many newer laptops and some desktops have only Modern Standby,
which leaves no sleep a program can ask for. Restart and Shut Down still
work. This is built but hasn't been tried on such a PC.

**Follow Remote Window Focus is off and says the computer doesn't say which
window is in use.** On Linux with Wayland, programs aren't told which window
is in use, so only Follow Remote Cursor works there. On X11 the window
manager says it (`_NET_ACTIVE_WINDOW`); a bare X server with no window
manager doesn't. Neither works while the Linux service reads the screen
straight from the graphics card (a Wayland sign-in screen).

**Follow Remote Cursor doesn't move the picture.** It works with one monitor
shown (not All Monitors) and, with several people on, only for whoever's in
control. After you pick a monitor yourself it waits 3 seconds, or until you
move the computer's pointer from the picture (drawing doesn't count), and the pointer has to stay on the other
monitor for a moment.

## The app

**The helper's drawing doesn't show on an Android phone being helped.**
Drawing over other apps needs **Display Over Other Apps** for Periscope (the
app asks with **Allow Display Over Other Apps** when the helper connects; or
in Settings > Apps > Periscope). On Android 13 and later a sideloaded app's
setting may be restricted: open Periscope in Settings > Apps, tap the menu and
choose **Allow restricted settings** first. With remote control on, the
strokes show without it. Android's own Settings app hides every app's drawing
while it's in front (Android does this to keep settings from being covered); the
strokes come back over any other app.

**Saving a host asks "Save Without the Password?"** (Linux). There's no
system keychain to keep it in: desktops such as i3, sway or Hyprland may run
none. Install and start GNOME Keyring or KWallet, then save the password
again. Until then Quick Connect still connects with the password you type.
If the app lock says "The system keychain is locked or unavailable", unlock
or start the keychain and try again; the try doesn't count as a wrong PIN.
See [Security and backups](security.md#what-periscope-keeps-and-where).

**Signing in says the server's certificate isn't trusted.** The server's
HTTPS certificate is self-signed, expired or for another name. Give it a
certificate from a public authority (Caddy and most reverse proxies get one
from Let's Encrypt by themselves), or use its `http://` address on your own
network. An `https://` address on a server that doesn't speak HTTPS says to
use `http://`.

**Syncing says to update the Periscope app.** The server was restored from a
backup, or someone used **Delete from the Server**, and an older
app can't sync to it without undoing that. Update the app on every
device; update them before restoring a server.

**A tablet's touchpad or mouse only clicks after a finger drag.** An older
app took a keyboard cover's touchpad (such as
Samsung's Book Cover Keyboard), and mice that Android reports as a finger,
for a finger. Update the app: they now point and click as a mouse.

**A chat message brings no notification.** The notification comes only
while Periscope isn't in front, and never while the chat is open in front.
If none shows, Periscope's notifications are off in your system's settings
(Windows: **Settings > System > Notifications**; Android: the app's
notification settings), or Do Not Disturb is on, which on Windows keeps
them in the notification center without a banner. On Linux the desktop
needs a notification service (KDE Plasma and GNOME have one; i3, sway or
Hyprland need one such as mako or dunst). The chime and the badge on
**Chat** come either way.

**The Linux AppImage doesn't start on an older system.** It needs glibc
2.39 or later: Ubuntu 24.04, Debian 13, Fedora 40, Raspberry Pi OS on
Debian 13, or newer. On Debian 12, Ubuntu 22.04 or Raspberry Pi OS Bookworm,
use Periscope from the browser (your server's web console), or upgrade the
system.

**Round trip in Performance is empty in the Windows app** (RDP and VNC).
The app reads the network's round trip from the system only on Android and
Linux.

**On the same network, a browser sharing its screen (Share My Screen) comes
through the relay** in the app. A browser hides its address behind a
`.local` name, which the app can't use, so it goes through your server. It
works, a little slower than straight across.

**"The sync passphrase was changed on …"** Another device used **Change Sync
Passphrase**. Turn syncing off and on again on this device with the new
passphrase.

## Periscope Server

**The image won't run on a Raspberry Pi or another ARM machine** (Docker
says there's no matching manifest for `linux/arm64`, or "exec format
error"). The server image is built for x86_64 (amd64) machines only.

**The server won't start: "unable to open database file".** The data folder
isn't writable by the server's user. The image takes the folder over on
start; if you run it with compose's `user:` instead of `PUID`/`PGID`, the
folder must already belong to that user.

**The server won't start: "was made by a newer Periscope Server".** An
older server was started on data a newer one has already changed (an image
tag set back, an old build started in the same folder). It stops without
touching anything. Run the newer version again. To stay on the older one
you need the data from before the update, and since nothing is running,
**Restore** can't do it: stop the server, move `periscope.db`,
`periscope.db-wal` and `periscope.db-shm` out of the data folder, and put a
backup from before the update in their place, unpacked and named
`periscope.db` (`gunzip -c periscope-<date>-<time>.db.gz > periscope.db`).
The automatic backups are in the `backups` folder of the data folder, or
wherever `PERISCOPE_BACKUP_PATH` points; one ending in `.age` was locked
with a passphrase: `age -d` it first.

**An Activity export: limits worth knowing.** It holds what Activity keeps,
90 days, and Activity shows only to admins (a computer's owner exports only
that computer's History, without addresses). An export that went through
fine but opened oddly in a spreadsheet: a name or command starting with `=`,
`+`, `-` or `@` shows an apostrophe in front on purpose, so it can't run as a
formula; the JSON file has it as it was. A member on an older
server is told to update it: it let only admins read Activity.

**Email or alert settings from the environment seem ignored.** The
environment takes over each card only when its main variable is set:
`PERISCOPE_SMTP_HOST` for email, `PERISCOPE_ALERT_WEBHOOK` for alerts. Without
it, the other `PERISCOPE_SMTP_*` or `PERISCOPE_ALERT_*` variables are ignored
and the card's own saved settings count. So alerts by email alone can't come
from the environment: set them up in **Server > Notifications** instead.

**Connections from outside are slow.** Where the two ends can't reach each
other directly and the relay has no UDP port, a session goes through the
server over HTTPS (Session Info says **Through the server's relay, over
HTTPS**; see [Connections: direct or relayed](server.md#connections-direct-or-relayed)).
That works anywhere the web page does, a Cloudflare Tunnel included, but it's
the slowest way. For a faster relay, forward the UDP port (28740 by default)
to the server and set `PERISCOPE_RELAY_ADDRESS`; **Server > Connection** then
shows the relay as on. A Cloudflare Tunnel carries the web page and the HTTPS
relay, not UDP.

**"Through the server's relay" on the same network as the computer.** The
relay is your Periscope Server's own (not a third party's), and a session
uses it only when no direct path works; the stats say so, and that a direct
path would be faster. A browser hides its own address on the local network,
so the computer can't reach out to it first, and Windows Firewall drops what
comes in unasked: the service adds rules for its program each time it starts
(**Periscope Agent (UDP)** on any network, **(TCP)** on private and work
networks). An older agent doesn't: update it, or restart
the service. A firewall of your own (a security suite) needs the same: let
`C:\Program Files\Periscope Agent\periscope-agent.exe` take incoming UDP.

**Pulling the image fails with "unauthorized" or "denied".** The image
needs no sign-in, but Docker sends any it has saved for `ghcr.io`, and an
old one (an expired token, say) is turned down with this error: run `docker
logout ghcr.io` on the server and pull again. Check the image's name too
(`ghcr.io/traceapps/periscope-server`).

**Locked out by two-step verification.** Use one of your recovery codes
(**Use a Recovery Code** on the sign-in page). If you have none, another
admin can turn it off for you in **People**. With no other admin, whoever
runs the server makes a reset link on its machine:
`periscope-server reset-password <username> --two-step-off` (see
[Locked out](server.md#locked-out)).

**The only admin forgot their password.** **Forgot Password?** sends a
reset link when the server can send email. Without email, run
`periscope-server reset-password <username>` on the server's machine (see
[Locked out](server.md#locked-out)).

**"You have 20 terminals and file sessions open."** Each person can have 20
web terminals and file sessions open at once. Close one (or a tab that has
one) to open another.

**The container never shows as healthy.** `docker ps` shows the server
healthy once it answers on its own machine, after up to two minutes for a
database upgrade or a restore. If it stays unhealthy, `docker logs
periscope` says why it didn't start.

## In a browser

**The help page has no Share My Screen,** or says it needs a secure
address. Browsers share a screen only from an `https://` page (or the
server's own machine), and only on a computer: send the person your
server's `https://` address. Phone browsers can't share a screen at all;
an Android phone uses the Periscope app (**Get Periscope** on the same
page), and an iPhone or iPad can't be helped. On a Chromebook the page
offers only Share My Screen: Periscope Help and the Linux command don't run
on ChromeOS.

**The browser says Periscope Help isn't commonly downloaded, or Windows
says it protected the PC.** Periscope Help isn't signed, so Microsoft
Defender SmartScreen doesn't know it (see
[Windows and antivirus warnings](#windows-and-antivirus-warnings)). In Edge, the person opens the
download's **...** menu and chooses **Keep**, then **Keep anyway** (other
browsers ask much the same); when it opens, Windows may show **Windows
protected your PC**: **More info**, then **Run anyway**. If their computer's
settings don't allow that (a work PC, say), they can still share their
screen from the browser for you to watch.

**The helper's drawing shows only in the Share My Screen page.** A browser
page can't draw over other windows, so when you share your screen from the
browser, what the helper draws shows on the help page itself (it says so),
not over the window you're showing. Periscope Help (or the Periscope app on
Android) shows it over everything.

**Periscope Help's question doesn't show.** On a computer that's just been
set up, Windows' own "You're almost done setting up your PC" screen covers
everything, the question included; it counts as No after a minute. The
person chooses **Remind me in 3 days** (or finishes it), and you connect
again.

**Periscope Help says the link has been used or has run out.** Each
download works for one help session, within the hour. Make a new code with
**Help Someone**; someone already sharing their screen with you can press
**Let (your name) Control This Computer** again for a fresh one.

**A Session Report has no chat or log.** The computer's agent sends them
as the help session ends (see [Session Reports](server.md#session-reports)).
The report says why they're missing: the session is still going, the part
is on its way, the agent closed without sending it (a crash, or the process
killed: nothing is sent then), or the agent is older than this server. A
phone or browser being helped never sends them. The log is still on the
computer for that session: Periscope Help on Windows keeps one file per
session, `%TEMP%\periscope-help-YYYYMMDD-HHMMSS.log` (the time is UTC), and
so does the Linux command in `/tmp`; when the Linux command fails, it keeps
its whole log and says where ("The whole log is kept in ...").

**Someone sharing from a browser doesn't see where you point.** The ring
shows on the help page itself, so it's seen when that page is in view.
**Pop Out** (Chrome and Edge) keeps it in a small window over their other
apps; in Firefox and Safari, ask them to keep the page beside what they
share.

**"This browser kept the page from reaching (the computer) on your local
network."** Chrome, Edge and other Chromium browsers keep a page on a
public address (your server through a Cloudflare Tunnel, say) from reaching
computers on your home network until you allow it. Choose **Allow** if the
browser asks, or turn on **Local Network Access** in the site's settings
(the icon at the left of the address bar), then **Try Again**. The
Periscope app connects without it.

**No sound.** Browsers hold back sound until you've touched or clicked the
page; your first tap turns it on. **More > Unmute** if it's muted.

**No notification for a chat message.** The browser shows one only once
you've allowed it (it asks the first time you send a message), and only on
an `https://` page (or the server's own machine). If you chose Block, allow
notifications for the site in the browser's site settings. The chime comes
either way.

**The clipboard doesn't work.** Browsers allow clipboard access only on
HTTPS pages: use your server's `https://` address rather than a plain
`http://` one.

**The picture froze after switching monitors** on a phone. Some phones'
video decoders stop when the picture changes size; the viewer notices and
reconnects by itself within a few seconds. Updating the agent and server
makes switching instant.

**Uploading from the web console's Files says "The computer didn't finish
writing it."** on a slow link to the computer. The server gives the
computer about a minute plus a second for each MB, so a big file over a
link slower than about 0.6 MB a second runs out of time. Connect to the
computer and use **Send Files**, or use the app.

**"Up to 100 MB at a time."** The web console's Files sends up to 100 MB a
file to a computer with Periscope Agent (1 GB to a saved host over SFTP).
For a bigger file, connect to the computer and use **Send Files** or drop it
on the picture, or use the app's Files.

**Files on a computer that asks first.** The web console's Files doesn't
open a computer set to ask someone there before letting people in ("asks
someone there to allow each connection"), since it would skip that
question. Connect to it, then use **Browse Files** in the session.

**"That's more than Shared Files can hold."** Shared Files in the web
console's remote desktop takes up to 200 MB a file and 1 GB in all for one
session. Send bigger files over SSH with Files, or with Periscope Agent's
Send Files. Its folder is deleted when the session ends, so save what you
want to keep before you disconnect.

**The web console's terminal and desktops don't use Connect Through, port
forwards or agent forwarding.** Those stay in the app; the web console
connects from the server straight to the host's address.

## Wake-on-LAN

**Nothing happens when I wake it.** Check the machine's firmware and network
card settings in [Wake-on-LAN](wake.md). From outside its network, a
**Wake Through** host is needed. Whether a computer wakes at all depends on
its board and its network settings: some don't from every state (a full shut
down, say), whatever is sent.

**Periscope can't find the MAC address.** See the list of ways it looks, in
[Wake-on-LAN](wake.md#mac-addresses); **Set Up Wake-on-LAN** lets you enter
it.

## Restart and Safe Mode

**The session waited 5 minutes, then said the computer hasn't come back.**
Periscope waits that long for a new start. A computer that takes longer
(installing updates as it restarts, checking a disk), or that stops before
Windows or its system loads (a BitLocker recovery screen, a boot menu, a
firmware prompt), needs someone at it, or **Reconnect** once it's up. The
computer's card and page say when it's back. A Linux computer comes back to
the sign-in screen only with the agent installed as the system service;
installed for one person, it comes back once that person signs in.

**Restart in Safe Mode isn't in Power.** It's only for a Windows computer
with Periscope Agent installed as the service, which Windows starts in Safe
Mode. Installed for one person, **Upgrade to Full Access** on its page makes
it the service. Linux and Macs have no Safe Mode.

**I can't sign in to Windows in Safe Mode.** Safe Mode doesn't take a PIN,
fingerprint or face: sign in with the account's password (for a Microsoft
account, its Microsoft password).

**The computer didn't come back from Safe Mode.** Safe Mode with Networking
often has no Wi-Fi (many Wi-Fi drivers don't load), so a computer on Wi-Fi
may not reach the server until it restarts normally; a wired connection is
safest. Its next start is normal again by itself: restarting it at the
computer (or switching it off and on) brings it back to normal Windows, and
to Periscope. Graphics drivers aren't loaded in Safe Mode either, so the
picture comes from Windows' basic display at a fixed size, and Windows turns
Media Foundation off there: the agent encodes in software (OpenH264), which
is slower but shows the sign-in screen and the desktop.

## Run Command

**Run Command isn't there.** It's only for a computer's owner and admins,
and not on a computer that's only here for a help session. If an admin
turned it off in **Server > Features**, it's gone for everyone. A computer
with an older agent shows it grayed out with "Update the
agent on Desk to run commands."; one where **Allow Run Command** is off in
the agent's settings says so.

**It says Timed Out, but the command should have finished.** Nothing can be
typed into a command (its input is closed), so one that asks a question
(`sudo` asking for a password, an installer asking to confirm) waits until
the time limit and is stopped there. Give it what it needs on the command
line (`-y`, `--quiet`, `-Confirm:$false`), or run it as **The Agent's
Account**, which on a service is already SYSTEM or root.

**It says Nobody Signed In.** **The Signed-In User** runs it as whoever is
signed in at the computer's screen (on Windows, the console session; on
Linux, the person on the active seat). A computer at the sign-in screen, or
used only over remote sessions of its own, has nobody there; use **The
Agent's Account** instead.

**The output stops partway, with "Output cut at 256 KB."** Each computer's
output is kept to its first 256 KB. Write a long output to a file there
and fetch it with **Files**, or narrow it (`| tail -n 200`,
`| Select-Object -Last 200`).

**A PowerShell command prints oddly or not at all.** It runs as
`powershell.exe -NoProfile -NonInteractive`, so a profile's aliases and
modules aren't loaded, and anything that opens a window or waits for input
won't work. It's Windows PowerShell 5.1 (`pwsh` can be called from it).
Output is UTF-8, and errors come out as their message alone among what it
prints, in order. The exit code is `exit N`'s, or the last program's.

**Connection Lost.** The computer stopped answering while it ran (it went
offline, restarted, or the server restarted) and didn't report how it ended
within 30 seconds of its time limit. What it printed before then is kept.
What it started may still have finished at the computer.

## Recordings

**A session isn't in Recordings.** It shows once everyone has left the
computer and the agent has sent it, which waits while anyone is connected
(the list says "Arriving from the computer, 40%" meanwhile). Check that
**Server > Features > Record Sessions** is on, that it wasn't a help session
(those aren't recorded), and that the computer's agent is up to date:
an older one isn't recorded, and Activity says "A session on Desk
wasn't recorded: its agent is older." A computer that's offline sends its
recordings when it's back, from where it stopped (within a week of Record
Sessions being turned off, if it was). A recording that hasn't finished
arriving a week after it began is removed. You see a computer's recordings
only as an admin or its owner, and only those made while it was yours.

**A recording is cut short.** "the computer restarted or its agent stopped"
keeps what was written up to a second or two before; "the computer's disk
was full" stops recording there and the session goes on. A recording that
can't be sent within the server's **Most Space** is dropped first by the
server's limits, oldest first; one bigger than half of Most Space (one
computer's share) is refused. The agent keeps its waiting recordings in its
data folder (`recordings`, next to its settings: `/var/lib/periscope-agent`
for the Linux system service, `~/.config/periscope-agent` run as yourself,
`C:\ProgramData\Periscope Agent` on Windows), at most 20 GB and less on a
disk running out of room; one dropped there shows as "Removed unsent".

**A computer's recordings go first.** Once recordings take more than Most
Space, a computer holding more than half of it loses its own oldest first;
Activity names the computers each time ("3 recordings of Desk removed to
keep recordings within 10 GB"). Raise Most Space, or lower Keep For.

**A name says "(unconfirmed)".** That person connected straight to the
computer (on its network, with its password, or by a share link), not
through this server, so only the computer says who they were.

**The app's player stops partway.** Its link works while the player keeps
asking for the recording, and stops 10 minutes after it last did (a long
pause), after 6 hours, or when you sign out. Press Play again.

**The browser won't play a recording.** Recordings of H.265 sessions play
only where the browser can decode H.265 (Safari, and Chrome or Edge with
hardware that does it); the page says so and offers **Download**. The app
opens recordings in the device's own player: install one (VLC, mpv) if
nothing opens them.

**The server is filling up.** Lower **Keep For** or **Most Space** under
Record Sessions; the oldest go at once. The recordings are in the server's
data folder, `recordings/` (`/data/recordings` in Docker).

**Remote desktops, SSH and help sessions aren't in Recordings.** Only
sessions with a computer's Periscope Agent are recorded on the server. RDP,
VNC and SSH sessions aren't, and a help session's record is its
[Session Report](server.md#session-reports). To keep a copy of a remote
desktop yourself, use **Record Session** in the session's More menu, which
saves it on your own device.

## Remote Printing

**Remote Printing is grayed out.** More says why: "Update the agent on
Desk for Remote Printing." (an agent from before it); "Allow Remote
Printing is off at Desk. It's turned on in its agent's settings."
(**Allow Remote Printing** is off in the agent's settings); "The Periscope
printer isn't set up on Desk. Someone there can set it up in Periscope
Agent's settings." (Linux, an agent installed for one person: run `sudo
periscope-agent printer install` there once, as the settings page says); "Remote Printing needs CUPS, the printing system, on Desk." (install
CUPS and cups-filters there); "Remote Printing needs the agent on Desk
installed as a service." (Windows: only the service can add a printer). It
isn't shown at all to someone who may not use files on that computer.

**Nothing comes when I print.** Print to the printer named **Periscope**,
with **Remote Printing** checked in More and you in control (someone only
watching doesn't get printouts). At the computer, "Nobody to Print For"
means nobody who takes printouts was connected within 30 seconds of it.
A printout goes only to someone viewing the session of the account that
printed it: printing from another account's session (another Remote
Desktop session on Windows, or another person's login on Linux) isn't
sent, and whoever printed is told "nobody connected with Periscope is
viewing your session" (on Windows a message in their session, on Linux
the job's error in their print queue). On Windows, a job printed while the
agent isn't running (the service stopped or updating) waits in the
printer's queue, which shows the printer paused, and goes once the agent
is back.
On Linux, `lpstat -p Periscope` shows the queue, and a job CUPS couldn't
hand over says why in `lpstat -l -o` (for example "Periscope Agent isn't
running for sam"). On Windows, the printer's queue shows a job that's
stuck; the agent's log says each printout that came and where it went.

**It says the printout is too big.** A printout is at most 100 MB; print
fewer pages, or send the file with Send Files. The computer holds at most
256 MB of printouts at once (waiting or on their way), and a viewer shows
at most 10 (and 256 MB): past that, "Report.pdf wasn't kept: too many
printouts are waiting." Print, save or close the ones shown first.

**Print opens a PDF app instead of printing (Windows, Linux).** That's on
purpose: the app hands the printout to the system's own PDF app, which
prints it with your printers and settings, rather than reading a PDF from
another computer itself. On Android, Print is Android's own print dialog;
in the browser viewer, the browser's PDF viewer opens it.

**Fedora and other SELinux systems.** CUPS runs its backends confined;
whether it may reach the agent's socket there hasn't been tried. If
`lpstat -l -o` says the backend couldn't connect, `ausearch -m avc` says
whether SELinux stopped it.

**There's no Remote Printing on a Mac.** There's no Periscope Agent for
macOS, so a Mac can't send printouts.

**The page count is missing.** The agent counts pages where the PDF says
so plainly; a PDF that packs its pages away (object streams) shows its
size alone.

## Port Forwarding

**Port Forwarding is grayed out.** It's for a computer's owner and admins,
connected through the server; it says why for anyone else (someone it's
shared with, a share link, a helper, someone connected straight to the
agent). "Port Forwarding is turned off on Desk": **Allow Port Forwarding**
is off in that computer's agent settings. "Update the agent on Desk for port
forwarding.": its agent is older; update it. In a browser it's always
grayed out: a browser can't open a port on the device it runs on, so it's
in the app. It isn't offered for an Android phone being helped.

**Another Computer can't be picked.** Forwarding to other computers is off
at that computer until someone there turns on **Allow Forwarding to Other
Computers** in its agent's settings. Until then only the computer itself
(its `localhost`) can be reached.

**"That address can't be forwarded to."** Some addresses are never reached:
every address (`0.0.0.0`, `::`), broadcast and multicast, link-local
(`169.254.x.x`, `fe80::`), the clouds' metadata addresses (`fd00:ec2::254`,
`100.100.100.200`, `192.0.0.192`, `168.63.129.16`), the agent's own port
(8740 unless changed) and the Periscope server the agent is joined to (its
address and port, on any of the computer's addresses when it runs there).
A name is judged by the addresses it has at the computer, so a name that
points to another computer needs **Allow Forwarding to Other Computers**
even when it's typed as This Computer would be.

**"That's as much as Desk forwards for you at once."** Each viewer has up
to 32 forwards and 256 connections open at once on a computer, and can
start 60 forwards a minute. Stop a forward you no longer need, or wait a
minute.

**"Port 8080 is in use on this device."** Something on your device already
listens there (on 127.0.0.1 or `::1`). Leave **Local Port** empty to take the next free one, or type
another.

**The page opens but looks broken, or sends you elsewhere.** The page is
reached at `127.0.0.1` and your local port, not the name and port it
expects. Most work as they are; one that insists on its own name (a
redirect to `https://router.lan`, say) needs the same port here as there
(type it as Local Port) or its own address setting. **Open in Browser**
uses `https` for 443, 8443 and 9443; a self-signed certificate there is
warned about by your browser as it would be at the computer.

**It stopped by itself.** Forwards last as long as the session, and stop
when **Allow Port Forwarding** (or, for another computer, **Allow
Forwarding to Other Computers**) is turned off at the computer. A connection
that drops and comes back starts them again; the connections open at that
moment end.

## Together: several people on one computer

**Someone else's mouse still moves while I use mine at the computer (Linux
on Wayland).** The person at the computer wins on Windows and X11: their own
mouse or keyboard pauses the input from afar for a moment, and everyone on
is told. On Wayland a program can't tell the person's own mouse and
keyboard from the input Periscope sends through the desktop's remote
desktop portal (they look the same), so nothing is paused there. Ask
whoever's in control to stop, or use **Remove**, Disconnect, or the
desktop's own screen-sharing indicator's **Stop**.

**My mouse and keyboard do nothing.** You're watching: the **Watching**
chip in the bar says who's in control ("You're watching. Alex is in
control."). Use **Ask for Control** in the people sheet (the faces in the
bar), or **Take Control** when nobody is in control. A share link's guest
and someone the computer is shared with to watch only can't take control.
Files, the computer's clipboard, which monitor is shown, a virtual display,
Block Keyboard and Mouse and Privacy Mode are whoever's in control's too,
so those rows are grayed while you watch.

**The picture is choppy for me but not for the others.** Your link can't
carry the picture as fast as it's made for whoever's in control, so the
computer skips pictures for you alone and starts you again from the next
whole one you have room for, rather than slowing everyone. On a link of a
few hundred kbit/s that can be about one picture a second. Take control
(the picture is then made for your link), or use a faster network.

**The picture went from H.265 to H.264 when someone joined.** One picture
is made for everyone, so it's H.265 only while everyone on can take it.

**"… has as many people on it as it can take."** 6 people are on the
computer already. You're connected once someone leaves.

**"You were removed from …"** Whoever was in control, the computer's owner
or an admin removed you. **Reconnect** joins again, watching; connecting
again by itself while someone else is still on only says you were removed.
To stop someone for good, see [Sessions](server.md#sessions).

**I can't Remove someone.** An owner or admin of the computer can only be
removed by another owner or admin.

**Invite is grayed out, or not there.** It makes a share link, which only
the computer's owner and admins can make ("You can't share Desk, so you
can't invite anyone to it."). In a help session, **Invite a Helper** is for
a helper in the session; one who came in through an invite can't invite
another. Neither is there when you're not signed in to the server (a
session from a share link, or a computer connected to directly).

**"This Invite Doesn't Work": "That invite has been used or has run
out."** A helper invite works once, for 15 minutes; ask for a new one. The
helper who used it can still use it to reconnect while the help session
lasts. If two people open it at once, the first to connect gets in. In
the Periscope app, paste it into **Help Someone > I Have a Helper Invite**
(or, signed out, **Sign In > I Have an Invite or Reset Link**); it can't be
opened by tapping it, since Android only opens a server's web links in the
app for servers the app knows ahead of time.

**"This invite is for remote.example.com, and you're signed in to …"**
The app is signed in to another server than the one that made the invite.
Sign out, then paste it into **Sign In > I Have an Invite or Reset Link**,
or open it in a browser.

**"The server doesn't have this yet" when opening a helper invite in the
app.** The server is older than the app: update Periscope Server, or open
the link in a browser until then.

**Invite a Helper isn't there, or a second helper is told the phone has
one helper.** A phone being helped (the Android app) and a browser sharing
its screen (Share My Screen) take one helper at a time. A Windows or Linux
computer being helped through Periscope Help or the Linux command takes
several.

**Names don't show beside the pointers at the computer.** They're drawn on
the same layer as Draw's strokes, so they show where Draw does (see
[At the computer](agent.md#at-the-computer)): not on a Linux computer with
the agent installed as the system service and nobody signed in, and not on
the rare Wayland desktop with no overlay layer and no Xwayland. Viewers
still show everyone's pointers on the picture.

**Privacy Mode stayed on after I left.** Someone else on the computer
turned it on too: it stays on until the last person who turned it on
leaves or turns it off.

**Everyone was disconnected at once.** The computer's agent is older
(End Session and a share link turned off let everyone on it go
there), the computer couldn't share its screen any more (each viewer is
told why), or the help session ended.

## Files

**Hosts imported from Remmina ask for their password.** Remmina locks
saved passwords to the machine that made them, so they can't come along.
Type each once when you connect, and save it. aRDP and bVNC exports bring
theirs.

**"This host doesn't offer file access."** The machine needs SSH (and its
SFTP part) turned on. See [Files](files.md#file-browser).

**On Linux, files copied on a Windows remote don't paste in my file
manager.** Pasting them straight in needs FUSE, which almost every desktop
has (the `fuse3` package). Without it, Periscope offers to **Save** the
copied files instead. **Share Clipboard** must also be on.
