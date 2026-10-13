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
screen's edges. Games that turn the view with the mouse need an agent (RDP
carries only where the pointer is too, for now).
