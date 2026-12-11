# VNC and Macs

VNC reaches almost anything with a screen: **Macs** (Screen Sharing is VNC),
**Raspberry Pis**, and Linux desktops running TigerVNC, TightVNC, x11vnc,
wayvnc and others.

## Macs

Turn on **Screen Sharing** on the Mac (System Settings > General > Sharing).
Then, in Periscope, give the host the **Mac's own username and password**,
the ones you sign in to the Mac with. That's all; the separate "VNC viewers
may control screen with password" option isn't needed.

Leave the username empty only if you did set that VNC-only password on the
Mac and would rather use it.

!!! tip "Terminal and files too"
    Turn on **Remote Login** in the same Sharing settings to reach the Mac
    over SSH as well: a terminal, the [file browser](files.md), and the
    Mac's details under Edit Host > System.

## Other VNC servers

Most VNC servers take a password only: leave the username empty and put the
VNC password in the password field. A server set up to sign in with user
accounts (TigerVNC's `PlainUsers`, for one) takes a username and password
instead.

**UltraVNC** on Windows with its Windows sign-in (MS-Logon II) takes a
Windows username (`DOMAIN\name` works) and its password. As UltraVNC's own
viewer warns, that sign-in protects the password only weakly and doesn't
encrypt the session: use it on a network you trust, or through an SSH host.

## The desktop

- **Resolution** (Edit Host > Display): **Match This Device** sizes a
  virtual desktop (TigerVNC's, for one) to the window and follows it; a real
  screen keeps its own size. A fixed size is asked for where the server
  allows it, and **Server's Own Size** never asks. A desktop that changes
  size on its own (a new resolution, a monitor plugged in) resizes to match.
- **Monitors**: a desktop made of several monitors (TigerVNC and other
  servers that report each screen) gets the same **Monitors** button as
  RDP, to show one or all of them.
- **View Only**, **Picture-in-Picture**, **Show Performance**, **Save
  Screenshot** and **Record Session** work as in [RDP](rdp.md#the-desktop).
- **Keys by position** on servers that take them (QEMU, and so libvirt and
  Proxmox consoles, and TigerVNC): the remote's own keyboard layout decides
  what a key types, as with a keyboard plugged into it.
- **Back and forward mouse buttons** work where the server takes them.
- **The clipboard** carries text in any language with servers that have the
  extended clipboard (TigerVNC, and servers built on libvncserver such as
  KDE's Desktop Sharing and x11vnc); others get Latin-1 only, and so does
  an x11vnc built on libvncserver 0.9.14 or older, which drops the rest.
  x11vnc also ignores what you paste in its first 15 seconds.

## Encryption

Periscope encrypts a VNC session whenever the server offers it. TigerVNC,
servers built on libvncserver, and QEMU do, through VeNCrypt:

- **With a certificate:** the first time, Periscope shows the server's
  certificate and asks whether to trust it, as it does for RDP. After that,
  a different certificate stops the connection before any password is sent
  and asks again.
- **Without one** (anonymous TLS, TigerVNC's default): everything is
  encrypted, but the server's identity isn't checked.

RealVNC Server (on older Raspberry Pi OS, for one) encrypts its own way,
RSA-AES, which Periscope also speaks: its key is asked about the first time,
like a certificate.

Session Info in the session's menu says which. Plain VNC isn't encrypted at
all; on a network you don't trust, connect through an SSH host (Edit Host,
Connect Through).

## Speed

Periscope asks VNC servers that support it (TigerVNC, TightVNC, libvncserver
and others using the Tight encoding) to send photos and video as JPEG, which
is far quicker over Wi-Fi, a VPN or mobile data. How much depends on
**Quality**:

| Quality | Picture |
| --- | --- |
| Best | Lossless: every pixel exact, for a fast network |
| Automatic | High-quality JPEG where it helps |
| Balanced | Medium JPEG, more compression |
| Low Bandwidth | Low JPEG and the most compression |

Set it app-wide in Settings, or per host in Edit Host > This Host Only.

## What VNC can't do

VNC has no standard way to carry sound or files. For files, use the
[file browser](files.md) over SSH.

VNC only knows where the pointer is, not how the mouse moved, so **Capture
Mouse** moves the pointer by as much as the mouse goes and stops at the
screen's edges. Games that turn the view with the mouse need an agent, or
RDP to a computer that takes relative mouse movement.
