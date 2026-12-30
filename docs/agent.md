# Periscope Agent

Periscope Agent is Periscope's own way into a computer. It runs on the
computer, streams its screen straight from the graphics card, and takes the
mouse, keyboard, sound, clipboard and files both ways. You connect to it
from the Periscope app or from any browser.

Use it instead of RDP or VNC when you want:

- **Smooth, sharp pictures:** 60 frames a second at 1080p and up to the
  monitor's own rate, encoded by the graphics card, with the picture
  adjusting to the network rather than stalling.
- **To reach a computer from anywhere** without opening ports on its router,
  through your [Periscope Server](server.md).
- **Everything in one connection:** sound, every monitor, a clipboard that
  carries text, pictures and files, and a file browser.

## What it runs on

Linux and Windows.

**Windows** (10 and 11, x64): installs as a **Windows service** for the
whole computer, asking for an administrator's approval once; without that
approval it installs for the signed-in person instead (see below). It captures the screen with
Desktop Duplication, encodes H.264 on the graphics card (NVIDIA NVENC, AMD
AMF, or Media Foundation, falling back to Microsoft's software encoder
where there's no hardware one, and to OpenH264 in software where Media
Foundation can't be had at all, as in Safe Mode), and takes mouse, keyboard, sound (WASAPI) and the
clipboard. Game controllers need the ViGEmBus driver (the one game
streaming uses) and virtual displays the Virtual Display Driver; an admin
installs either from the computer's page (see
[Drivers on Windows](#drivers-on-windows)).

**Add Computer**, the install link's page and deploy keys (web console and
app) ask two things: the **platform** (Windows or Linux; the one you're on to
start with) and who it's **for**: **Whole Computer** (the service) or **Just
Me** (the signed-in person). Each shows what it means and one command to copy:

| | Whole Computer | Just Me |
|---|---|---|
| Windows (PowerShell) | `irm <link>/install.ps1 \| iex` (recommended) | `irm <link>/install-user.ps1 \| iex` |
| Linux (a terminal) | `curl -fsSL <link>/install-service.sh \| sh` | `curl -fsSL <link>/install.sh \| sh` (recommended) |

On Windows, Whole Computer:

It asks for an administrator's approval once, then runs as SYSTEM, started
with the computer, the way remote access tools install for the computers
people reach. You can reach the computer **before anyone signs in, at the
sign-in and lock screens, through admin prompts (UAC)**, and across people
signing in and out. The computer's page says **Runs As: Service**.

**Without an administrator's approval** (declined, or a standard account
with no administrator to ask), it installs for the signed-in person instead:
it starts at sign-in and works while someone is signed in, but it can't show
or control the sign-in screen, the lock screen or admin prompts (Windows
keeps those from any program that isn't SYSTEM). The computer's page says
**Runs As: This Person** (limited), and a viewer sees a note instead of a
frozen picture when one of those screens comes up. **Upgrade to Full Access**
(an admin, on the computer's page in the app or the web console, or anyone on
the agent's settings page at the computer) asks for an administrator's
approval at the computer and makes it the service. The upgrade keeps its
identity, its place on the server and its paired devices, so it stays the
same computer (no second entry, nothing to pair again). From a terminal:
`periscope-agent install-service`.

What it does and doesn't do as SYSTEM:

- It's two parts: a small service that only keeps the agent running in the
  console session, and the agent itself. The program is in Program Files and
  its settings and the computer's identity in `C:\ProgramData\Periscope
  Agent`, readable by administrators only.
- **Files** are read and written as the person signed in, never as SYSTEM:
  a viewer sees what that person could open, and files it sends are theirs.
  With nobody signed in, file transfer says so instead.
- The agent's **settings page** (`http://127.0.0.1:8740/settings`) opens for
  an administrator only; from a standard account it refuses. The
  command-line settings (`periscope-agent password`, `code`, `devices`,
  `unpair`, `ask-every-time`, `join`) act on the service's settings when it's installed, and need an
  administrator's prompt.
- **A tray icon** for whoever signs in (it starts at sign-in, and the
  service starts it for someone signed in already, after an install, an
  upgrade or an update; `periscope-agent tray`): it shows who's connected,
  the agent's notices appear as its notifications, and **Settings** opens
  the service's page (administrators only). It has no **One-Time Code…** or
  **Uninstall…** (those are on the settings page), and its **Quit** only
  closes the icon: the service keeps running. Windows 11 would tuck a new icon
  under the taskbar's arrow; this one is kept on the taskbar, unless you
  hide it. Without it, notices are message boxes. The service shows no icon
  of its own.
- The service replaces a per-user install of the same computer: installing
  it carries over that copy's identity, server membership, paired devices
  and password, stops it and takes it out of sign-in, the Start menu and
  Settings > Apps.
- Remove it with `periscope-agent uninstall-service` (`--forget` to drop its
  identity too), or from the agent's settings page. The agent's icon in the
  taskbar goes with it, and so does its folder in Program Files.

It follows the console session only: remote desktop (RDP) sessions to the
same computer aren't captured.

**Frames on the graphics card (NVIDIA):** normally each frame is copied from
the graphics card to memory, converted there and sent back to the card to be
encoded. With an NVIDIA card the agent leaves it on the card (NVENC takes the
screen's own picture and converts it itself), which saves most of that work at
high resolutions and frame rates. The computer's page then says "on the graphics
card". Anything it can't do that way (every monitor at once, a smaller picture,
a turned monitor) goes through memory as before, and if something goes wrong it
switches back by itself. Other graphics cards always go through memory. To turn
it off, make an empty file named `no-gpu-path` in the agent's settings folder
(`C:\ProgramData\Periscope Agent` for the service, `%APPDATA%\Periscope Agent`
for one person) and restart it (`Restart-Service PeriscopeAgent` for the
service; for one person, **Quit** from its tray icon and start it again from
the Start menu).

**Windows Firewall:** the service lets viewers in through it, with rules for
its program it sets each time it starts: **Periscope Agent (UDP)**, the
connection itself, on any network, and **Periscope Agent (TCP)**, this
computer's own page, on private and work networks only. Uninstalling removes
them. Without them, a browser on the same network goes through the server's
relay instead of straight across.

### Drivers on Windows

Two features need a driver Windows doesn't come with. An admin installs
each from the computer's page (web console and app), and the agent offers
**Update** when there's a newer one; neither is ever installed on its own.

- **Controller Support** (ViGEmBus 1.22.0, the driver game streaming
  uses): game controllers held at the viewer plug in on the computer as
  Xbox controllers. A person's agent asks for an administrator's approval
  at the computer.
- **Virtual Display** (the [Virtual Display Driver](https://github.com/VirtualDrivers/Virtual-Display-Driver)
  26.12.3, MIT licensed, signed through the SignPath Foundation): **Monitors >
  Virtual Display** in a session adds a display the size of your screen
  (see [In a Browser](browser.md#virtual-display)). Only the service can
  install and use it, since it turns a device on and off; a person's agent
  says **Needs Full Access**. Windows asks before installing a driver from
  a publisher it hasn't seen, and a service has nobody to ask, so the first
  install adds the SignPath Foundation to the computer's Trusted Publishers
  (as choosing "Always trust" would). The driver's display is off except
  while a viewer uses it, and the computer's monitors keep their layout. A
  computer with no monitor plugged in gets one at 1920x1080 for as long as
  it has none, so there's a desktop to show. If you set the driver up
  yourself and keep its display on, it's one of your monitors and Periscope
  leaves it alone.
  A computer with an older driver shows **Update Virtual Display** on its
  page. Of the driver's own settings, Periscope changes only the monitor
  count, sizes and refresh rates, and keeps the rest as you set them.

Each driver is pinned to one release, checked against its checksum before
it's installed, and checked for newer releases every week.

**Linux as a service** (for a computer you need to reach before anyone signs in,
at the sign-in screen, or after a reboot): `periscope-agent install-service`
in a terminal at the computer (sudo or pkexec asks for your password; add
`--join <install link>` to join a server at the same time). Linux installs
per person by default, because the per-person agent does what the service
doesn't (the clipboard, and Wayland desktops through the desktop's own
screen sharing rather than the kernel's display buffers). It runs as root from systemd, and takes the place of the
per-user service, keeping its identity, server membership and paired
devices. What it
captures is whatever logind says is in front on the seat: an **X11**
session or greeter, which covers LightDM (XFCE, MATE, Cinnamon, Budgie), SDDM's
default X11 greeter, GDM on Xorg and any X11 desktop, with the screen, the
pointer's image, mouse and keyboard (XTEST). Wayland greeters and sessions
(GDM's, SDDM-Wayland, a lock screen on Wayland) are read from the kernel's
display framebuffers (DRM/KMS: the GPU converts the scanned-out buffer and
nothing passes through the processor; 8-bit RGB scanout only), with input
through uinput. In a virtual machine with no VA-API, the buffers are read
through memory instead and encoded in software: QEMU and KVM's displays
(Proxmox, Unraid, virt-manager: standard VGA, virtio with or without 3D, QXL,
Cirrus), VirtualBox's VBoxVGA and VBoxSVGA, and Hyper-V's. With NVIDIA's own
driver, whose screens are in a layout only it knows, the driver's OpenGL
draws the screen into memory and NVIDIA's encoder (NVENC) takes it from
there. VMware's display (VirtualBox's VMSVGA too) can't be read either way;
the connection says so, and to use **Just Me**. The pointer's own image isn't in that picture, so the viewer
shows its own. That backend has been tried on KDE Plasma (Wayland) on an AMD card with two
screens, one 8-bit and one 10-bit: both import, a frame converts, and a browser
session shows and drives the desktop. Reading through memory has been tried in QEMU virtual machines
with each of its displays and a Weston desktop, one and two screens, in a
browser session with mouse and keyboard; VirtualBox and Hyper-V are untried.
Reading through OpenGL has been tried on an AMD card, with every layout it
has, in a virtual machine with a browser session, and on an NVIDIA GeForce
RTX 4090 with KDE Plasma (Wayland) and three 10-bit 2560x1440 screens, where
a picture takes about 1.3 ms to read. An HDR screen read that way looks washed out, since its
colors aren't converted. None of them is proven on real sign-in screens (SDDM, GDM).
`sudo /usr/local/libexec/periscope-agent/periscope-agent drm-info` says how each screen is read on a computer and
which encoder it has, and saves nothing of the picture;
`sudo tool/drm_test.sh grab` or `serve` tries it further. Files are handled as the person signed in (never as root),
the settings page opens for administrators only (root, or a member of `sudo`,
`wheel` or `admin`), and the program and its data are root's. Remove it with
`sudo periscope-agent uninstall-service` (`--forget` to drop its identity too). Sound is taken from the signed-in person's PipeWire (tried again as people come
and go; none at the sign-in screen). The service doesn't carry the clipboard. A
computer with its own X server that logind doesn't describe (a headless
Xvfb, say) can be given one with `PERISCOPE_X11_DISPLAY` (and
`PERISCOPE_X11_AUTH` for its authority file) in the service's environment
(see [Environment variables](#environment-variables)).

Installed as the service, on either system, the agent restarts itself after
an internal failure rather than staying offline.

**Linux** needs:

- A desktop session with the **remote desktop portal** (Wayland). KDE
  Plasma 6 is what it's tested on; other desktops with the portal should
  work.
- **A graphics card that encodes H.264** for the smoothest picture: AMD and
  Intel through VA-API, NVIDIA with its own driver (550 or newer) through
  NVENC (on Linux, tried on a GeForce RTX 4090). Without one (most virtual machines) the agent encodes in software with OpenH264,
  with more processor use and a lower frame rate at big sizes.
- For the **Whole Computer** install on a **Wayland** desktop or sign-in
  screen, a graphics card (AMD, Intel or NVIDIA), or a virtual
  machine whose display it can read (QEMU and KVM's, among them Proxmox and
  Unraid; not VMware's). An X11 one works anywhere. Use **Just Me** for the
  rest.
- **PipeWire** 0.3.65 or newer and glibc 2.36 or newer: Debian 12, Ubuntu
  23.04, Fedora 38 and anything since.
- **The clipboard** needs the desktop's data control protocol: KDE Plasma,
  Sway and Hyprland have it. GNOME doesn't, so there the clipboard
  isn't shared (**Type Clipboard Text** in the session menu still works).
- **A virtual display** (a display the size of the viewer's screen) needs
  KDE Plasma 6. The agent's app menu entry lets it use KDE's display and
  pointer protocols for it, as KDE's own remote desktop does; refresh rates
  over 60 Hz use `kscreen-doctor`, which comes with Plasma.
- **Game controllers** need write access to `/dev/uinput`, which Steam
  and KDE Connect's device rules give the signed-in user. Without it,
  everything else works and controllers are left out.
- **Pens** (pressure, tilt, eraser) need the same `/dev/uinput` access:
  the system service has it; without it a pen at the viewer is the mouse.
  See [Pens and drawing tablets](input.md#pens-and-drawing-tablets) for a
  rule that gives it.

!!! note "One remote desktop at a time"
    KDE Plasma lets one program control the desktop remotely at a time. If
    KDE's own Remote Desktop (krdp) is running, Periscope Agent takes over
    the desktop when someone connects, and krdp gets it back afterwards.

## Installing it

**With a Periscope Server** (the easy way): on the server's web page, press
**Add Computer**, choose **This Computer** or **Another Computer**, and run the
one-line command it shows on that computer. The agent installs (for the whole
computer or just you, as you choose; see below), runs from then on, and
appears in **Computers**. See
[Periscope Server](server.md#adding-computers).

**Just once, to be helped:** someone helping from a Periscope Server
doesn't need it installed. The help page offers **Periscope Help** on
Windows (the agent with the help link built in, opened once) and a
command on Linux; both run for that one help session and leave nothing
installed. See [Help Someone](server.md#help-someone).

**Without a server:** download the agent for the computer from the
[Releases page](https://github.com/TraceApps/periscope/releases) and run it
with `install`.

On Linux (`periscope-agent-linux-x86_64`, or `periscope-agent-linux-aarch64`
on an ARM computer), in a terminal in the folder it downloaded to:

```sh
chmod +x periscope-agent-linux-x86_64
./periscope-agent-linux-x86_64 install
```

It copies itself to `~/.local/bin` as `periscope-agent`, starts now and with
every desktop session, and adds **Periscope Agent** to your app menu.

On Windows (`periscope-agent-windows-x64.exe`), in PowerShell in the folder
it downloaded to:

```powershell
.\periscope-agent-windows-x64.exe install
```

That installs it for you, starting when you sign in. For the whole computer
(the sign-in screen and UAC prompts included), run
`.\periscope-agent-windows-x64.exe install-service` instead; Windows asks
for an administrator's approval. The file isn't code-signed, so Windows may
warn about it first: see
[Windows and antivirus warnings](troubleshooting.md#windows-and-antivirus-warnings).

Then add the computer in the app as a host of type **Agent** (port 8740),
and connect.

## Letting people in

The first time a device connects, the agent needs to know it's welcome.
The app offers whichever of these the computer allows:

- **Pair This Device:** the computer shows a six-digit code, good for a
  minute; type it in the app. From then on that device connects on its own. Pairing uses the code
  for a key exchange, so the code itself never travels over the network.
- **Just This Once:** someone at the computer presses **Allow** on a
  notification, for this connection only.
- **Password:** a password set on the computer. Nobody needs to be there.
  Tick **Pair This Device** to skip the password next time.
- **One-Time Code:** a nine-digit code made on the computer (its tray
  icon's **One-Time Code…**, the settings page's **Make a Code**, or
  `periscope-agent code`), good for one connection within 10 minutes. Handy when you're
  helping someone over the phone.
- **Ask Every Time:** someone at the computer allows every connection, even
  from paired devices, with the password or with a one-time code.

Connections through a [Periscope Server](server.md) are vouched for by the
server: a computer added with **Connect Right Away** lets its owner and the
people it's shared with straight in; one added with **Ask Every Time**
shows a question with a code to check (a notification on Linux, a box on
top of everything on Windows), with four choices: **Allow** (this
connection), **Allow 10 Min** (that device's connections for ten minutes,
without asking again), **View Only** (they watch, with no pointer,
keyboard, files or clipboard) and **Deny**. Someone who may only watch
anyway gets three: Allow (to watch), Allow 10 Min and Deny. Nobody answering
within a minute counts as Deny; the Windows box counts down to it.

Every connection also shows a **matching code** on both ends when someone
at the computer is asked, so they can see it's really you.

A device whose connection drops (moving from Wi-Fi to mobile data, say) is
let straight back in for a couple of minutes, without being asked or
signing in again, but only the same device, the same way it came in, with
what it was let do before. Disconnecting, an admin's End Session, another
device taking over, being removed, a new password or unpairing the device
ends that.

With someone already on (see [Together](browser.md#together)), a newcomer
still comes in the same way: paired, the password, a code, or allowed at the
computer as any first connection is. Joining only means they watch beside
whoever's there; it never lets someone in who couldn't connect anyway.

## The tray icon and settings

The agent's tray icon is Periscope's mark: in the panel's own color on KDE,
light or dark to match the taskbar on Windows, and brass elsewhere. A dot at
its bottom right shows what's going on, and it says it in words when you
point at it:

| Icon | Means |
|---|---|
| No dot | Nobody is connected |
| Green dot | Someone is connected |
| Red dot | Someone is connected and recording the screen, or the session is recorded for the server ([Recordings](server.md#recordings)) |
| Brass dot | Someone is asking to connect, waiting for an answer here |
| Faded | Nobody is connected, and the agent can't reach its Periscope Server |

**Connection Notices** (on by default) also says when someone connects and
when they leave, as notifications; a viewer whose connection drops and comes
straight back isn't announced twice. With several people on, each is said
once as they come and go. Turn it off on the settings page, or on
the computer's page in the app or the web console (not while someone is
being helped on the computer); a change from there is in the server's
Activity.

A click on the icon opens the settings page. Its menu starts with what's
going on, in words ("Alex is connected and recording", "Alex is connected; the session is recorded", "Nobody is connected;
can't reach the Periscope Server"), then:

- **Chat…** (while someone's connected) opens the chat card (see
  [At the computer](#at-the-computer)).
- **Settings…** opens the agent's settings page in your browser (also at
  `http://127.0.0.1:8740/settings`, from the computer only).
- **One-Time Code…** makes a code and shows it in a notification.
- **Uninstall…** opens the settings page at its Uninstall section.
- **Quit** stops the agent until you start it again from the app menu
  (`periscope-agent start`), or it starts with your next desktop session.

With the Windows service, the icon has no One-Time Code… or Uninstall…, and
Quit only closes the icon (see above).

The settings page has, in order:

- **Right Now:** who's connected.
- **Paired Devices**, each with **Remove** to unpair it.
- **Ways In:** **Ask Every Time**, **Connection Notices**, **Chat Sound**,
  **Allow Run Command** (on unless turned off: whether the computer's owner
  and admins may run commands on it from the server, see
  [Run Command](server.md#run-command); off, a command sent to it isn't run
  and its result says **Not Allowed**), **Allow Port Forwarding** (on unless
  turned off) and **Allow Forwarding to Other Computers** (off unless turned
  on; see [Port Forwarding](#port-forwarding)), **Allow Remote Printing**
  (on unless turned off, with whether the printer is ready; see
  [Remote Printing](#remote-printing)), the **Password** (**Set Password** or **Remove**) and a **One-Time Code**
  (**Make a Code**, then **Cancel Code** while it's good).
- **Diagnostics:** **Detailed Logging** (Off, For an Hour, Keep On) and the
  **Logs** (see [Logs](#logs)).
- **This Computer:** its details, and **Runs As**, with **Upgrade to Full
  Access** on a Windows computer the agent runs on for one person.
- **Uninstall** (see [Uninstalling it](#uninstalling-it)).

While someone sends files to the computer or downloads them from it, the
menu also lists them (above Chat…) under **Files on Their Way**, each as **Stop Receiving**
or **Stop Sending** with its name and how far it's come ("Stop Receiving
report.pdf (3.2 MB of 10.0 MB)"). Stopping one ends it at once: nothing of a
file being received is kept, and the person connected sees it as Stopped.
On Windows, the notice that files have started says so too, and opening the
menu takes that notice down so it doesn't cover the menu.

The same settings are on the command line; `periscope-agent help` lists
every command:

| Command | What it does |
|---|---|
| `periscope-agent install` | Install for you: it runs always, starting with your desktop session. |
| `periscope-agent uninstall` | Take it off this computer (`--forget`: its settings too). |
| `periscope-agent install-service` | Run as the service for the whole computer (needs an administrator; `--join <install link>` joins a server too). |
| `periscope-agent uninstall-service` | Take the service off (`--forget`: its settings too). |
| `periscope-agent start` | On again, after **Quit**. |
| `periscope-agent serve [port]` | Run now, in this terminal (port 8740). |
| `periscope-agent join <link>` | Join a Periscope Server with its install link. |
| `periscope-agent get-help <link>` | Be helped, from a help link; nothing is installed. |
| `periscope-agent devices` | The paired devices, numbered. |
| `periscope-agent unpair <n>` | Unpair one, by its number in that list. |
| `periscope-agent password [--clear]` | Set the password (at least 8 characters), or remove it. |
| `periscope-agent code` | A one-time code, for one connection. |
| `periscope-agent ask-every-time on\|off` | Ask at the computer for every connection, or let paired devices in. |
| `periscope-agent printer install` | Linux, for an agent installed for one person: set up the Periscope printer for [Remote Printing](#remote-printing) (as an administrator, with `sudo`). `printer remove` takes it away, `printer status` says how it is. |
| `periscope-agent tray` | Windows, with the service: start the tray icon for the person signed in (it starts by itself at sign-in). |

## Connecting from the app

A computer with the agent is a host like any other: tap it to connect. From
a Periscope Server, your computers appear in **Computers** beside your saved
hosts, in their groups, once you've signed in (**Sign In to a Server**, in the menu under you or
on a phone's **You** tab).

In a session:

- **The toolbar** has the connection's quality as a signal icon: **green**
  when it's good, **gold** when it's slow or the picture is being held back
  for it, **red** when it's struggling. Tap it for **Performance**: frame
  rate, bitrate, round trip and packet loss. When the network can't carry
  the full picture, the frame rate comes down first, then the size, and a
  short note says so ("Slow network: 30 fps"); another says when it's back
  to full quality. The agent goes by what's lost on the way and by round
  trips that keep growing while it sends; a round trip that only wobbles (a
  server behind an HTTPS tunnel, Wi-Fi) doesn't lower the picture. A browser
  connected through the server over HTTPS is fitted to its own link the same
  way: the server tells the agent what that link takes.
- **Monitors:** show one monitor or all of them, from the Monitors button.
  The agent sends only as many pixels as your screen can show, and more
  when you zoom in. On KDE Plasma 6, and on Windows with its Virtual Display
  driver, **Virtual Display** adds a display the size of your screen and
  shows it alone (see [In a Browser](browser.md#virtual-display)).
- **Follow Remote Cursor** and **Follow Remote Window Focus**, under the
  monitors in the Monitors menu on a computer with more than one (a
  virtual display counts): with one
  monitor shown, the session goes to the monitor the computer's pointer
  moves to, or the one where a window comes to the front, whoever moved it
  (someone at the computer, a program, or you with the mouse captured). See
  [Following the pointer and windows](#following-the-pointer-and-windows).
- **Files:** **Browse Files** opens the computer's folders over the same
  connection (no SSH needed): download, upload, new folder, rename, delete.
  **Send Files** puts files in the computer's Downloads folder, or in the
  folder you chose with **Send Files Here by Default**. On a computer, drop
  files on the picture and they're pasted where you drop them: into the
  folder window, or onto the desktop, under the pointer. See [Files](files.md).
- **Clipboard:** copy on either side, paste on the other: text and
  pictures (screenshots and the like). Files copied in your file manager on
  Linux or Windows can be pasted on the computer. Files copied on the
  computer can be pasted in your own file manager on Linux, or saved from
  the card that appears (on a phone, or when they're big).
- **View Only:** you watch without your mouse, keyboard, files or
  clipboard reaching the computer. Its pointer is drawn where it is and as
  it looks, so you can follow the person there, and your own mouse is a
  plain arrow (turning it on lets a captured mouse go). **Draw** still
  works, to point things out (see
  [Drawing on the screen](input.md#drawing-on-the-screen)). The same in the
  browser viewer.
- **A pen** at your device (a stylus on a tablet, a Windows pen, a Linux
  drawing tablet) is a pen at the computer, with its pressure, tilt,
  eraser and barrel button, for drawing programs (on Windows 10 version
  1809 or later, and on Linux); **Pen Pressure** in More turns it off. See [Pens and drawing tablets](input.md#pens-and-drawing-tablets).
- **Game controllers** held at your device (Android, Linux, Windows)
  play as Xbox controllers plugged into the computer, for games, Steam and
  the desktop: on the session in front only, and not in View Only. A
  controller unplugged at your device is unplugged there too. The first
  time you press a button on one, the app says whether it plays there, or
  why not (on Windows, until Controller Support is installed), and the
  computer's log notes it.
- **Record Session** (the session menu) saves the session to an MP4 file on
  your device when you stop it (or when the connection drops): the pictures
  as the computer sent them, and its sound. It goes where
  [saved files go](files.md#where-saved-files-go), and a notice says where. The computer shows a notice while it's recorded. (A remote
  desktop's recording, RDP or VNC, has the pictures only.)
- **Capture Mouse** (the session menu: on Android with a mouse plugged in,
  on Windows, and on Linux) keeps the mouse in the session and sends its
  own movement as it comes, before the system's acceleration, for games
  that turn the view with it. **Ctrl+Alt+Shift+Z**, switching to another
  window, or the session ending lets it go (on Android, **Release Mouse** in
  the menu too). Meanwhile nothing in the window takes clicks, the title
  bar included. On Wayland it needs the desktop's
  pointer lock (KDE, GNOME and Sway have it); the app says when a desktop
  doesn't.
- **Block Keyboard and Mouse** (the session menu) stops the keyboard and
  mouse at the computer while you help, so only your input works there;
  **Unblock Keyboard and Mouse** gives them back. It's offered only to the
  computer's owner and admins, with the agent installed as the service: on
  Windows, and on Linux on X11 (not on Wayland or a Wayland sign-in screen),
  and never on a computer someone is being helped on. On Windows it's built
  and its parts proven through Privacy Mode in a Windows 11 virtual
  machine, but Block itself isn't proven on a real PC. Ctrl+Alt+Del at the
  computer always takes them back, it ends when you disconnect, and it's
  in the server's Activity. An admin can turn it off for everyone in
  **Server > Features**.
- **Privacy Mode** (the session menu) hides the computer's screens behind
  a page saying you're working on it, while you see the desktop as usual,
  and holds its keyboard, mouse and sound; see [Privacy Mode](#privacy-mode).
- **Lock on Disconnect** (the session menu) locks the computer when you
  leave; see [Lock on Disconnect](#lock-on-disconnect).
- **Game Mode** (the session menu) puts smooth motion and the least delay
  first, for games; see [In a Browser](browser.md#games). It's
  remembered for each computer.
- **Draw** (the toolbar, before Chat; in More on a phone) puts a laser,
  pen, highlighter, arrows and boxes over the computer's screen to show
  the person there what you mean, in control or only watching; see
  [Drawing on the screen](input.md#drawing-on-the-screen), and
  [At the computer](#at-the-computer) for their side.
- **Chat** (the toolbar) talks to whoever's at the computer; see
  [At the computer](#at-the-computer) for their side.
- **Sound** plays unless you mute it (the session menu, or **Settings >
  Remote Desktop > Play Sound**).
- **Changing networks** (Wi-Fi to mobile data and back) doesn't end the
  session: it reconnects by itself, keeping the last picture on screen,
  grayed, under a card saying "Connection lost. Reconnecting" with
  **Cancel**, as in the browsers, and comes back on the monitor you were on.
  Only this same session is let straight back in.
- **Together:** connecting to a computer someone else is on asks first
  ("Desk Is In Use") with **Join**, to watch beside them, and for the
  computer's owner and admins **Take Over**, which gives them control at
  once; nobody is disconnected. Up to 6 people can be on one computer, one
  in control and the rest watching, with their faces in the bar, the people
  sheet (Ask for Control, Give Control, Take Control, Stop Controlling,
  Remove, Invite), the ask card and everyone's named pointers on the
  picture: the same as the browser's, described in
  [In a Browser](browser.md#together). A watcher's mouse and keyboard are
  dropped at the computer, whatever their app sends. An older agent
  takes one person at a time: there In Use offers **Connect
  Anyway**, which ends the other session, and a device (or tab) taken over
  says so and stays off, with **Connect Here** to take it back. Someone who
  may do less there (a share link's guest, a watch-only share) can't take
  over from it: they're connected once the other person leaves. An older
  app or viewer isn't asked and takes over; on a newer agent, a viewer too
  old to be asked comes in watching.

### Lock on Disconnect

**Lock on Disconnect** (the session menu, in the app and the browser viewer)
locks the computer when the last person controlling it leaves, so whoever
comes to it next doesn't find that session open.

- **Where it's set:** each computer has a default on its page in the app and
  the web console (off unless turned on), for its owner and admins. They
  can also change it for their own session from the session's menu; a
  reconnect keeps that choice.
- **When it locks:** **Disconnect**, or **End Session** from Sessions, locks
  at once. Closing or reloading the browser tab counts as a drop (a reload
  comes straight back). A dropped connection locks once the agent has
  noticed the drop (which can take some seconds) and given the viewer 30
  seconds more to come back. Someone who may only watch taking over within
  that wait doesn't stop it, and neither does the agent restarting.
- **When it doesn't:** never after someone who may only watch, never in a
  help session, and not at the sign-in screen, where there's nothing to lock
  (nothing is recorded then).
- **How it locks:** on Linux, `loginctl lock-session` for the session in
  front (seat0's active session when the agent runs as the service, its own
  person's when it runs as them), counted as locked only once the session
  says it is: a text console, or a desktop with no screen locker running, is
  recorded as not locked, with why. On Windows, LockWorkStation in the
  signed-in person's session at the console (built, not proven on a real
  PC).

The notice at the computer says it will lock when they disconnect, and each
lock (and each change of the default) is in the server's Activity. For
trying it on a computer that mustn't lock, start the agent with
`PERISCOPE_DRY_LOCK=1` (for testing only): it logs and reports what it would
lock instead.

### Privacy Mode

**Privacy Mode** (the session menu, beside Block Keyboard and Mouse, in the
app and the browser viewer) is for working on a computer without the person
there, or anyone walking past, seeing what you do: your own accounts on a
family member's computer, a password typed for them, something confidential
at an office desk.

- **At the computer:** every monitor shows a calm page: "(your name) is
  working on this computer", "The screen is hidden while they work. The
  computer locks when they leave.", and "To end it now, press Ctrl Alt Del".
  The page is left out of the picture, so you see the desktop as always.
  It never moves windows or turns a monitor off, it follows monitors being
  added or changed, and it stays over the sign-in screen and UAC's prompts.
  Draw's strokes and its pill show above it.
- **Held:** the computer's keyboard and mouse, as Block Keyboard and Mouse
  holds them, and its sound: the speakers are muted while you still hear
  everything (the sound you get is taken before Windows mutes them). Your
  own input works as usual.
- **On your side:** a **Private** chip on the bar while it's on (only its
  icon on a phone); clicking it turns Privacy Mode off. The first time on
  each device it asks first, with what happens. The menu shows it checked
  while it's on.
- **How it ends:**
  - **You turn it off** (the chip, or the menu): it ends without locking;
    you're there and chose to be seen.
  - **Ctrl+Alt+Del at the computer:** always ends it at once and locks the
    computer. You're told "They ended Privacy Mode at the computer."
  - **You leave** (Disconnect, End Session), **your connection doesn't come
    back** within 30 seconds (it stays on meanwhile, and coming back carries
    on), **or the agent stops or crashes:** the computer is locked first,
    and only once the lock screen shows does the page go and the keyboard,
    mouse and sound come back. Coming back within the 30 seconds carries
    on without a new notice; coming back after it ended, you're told once:
    "Privacy Mode ended while you were away, and Desk locked."
  - What it changed is written down while it's on, so the service puts it
    back and locks when its worker ends, and an agent that starts and finds
    one left over (the power going) does the same.
- **Who and where:** a computer's owner and admins, never through a share
  and never on a computer someone is being helped on, on Windows 10
  (version 2004) and later with the agent installed as the service. An
  admin can turn it off for everyone in **Server > Features**. Elsewhere the
  menu shows it grayed with why (on Linux, that X11 can't leave a window
  out of the picture; for an older agent, "Update the
  agent on Desk for Privacy Mode."). Each start and how it ended
  is in the server's Activity.
- **Where the page can't cover:** if the page can't be put on a screen
  Windows switches to (for more than a moment), you're told "Their screen
  shows while Windows asks." In tests it covered UAC's prompt and the
  sign-in screen.

### Leave a Note

**Leave a Note** leaves a short message for whoever uses the computer next:
"Updates are done, restart when you can." It shows at the computer on a
card once nobody's connected, never while someone is viewing, so it isn't
missed in the middle of a session and isn't seen over your shoulder.

- **Where:** in a session's **More** menu, next to Chat and Draw (the app
  and the browser viewer, and so the web console), and as **Leave a Note**
  at the top of a computer's page (the app and the web console). From the
  computer's page it works while the computer is asleep or offline: the
  server keeps the note and hands it over when the agent connects. Anyone
  who may connect to the computer can leave one; a share link's guest
  can't.
- **What:** plain text, up to 2,000 characters (a web address stays as
  text). Ctrl+Enter (Cmd+Enter on a Mac) leaves it.
- **At the computer:** the card looks like the chat card: "Note from Sam
  Rivera", how long ago ("5 min ago"), the note and **Got It**. It shows as
  soon as nobody's connected, or when the last viewer leaves. With nobody
  signed in, the note waits until someone is. Several notes share one card,
  newest first, with "1 of 2" and arrows to page through them; Got It
  dismisses the one showing. Notes waiting are kept in the agent's data
  folder (`notes.json`), so they survive a restart.
- **On the computer's page:** **Notes Left** lists the latest notes there
  (all of them for its owner and admins, your own for everyone else), each
  marked **Waiting for {computer}**, **Delivered** or **Read**, with when.
  **Delete** takes back a note nobody has read yet, from the computer too,
  even while its card is showing. The server's Activity records who left a
  note and when one was read.
- **Kept for:** a note the computer hasn't taken within 30 days is
  deleted.
- **Where it isn't:** a phone being helped (the Periscope app on Android)
  and a browser sharing its screen (Share My Screen) have nowhere to keep a
  note, so neither offers it; nor does a computer that's only here for a
  help session (its notes would go with the session). The agent running as the Linux system service
  (before anyone signs in, with no desktop of its own) can't show a card,
  and the menu doesn't offer it there either. An older agent
  says "Update the agent on (computer) for notes.", and the server keeps notes for it
  until it's updated. A note left in a session straight on the agent
  (without a server) is kept by the agent alone, so it isn't listed in
  Notes Left.
- **Proven:** in a test setup on Linux (KDE Plasma on Wayland). The card on X11, and on
  Windows through the service's tray icon, is built but not proven on a
  real computer.

### Video Codec

The agent sends H.264, or H.265 to a viewer that offers it, when this
computer's graphics card encodes it (VA-API on Linux with AMD or Intel; on
Windows NVIDIA's, AMD's or Media Foundation's hardware encoder; a computer
with none stays on H.264, and so does a Linux one without VA-API). The viewer
chooses with **Video Codec** (Automatic, H.264 or H.265): in the browser, on
Android, and in the Linux and Windows app (**Settings > Remote Desktop**). If a
viewer can't decode H.265 it asks for H.264 and the agent switches without
reconnecting.

The Linux and Windows app decode on their own graphics card too (VA-API on
Linux, Direct3D 11 on Windows), with **Hardware Video Decoding** on (it is by
default): H.264 is checked against the software decoder before it's used, and
H.265 is asked for only where this device's card decodes it. **Show
Performance** says which: "H.265, hardware", say. On Linux under Wayland the
pictures go straight from the graphics card to the screen, with no copy back
to memory; on X11, or wherever a picture can't be shown that way, they go
through memory as before. (On Windows that's built but off by default, as
it isn't proven on a real PC; starting the app with `PERISCOPE_ZERO_COPY=1` set tries it, and `PERISCOPE_ZERO_COPY=0`
turns it off on Linux.)


### Following the pointer and windows

On a computer with more than one monitor, or one monitor and a virtual
display, the Monitors menu has two switches under the monitors, in the app, the browser viewer and the web
console: **Follow Remote Cursor** and **Follow Remote Window Focus**. Their
defaults are in Settings > Remote Desktop (the app's synced with your
account like its other Remote Desktop settings, the web console's for that
browser), and switching one in a session changes the
same setting. Both start off, as in AnyDesk and RustDesk: a view that moves
by itself surprises anyone who picked a monitor on purpose.

- **Follow Remote Cursor:** with one monitor shown, when the computer's
  pointer goes onto another monitor and stays there for a moment (300 ms, so
  it doesn't flap along an edge), the session shows that one. It doesn't
  matter who moved it: someone at the computer, a program, or you (with the
  mouse captured, moving past the edge).
- **Follow Remote Window Focus:** when a window comes to the front on
  another monitor (the one with most of the window), the session shows that
  monitor.
- Picking a monitor yourself pauses following for 3 seconds, or until you
  move the computer's pointer from the picture (drawing or pinching doesn't
  count), so it doesn't take you straight back. A
  monitor you picked stays until the pointer or the window in use goes
  somewhere else.
- With **All Monitors** shown there's nothing to follow; the switches say
  "Works when one monitor is shown."
- With several people on the computer (Together), what's shown is whoever's
  in control's to choose, so only their switches move the picture, for
  everyone; a watcher's switches show unchecked until they have control.
  With nobody in control anyone may pick or follow, and everyone's
  Monitors menu shows the monitor that's shown.
- Where it works: Windows (both), Linux on X11 (both; window focus needs a
  window manager that says which window is in use, as all common ones do;
  clicking the desktop itself or a panel doesn't count as a window),
  Linux on Wayland (Follow Remote Cursor only: Wayland doesn't tell programs
  which window is in use). Not when the agent reads the screen straight from
  the graphics card (the Linux service at a Wayland sign-in screen). An
  older agent shows the switches with "Update the agent
  on (computer) to follow its monitors."

### Port Forwarding

**More > Port Forwarding** in an agent session (the app, on Windows, Linux
and Android) reaches a service on the computer from your own device, the way
AnyDesk's TCP tunnels and MeshCentral's port mappings do, with no SSH: its web
admin page on its own `localhost:8080`, a database, or, where the computer
allows it, a service on another computer near it (a router's page, a NAS,
another computer's remote desktop).

- **Add Forward:** **Remote Host** (**This Computer**, its own localhost, or
  **Another Computer** by name or address, as the computer reaches it),
  **Remote Port**, and **Local Port** (empty: the same as the remote port, or
  the next free one; a port below 1024 is tried from 8000 up, so 80 becomes
  8080). **Start Forwarding** opens the port on this device, on 127.0.0.1
  (and `::1`, where the device has IPv6, so `localhost` works either way)
  only, never the network around it.
- Each forward shows where it listens and where it goes, **Listening** or
  its connections and bytes as they go, **Open in Browser** for the ports
  web pages are usually on (80, 443, 3000, 8000, 8080, 8443, 9000 and a few
  more; an action offered, not a guess that changes anything), **Copy
  Address** and **Stop**.
- **Recent** remembers the last six forwards made on each computer, on this
  device only; tapping one fills the form, it never starts by itself.
- A browser can open many connections at once; each is its own connection
  at the computer, all carried on the session (direct, or through the
  server's relay), each held back on its own when one end reads slower so a
  big download never fills memory or holds up the others.
- Each viewer has up to 32 forwards and 256 connections open at once, and
  can start 60 forwards a minute; more is answered "That's as much as
  (computer) forwards for you at once." A connection whose one end has
  finished and whose other end goes quiet for five minutes is closed.
- Forwards last as long as the session: ending it closes every port here;
  a connection that drops and comes back starts the forwards again (the
  connections open at that moment end).

Who may: the computer's owner and the server's admins, as the server says
when they connect. Someone it's shared with, a share link's guest, a helper
in a help session and anyone connecting straight to the agent (paired, the
password, a code) are told why it isn't offered. At the computer, **Allow
Port Forwarding** in the agent's settings turns it off (forwards already
open stop within seconds), and forwarding to other computers needs **Allow
Forwarding to Other Computers** on as well (it's off by default; then only
the computer itself is reachable). The agent checks every target itself,
whatever the viewer asks: a name is looked up at the computer and judged by
the addresses it has there (a name that points back home is home; one that
points elsewhere is another computer), the connection goes to those
addresses, and some are never reached: every address (`0.0.0.0`, `::`),
broadcast and multicast, link-local (`169.254.0.0/16`, `fe80::/10`, where a
cloud's metadata service lives), the other clouds' metadata addresses
(`fd00:ec2::254`, `100.100.100.200`, `192.0.0.192`, `168.63.129.16`), the
agent's own port (its settings page trusts the computer's own connections)
and the Periscope server the agent is joined to (its address and port, and
its relay's). Activity records each forward started and stopped, with the
addresses a name had at the computer ("Sam forwarded port 8080 to
nas.example.com:80 (192.0.2.20:80) on DESK-OFFICE"), and the computer's
History shows them to its owner.

The browser viewer and the web console list **Port Forwarding** in More too,
shown off: a browser can't open a port on the device it runs on, so it's in
the app. An older agent says "Update the agent on (computer)
for port forwarding."

Proven in a test setup on Linux, straight and through the server's relay. On Windows the
agent's side is the same code, built but not proven on a real PC, and the
app forwarding from an Android device isn't proven on a real one.

### Remote Printing

Print from a program on the computer and get it on your side, as TeamViewer
and AnyDesk do. The computer has a printer named **Periscope**; whatever is
printed to it goes, as a PDF, to whoever's in control of the computer with
Periscope, and a card comes up there: "Desk printed Report.pdf", its pages
and size, with **Save** (where downloads go) and **Print**. On Android,
**Print** is Android's own print dialog, to any printer it has, and
**Open** opens it in the phone's PDF app. In the Windows and Linux app,
**Print** opens it in the computer's own PDF app, where you print it. In
the browser viewer and the web console, **Print** opens it in the
browser's own PDF viewer, which prints it. Periscope never reads a
printout itself (see [Security](security.md)). Several printouts queue:
the card shows the oldest, and how many more wait behind it (at most 10
at once).

- **More > Remote Printing** turns it on or off for your sessions on this
  device (it's on unless turned off; the browser keeps its own choice).
  Off, printouts on the computer don't come to you.
- Who gets them: whoever's in control and may use files there (as for
  Send Files and Browse Files), not someone only watching (Together), not a
  share link's guest without files, and only printouts from the account
  whose session they're viewing: on a computer several people use at once,
  one person's printouts never go to whoever is viewing another's session
  (whoever printed is told "nobody connected with Periscope is viewing your
  session"). A helper in a help session gets them too, as they could fetch
  the same files: the person being helped prints to Periscope on purpose,
  and is told of each one.
- At the computer, each printout that went says so ("Report.pdf went to
  Sam's device.") once the viewer says it has it. One printed while nobody
  can take it waits 30 seconds (for a viewer coming back after a dropped
  connection), then goes, with "Nobody to Print For" at the computer. One
  cut short by a dropped connection is sent again whole when the viewer
  comes back, and shown once.
- A printout is at most 100 MB; its name is the document's, without its
  folder or anything a file system refuses, as a PDF ("Report.docx" is
  "Report.pdf"). The viewer cleans the name again itself, so whatever a
  computer sends, a printout is always kept as a `.pdf`.
- Activity records each one sent ("Sam printed Report.pdf (3 pages) from
  DESK-OFFICE"), and the computer's History shows them to its owner.

How the printer gets there:

- **Windows:** the agent installed as a service (`install-service`) adds
  the printer itself, on the **Microsoft Print To PDF** driver that comes
  with Windows (nothing else is installed), on a port that sends each job
  to the agent on the computer itself (`PeriscopePrint`, raw to
  127.0.0.1:46810, which the agent takes only from Windows' print
  spooler, and holds alone), so a program in anyone's session prints to
  it. While the agent isn't listening (the service stopped or updating)
  the printer is paused and jobs wait in its queue. **Allow Remote Printing** off takes the printer away; on puts
  it back. `uninstall-service` removes it. An agent installed for one person
  (no administrator) can't add a printer: More says "Remote Printing needs
  the agent on (computer) installed as a service."
- **Linux:** a CUPS queue named **Periscope** whose backend is the agent
  (copied into CUPS' backend folder, root's), with cups-filters making a
  PDF of whatever a program prints. The service install (`install-service`)
  sets it up by itself and keeps it as **Allow Remote Printing** says
  (`uninstall-service` removes it). An
  agent installed for one person sets it up once, as an administrator:
  `sudo periscope-agent printer install` (`printer remove` takes it away,
  `printer status` says how it is); then each printout goes to the agent
  of the person who printed it, or to the service's while that person's
  session is the one on the screen. Without CUPS, More says "Remote Printing
  needs CUPS, the printing system, on (computer)."
An older agent says "Update the agent on (computer) for
Remote Printing."

### Sessions recorded for the server

With **Record Sessions** on at its Periscope Server (see
[Recordings](server.md#recordings)), the agent records every session on
the computer, however the viewer came in, and sends the recording to the
server. Help sessions aren't recorded.

- **What it records:** the pictures it sends the viewers, as they were
  encoded (nothing is encoded twice), and the computer's sound while
  someone has Play Sound on.
- **At the computer:** a "Session Recorded" notification as it starts,
  and the tray icon's red dot and its words ("the session is recorded")
  while it goes on.
- **Where it waits:** in a `recordings` folder beside the agent's
  settings (`C:\ProgramData\Periscope Agent\recordings` for the Windows
  service, `%APPDATA%\Periscope Agent\recordings` for one person on
  Windows, `/var/lib/periscope-agent/config/recordings` for the Linux
  service, `~/.config/periscope-agent/recordings` for one person on Linux),
  readable only by the agent's own account. It's sent once everyone has
  left (30 seconds after, so a reconnect stays in the same recording), in
  pieces that pick up where they stopped, never while someone is
  connected, and removed here once the server has it all.
- **How much waits:** at most 20 GB, less on a disk running out of room
  (it always leaves 1 GB free); past that the oldest go, and the server
  lists them as removed unsent.

## At the computer

Someone connected can send a **chat message**. It opens a small **chat
card** at the bottom right of the screen, above other windows, with a soft
sound. The card doesn't take the keyboard, so whatever you're typing in
stays put: click its reply box to answer (Enter sends, Shift+Enter starts a
new line). It shows who's connected and from which device, the whole
conversation, whether your reply is Sending, Sent or Seen, and when they're
typing. **Minimize** (or closing it) makes it a small pill with the latest
line; a new message then updates the pill and counts it, rather than
opening the card again, and a click on the pill brings the card back. When
they disconnect, the card says so ("Kim disconnected.") and closes a few
seconds later. The conversation goes with them and is never logged; if the
same person reconnects within a minute, it carries on.

You can write first too: the tray icon's **Chat** (while someone's
connected) opens the card with the keyboard in its reply box. **Chat Sound**
on the settings page turns the sound off.

The card is kept above other windows on Windows, on X11 desktops, on KDE
Plasma and on GNOME (on Wayland it opens through Xwayland there, which lets
it place itself and stay above). Its shadow lets clicks through to whatever
is under it. On other Wayland desktops, which place windows themselves, it
may open behind others, so a notification also comes for each message
there. With the agent installed as the service on Windows, the card opens
from the tray icon of whoever is signed in at the computer, the same way.
Where no card can be made (no desktop session, or no tray icon running),
messages show as notifications, and their **Open** shows the conversation
on a page in your browser instead. Notifications never hide earlier
messages: a burst says how many ("3 new messages") with the latest line.

A help session's agent shows messages in its terminal window and takes a
reply typed there: a line typed before the helper connects waits and goes
when they do, and each line says **Sent** once their device has it.

When someone connected uses **Draw** (see
[Drawing on the screen](input.md#drawing-on-the-screen)), their strokes show
over everything on the monitor they're looking at: a laser dot with a short
fading trail, pen, highlighter, arrows and boxes in their color, with a small
"(name) is drawing" pill at the top center while they draw. It's a
see-through layer that never takes a click or the keyboard, so you keep
working underneath while they point; it's there only while something is
drawn, and strokes fade a few seconds after they're drawn unless they turn
**Keep** on. Their strokes go when they disconnect.

The layer is made on Windows (by the service's worker, so it's over the
sign-in screen and UAC's prompts too; Windows 10 version 2004 and later
leave it out of screenshots and recordings), on X11 (see-through with a
compositor; without one, strokes show solid), on KDE Plasma and other
Wayland desktops with an overlay layer, and on GNOME through Xwayland. With
the agent installed as the system service on Linux and nobody signed in
there's no desktop to draw on, and viewers aren't offered Draw.

**Several people at once** (see [Together](browser.md#together)): up to 6
people can be on the computer, one in control and the others watching.

- **Who's on:** the settings page names everyone ("Sam, Kim and Ann are
  connected, and see this screen."), the chat card's title names them all
  ("Sam and Kim"), and Connection Notices says each one as they come and
  go. Chat is one conversation with all of them, each message by who wrote
  it.
- **Named pointers:** each person's pointer shows here as an arrow in their
  color with their name beside it, so you can tell who's pointing where;
  whoever's in control moves the computer's own pointer, with their name
  beside it. A pointer that stays still for 5 seconds fades. They're on the
  same see-through layer as Draw's strokes, wherever that can be made (see
  above). On Windows the layer is left out of the picture and each viewer
  draws the others' pointers itself; on Linux the picture has them.
- **You win:** when you use your own mouse or keyboard while someone is in
  control from afar, their input waits until you've stopped for a moment
  (1.5 seconds), and everyone on is told ("Alex at the computer moved the
  mouse", "Alex at the computer is typing"), at most once every 10
  seconds. On Windows the agent tells your input from its own because the
  system marks input a program sends; on X11, by the device it came from. On Wayland it can't
  tell them apart, so nothing waits (see
  [Troubleshooting](troubleshooting.md#together-several-people-on-one-computer)).
- **What belongs to whom:** files and the clipboard go only to and from
  whoever's in control; Privacy Mode, Block Keyboard and Mouse, a virtual
  display and Lock on Disconnect are theirs to turn on. Privacy Mode stays
  on until the last person who turned it on leaves or turns it off, and
  never sends anyone else away. Lock on Disconnect doesn't lock under
  someone in control who chose not to lock.

**Get Help, with more than one helper:** when the helper in control hands
over to another helper (**Hand Over**, see
[Help Someone](server.md#help-someone)), the help window says so
("Sam is helping you now.") and the session carries on without a break.
When a helper invites another (**Invite a Helper**), you're asked to allow
them first, the same way you allowed the first helper, whether they open
the invite in a browser or the Periscope app.

When someone starts sending files to the computer or downloading them from
it, a notification says so ("Alex is sending report.pdf to this computer."):
on Linux with **Stop**, which stops them all; on Windows it says to use the
tray icon, whose menu has a **Stop** for each (see
[The tray icon and settings](#the-tray-icon-and-settings)). A help session's
window says so too: type `/stop` there and press Enter.

Pressing **Stop** on the desktop's own screen-sharing indicator (GNOME, KDE)
ends the viewer's session: they're told "couldn't share its screen: sharing
was stopped at the computer", and the screen isn't taken again until someone
connects again.

When the computer will lock as someone leaves (Lock on Disconnect), the
notice that they connected says so ("It locks when they disconnect."), and
turning it on or off during their session is said too.

While someone connected has **Privacy Mode** on, every monitor here shows a
page saying who's working on the computer, and the keyboard, mouse and
sound are held (see [Privacy Mode](#privacy-mode)). **Ctrl+Alt+Del** always
ends it, and locks the computer: sign in as usual to carry on. When they
leave with it on, the computer is locked first. When they turn it off
themselves, a notification says so ("Privacy Mode Off").

If the person connected blocks the keyboard and mouse here, a notification
says so ("Keyboard and Mouse Blocked") and the tray icon's tip says it too.
**Ctrl+Alt+Del** always gives them back, and another notification says when
they work again.

When its owner or an admin uses **Power** on the computer (Sleep, Restart or
Shut Down, from its card or its page), a notice at the computer says what's
happening first ("Periscope is restarting this computer now."). The agent
installed as the service can always do it; installed for one person, it asks
the system as that person would, and the system may say no (someone else is
signed in, or it would ask for a password), which Periscope then says. See
[Sleep, restart and shut down](wake.md#sleep-restart-and-shut-down).

Each time it connects, the agent tells the server which start of the
computer it's on (Linux's boot id, or Windows' count of starts), and whether
Windows started in Safe Mode. That's how a session waiting through **Restart**
knows the computer is back from a new start, and how it shows **Safe Mode**
([Restart and Reconnect](wake.md#restart-and-reconnect)).

**Restart in Safe Mode** (Windows, the agent installed as the service): the
agent lists its service for Safe Mode with Networking
(`HKLM\SYSTEM\CurrentControlSet\Control\SafeBoot\Network\PeriscopeAgent`),
sets the next start to it (`bcdedit /set {current} safeboot network`) and
restarts with Windows' ten-second notice ("Periscope is restarting this
computer in Safe Mode now."). If the restart can't be started, both are
undone. Whenever the service or its worker starts in Safe Mode, the first
thing it does is `bcdedit /deletevalue {current} safeboot`, so the start after
is normal whatever happens next; **Restart Normally** clears it again before
restarting, in case that failed. `uninstall-service` removes the Safe Mode
listing.

## In a browser

No app needed: open your server's web page, find the computer in
**Computers** and press **Connect**. On the same network as the computer,
without a server, open `http://<computer>:8740`. See [In a Browser](browser.md).

## Uninstalling it

- **From the computer:** the tray icon's **Uninstall…**, which asks once
  more and can also forget the paired devices, password and settings. Or
  `periscope-agent uninstall` (add `--forget` to clear the settings too).
- **From the server:** an admin removes the computer with **Also uninstall
  Periscope Agent from it**. A computer that's online uninstalls at once;
  one that's off uninstalls itself when it's next on.

Either way the agent stops, its program, service, app menu entry and icons
are removed, and the computer leaves the server's list.

An agent installed as the service starts its removal first. If that can't
be started, the settings page (or the server) says so and nothing else is
undone: remove it with `sudo periscope-agent uninstall-service` on Linux,
or `periscope-agent uninstall-service` from an administrator's prompt on
Windows.

## Logs

The agent keeps **one log for each session** (from a viewer's first try
until 30 seconds after the last one leaves, so a try and its retries are one
session) and one for the time between sessions, each with the time on every
line. Each log is at most 256 KB, small enough to read whole or to paste
into a message: past that, its start (how the session
began) and its newest lines are kept, with a line saying how many were
dropped between them. A line repeated straight after itself is counted
("the line before, 340 more times") rather than written again. The newest
20 sessions are kept, 5 MB at most altogether, in:

- Windows: `C:\ProgramData\Periscope Agent\logs` (the service) or
  `%LOCALAPPDATA%\Periscope Agent\logs`;
- Linux: `/var/lib/periscope-agent/logs` (the system service) or
  `~/.local/state/periscope-agent/logs`.

On Linux each line goes to the journal too (`journalctl --user -u
periscope-agent`, or `journalctl -u periscope-agent-system` for the
service).

For more detail (each second's numbers: the picture, input, sound and the
network), turn on **Diagnostics > Detailed Logging** in the agent's
settings page, or on the computer's page on your server. **For an Hour**
turns itself off after the hour; turned on from the server, it comes back on
if the agent restarts within that hour. **Keep On** stays on until you turn
it off, through restarts and updates. The settings page lists the logs,
each with **Copy** and **Save**, and **Get Logs** on the server lists them
too (**Session with Sam**, **Between Sessions**: when, how long, how big),
each to read, filter, copy or download, to send to whoever's helping. On
Windows, **Other Output** is what didn't go through the log (a crash, say).

Each second's `agent:` line also says how long a picture took to get out:
from the screen to the encoder, in the encoder, and onto the network (the
middle value and the slowest 1%), with the largest frame sent. The viewer's
own `viewer says:` lines add how long it took to decode a picture and how
long it held one before decoding.

To keep detailed logging on for testing without either page, put `AGENT_DEBUG=1` in
`~/.config/periscope-agent/environment` and restart it with
`systemctl --user restart periscope-agent` (for the Linux service,
`/var/lib/periscope-agent/environment` and
`sudo systemctl restart periscope-agent-system`).

### Environment variables

The agent needs none. These are for troubleshooting and testing, set the
same way as `AGENT_DEBUG` above (on Windows, on the service's environment):

| Variable | What it does |
|---|---|
| `AGENT_DEBUG=1` | Detailed logging, as above. |
| `PERISCOPE_AGENT_DIR` | Where the agent keeps its settings, instead of its usual folder. |
| `PERISCOPE_SCREEN_READ=opengl` | Linux, installed for the **Whole Computer** on Wayland: reads the screen through the graphics driver's OpenGL even where VA-API could take it. For trying that way on a card that doesn't need it. |
| `PERISCOPE_GPU_PATH=0` | Windows: turns the GPU path (NVIDIA's encoder fed straight from the screen) off, as a `no-gpu-path` file in the settings folder does. |
| `AGENT_NO_DMABUF=1` | Linux: takes the screen through shared memory rather than GPU buffers. |
| `PERISCOPE_X11_DISPLAY=:N` | Linux service: capture this X display (a headless Xvfb, say) instead of the session logind names; `PERISCOPE_X11_AUTH` is its authority file. |
| `PERISCOPE_CAPTURE=drm` | Linux, run as root: reads the display's framebuffers directly (DRM/KMS), for trying that way beside a desktop session. |
| `PERISCOPE_NO_CHAT_CARD=1` | No chat card: chat messages show as notifications, with the conversation on a page in your browser. |
| `PERISCOPE_DRY_LOCK=1` | For testing only: Lock on Disconnect only logs what it would do (see above). |
| `PERISCOPE_POWER_DRY_RUN=1` | For testing only: Sleep, Restart and Shut Down only log what they would run, and answer as if they had. |
| `AGENT_PATTERN=<fps>` | Streams a moving test picture at that many frames a second instead of the screen; `AGENT_PATTERN_MONITORS=2` adds a still second monitor. |
| `AGENT_TRACE_INPUT=1` | Logs every input event and the channel it came on. |
| `AGENT_LET_GO=<seconds>` | How long the screen is kept after the last viewer leaves (for testing). |
