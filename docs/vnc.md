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
VNC password in the password field.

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
