# Tested On

Periscope is a public preview: what's in it is built, and it's being tested
on real hardware now. This page says, for each platform and major feature,
how far that has got. It's strict on purpose:

- **Proven on real hardware**: used on a real phone, PC or server, not only
  in a test.
- **Proven in test setups only**: works in automated tests and test setups
  (virtual machines, the Android emulator, servers and networks in
  containers, simulated devices), not seen on a real one.
- **Not available**: Periscope doesn't do it on that platform.

"Proven" covers the main path. The Notes column names what's still open,
and [Troubleshooting](troubleshooting.md) has the known limits. If you try
something on hardware this page doesn't list, a
[hardware report](https://github.com/TraceApps/periscope/issues/new?template=hardware_report.yml)
helps most, whether it worked or not.

## The app

| Platform | Status | Notes |
| --- | --- | --- |
| Android phone and foldable | Proven on real hardware | An Android foldable phone, folded and unfolded. Hardware video decoding (MediaCodec). |
| Android tablet with a keyboard cover | Proven in test setups only | The emulator with a touchpad and mouse; a cover's touchpad on a real tablet is unchecked. |
| Linux (AppImage) | Proven on real hardware | A Linux desktop (KDE Plasma, Wayland, AMD graphics), hardware decoding with VA-API. Intel and NVIDIA decoding, X11, GNOME and a touchscreen are unchecked. |
| Windows (installer and zip) | Proven in test setups only | Built and checked by CI and unit tests. Not run on a real PC: hardware decoding (Direct3D 11), mouse capture, system keys and the update that swaps folders are unchecked there. |
| macOS, iPhone and iPad | Not available | No app; [In a Browser](browser.md) works from Safari, unchecked on real devices. |

## Periscope Agent

| Platform | Status | Notes |
| --- | --- | --- |
| Linux, KDE Plasma on Wayland | Proven on real hardware | A Linux desktop (KDE Plasma, Wayland, AMD graphics), encoding with VA-API. Virtual displays and more than 60 frames a second are proven in test setups only. |
| Linux, GNOME | Proven in test setups only | GNOME in a container, chat and Draw through Xwayland. Clipboard isn't available on GNOME. |
| Linux, X11 | Proven in test setups only | Xvfb and X11 in containers: Block Keyboard and Mouse, Draw, Follow Remote Window Focus. |
| Linux, NVIDIA's own driver | Proven on real hardware | A GeForce RTX 4090 (driver 620, KDE Plasma on Wayland, three monitors) with the **Whole Computer** install: picture, H.265 with NVENC, mouse and keyboard, tried by a Periscope user. H.264 starts there but hasn't carried a session. Other cards, HDR, GNOME, computers with two graphics cards in use and sign-in screens are unchecked. |
| Linux as the system service (root) | Proven in test setups only | The installed service in QEMU virtual machines with a Wayland desktop (Weston) and each of QEMU's displays, one and two screens: picture, mouse and keyboard from a browser. Real sign-in screens (SDDM, GDM), VirtualBox and Hyper-V are unchecked. |
| Windows, the agent as the service | Proven on real hardware | A Windows PC with an NVIDIA card (NVENC), the lock screen included. AMD (AMF) is unchecked on a real card. |
| Windows, newer features | Proven in test setups only | A Windows 11 virtual machine (Media Foundation and OpenH264, one monitor): see the features below. |

## Periscope Server

| Setup | Status | Notes |
| --- | --- | --- |
| Docker on an x86_64 machine, behind a tunnel | Proven on real hardware | A small home server behind a tunnel. Reverse proxies are set up the same way ([Behind a reverse proxy](server.md#behind-a-reverse-proxy)). |
| ARM (aarch64) | Not available | The image is built for x86_64 only. |
| Single sign-on | Proven in test setups only | Against Dex; Authentik, Authelia, Keycloak, Pocket ID and Google are set up the same way, unchecked. |

## Connecting to hosts (RDP, VNC, SSH)

| Feature | Status | Notes |
| --- | --- | --- |
| SSH and SFTP | Proven on real hardware | OpenSSH on Linux machines. Agent forwarding, jump hosts and keyboard-interactive sign-in are proven against OpenSSH in test setups. |
| RDP to a Linux desktop (KDE's krdp) | Proven on real hardware | krdp keeps its own size and sends no sound. |
| RDP to Windows | Proven in test setups only | A Windows 11 virtual machine: clipboard files both ways, drag and drop. Folder sharing, the microphone and Remote Desktop Gateway are unchecked against Windows. |
| VNC | Proven in test setups only | TigerVNC and libvncserver in containers. |
| VNC to a Mac (Apple Remote Desktop sign-in) | Proven in test setups only | A simulated Mac only. |
| Wake-on-LAN | Proven in test setups only | Simulated networks and routers; whether a real computer wakes depends on its board and network settings. |

## Agent features

| Feature | Status | Notes |
| --- | --- | --- |
| Sessions in the app and the browser: picture, sound, clipboard, files, monitors | Proven on real hardware | A Linux desktop and one Windows PC, direct and through the relay. |
| Connecting across the internet (direct, the relay, HTTPS only) | Proven on real hardware | Direct depends on the routers on both ends. |
| Browser viewer and web console | Proven on real hardware | Chromium-based browsers. Firefox and Safari are unchecked. |
| Help Someone from a browser (Share My Screen) | Proven in test setups only | Chromium's stand-in screen on Linux; real Windows, macOS and ChromeOS screens are unchecked. |
| Get Help on an Android phone | Proven in test setups only | A stand-in for the phone on a Linux desktop, against a real server and the browser viewer. Nothing has run on a real phone: the capture prompt, gestures, typing, rotation, files, sound, the pointing ring and notifications are unchecked there. |
| Periscope Help for Windows | Proven in test setups only | A Windows 11 virtual machine; unsigned. |
| Together, Invite a Helper, Hand Over | Proven in test setups only | Three browsers on Linux and on a Windows 11 virtual machine; the app's invite on Linux. |
| Draw | Proven in test setups only | KDE Plasma, GNOME through Xwayland and X11 in test setups, the Android emulator, a Windows 11 virtual machine. |
| Privacy Mode | Proven in test setups only | Windows 11 virtual machine with the agent as the service. Not available on Linux. |
| Block Keyboard and Mouse | Proven in test setups only | X11 in a container; Windows built, unchecked on a PC. Not available on Wayland. |
| Restart and Reconnect, Restart in Safe Mode | Proven in test setups only | Linux and a Windows 11 virtual machine. Sleep and Shut Down through the agent are unchecked on a PC. |
| Lock on Disconnect | Proven in test setups only | Linux without really locking; Windows built, unchecked. |
| Run Command | Proven in test setups only | Linux agents run as a person, and a Windows 11 virtual machine (as SYSTEM and as the signed-in person). |
| Leave a Note | Proven in test setups only | Linux on Wayland; Windows built, unchecked. |
| Follow Remote Cursor and Window Focus | Proven in test setups only | Linux and a one-monitor Windows 11 virtual machine; two real monitors are unchecked. |
| Session Reports | Proven in test setups only | Linux; Periscope Help's own log on Windows is unchecked. |
| Port Forwarding | Proven in test setups only | The Linux app, direct and through the relay. Windows and Android as the forwarding device are unchecked. Not available in the browser. |
| Pen Pressure | Proven in test setups only | Synthetic pens, read back on Linux and a Windows 11 virtual machine. A real S Pen, Apple Pencil or Windows pen is unchecked, and so is the browser's eraser end. |
| Recordings kept on the server | Proven in test setups only | Linux and a Windows 11 virtual machine; sound in a recording proven by tests only. |
| Remote Printing | Proven in test setups only | Linux with CUPS in a test setup, and a Windows 11 virtual machine with one account. |
| Game controllers | Proven in test setups only | Virtual Xbox controllers on Linux and Windows. |
| Virtual display | Proven in test setups only | KDE Plasma 6, and Windows with the Virtual Display Driver in a virtual machine; a PC with no monitor plugged in is unchecked. |
| Mouse capture for games | Proven in test setups only | The browser, Android and Linux (X11 and Wayland); the Windows app's is unchecked. |

## Not checked anywhere

- Screen readers (NVDA, VoiceOver, TalkBack, Orca): labels and roles are
  in place, but nothing has been checked end to end.
- HDR, and a computer with no monitor plugged in.
