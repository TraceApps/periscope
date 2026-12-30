<h1 align="center">Periscope<br/><sup><sup><sub>from <a href="https://traceapps.github.io/docs/">TraceApps</a></sub></sup></sup></h1>

<p align="center"><b>All your computers, from anywhere</b></p>

<p align="center">Remote desktops, terminals and files in one app, and your own remote access platform to go with it.<br/>
Self-hosted, end-to-end encrypted, no accounts with anyone but you.<br/>
<b>Free for any use, work included: no device, user or session limits.</b></p>

<p align="center">
  <img src="docs/assets/periscope.png" alt="Periscope" width="160" />
</p>

<p align="center">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
  <a href="https://github.com/traceapps/periscope/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/traceapps/periscope?include_prereleases&label=release&color=orange"></a>
  <a href="https://github.com/traceapps/periscope/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/traceapps/periscope/total?label=downloads&color=brightgreen"></a>
  <a href="https://github.com/traceapps/periscope/stargazers"><img alt="Stars" src="https://img.shields.io/github/stars/traceapps/periscope?style=social"></a>
  <a href="docs/install.md"><img alt="Platform" src="https://img.shields.io/badge/platform-Android%20%7C%20Linux%20%7C%20Windows%20%7C%20Docker-lightgrey"></a>
  <br/>
  <a href="https://traceapps.github.io/periscope/"><img alt="Documentation" src="https://img.shields.io/badge/docs-traceapps.github.io-8A2BE2?logo=readthedocs&logoColor=white"></a>
  <a href="https://github.com/traceapps/periscope/pkgs/container/periscope-server"><img alt="GHCR" src="https://img.shields.io/badge/ghcr.io-traceapps%2Fperiscope--server-181717?logo=github&logoColor=white"></a>
  <a href="https://hub.docker.com/r/traceapps/periscope-server"><img alt="Docker Hub pulls" src="https://img.shields.io/docker/pulls/traceapps/periscope-server?logo=docker&logoColor=white&label=docker%20pulls&color=2496ED"></a>
  <a href="https://hosted.weblate.org/engage/periscope/"><img alt="Translation status" src="https://hosted.weblate.org/widget/periscope/svg-badge.svg"></a>
</p>

<p align="center">
  <b>Mac and iPhone:</b> Periscope has no Mac or iPhone app, because building and testing them needs a Mac and an iPhone.
  <a href="https://ko-fi.com/traceapps">Chip in on Ko-fi</a>. Periscope stays free either way.
</p>

---

> [!NOTE]
> **Periscope is a public preview.** Everything planned for this round is
> built, and it's being tested on real hardware now. Some of it has only
> run in test setups (virtual machines, emulators, simulated servers), so
> expect rough edges, and please [report what you find](https://github.com/traceapps/periscope/issues/new/choose),
> what works as much as what doesn't. [Tested On](docs/tested-on.md) says
> what has been proven where.

**Jump to:** [What it is](#what-periscope-is) · [Status](#status) · [Tested On](docs/tested-on.md) · [Install](#install) · [Env vars](#env-vars) · [Docs](https://traceapps.github.io/periscope/)

---

## What Periscope is

Periscope is two things that work together.

**A remote access app** for Android, Linux and Windows that speaks the
protocols your computers already have: **RDP** (Windows, and Linux desktops
such as GNOME and KDE Plasma), **VNC** (Macs, Raspberry Pis, most Linux
desktops) and **SSH** with an SFTP file browser, plus **Wake-on-LAN** that
wakes a sleeping machine before connecting to it. It's built for phones,
foldables and tablets as much as for a desk.

**A self-hosted remote access platform**, for when a computer is behind
someone else's router, or you want more than a protocol gives you:

- **Periscope Agent** runs on the computer (Linux and Windows). It
  streams the screen with the graphics card's own H.264 encoder, at up to
  the monitor's refresh rate, with sound, clipboard (text, pictures and
  files), file transfer and every monitor, and lets a viewer draw on the
  screen (laser, pen, highlighter, arrow, box) to show the person there
  what they mean.
- **Periscope Server** is one Docker container on a machine you own. People
  sign in to it, see the computers they may reach, add new ones with an
  install link, and connect from anywhere, straight to the computer where
  the network allows and through the server's relay where it doesn't.
- **Any browser** can be the viewer: open the server's web page, press
  Connect, and you're on the computer's desktop, touch and keyboard
  included, with nothing to install.

It's built to replace **TeamViewer**, **AnyDesk**, **RustDesk** and **Chrome
Remote Desktop** for the computers you look after, and **Microsoft Remote
Desktop**, **Remmina**, **Termius** and **bVNC** as the app you reach them
with. The app is fully useful without a server: point it at an RDP, VNC or
SSH host and go.

How the self-hosted part compares (their own pages and licenses as of
December 2026; check them before you choose):

| | Free for work use | On your own server | In the free, self-hosted version |
|---|---|---|---|
| **Periscope** | Yes, with no limit on computers, people or sessions | Yes, one container | Web console, accounts and roles, two-step sign-in, single sign-on, Activity log, the full desktop in a browser |
| **RustDesk** | Yes (open source) | Yes | The ID and relay server; the web console, accounts, single sign-on, audit log and web client are in the paid [Server Pro](https://rustdesk.com/pricing/) |
| **AnyDesk** | The free version is for personal use only | In its paid On-Premises edition | No free self-hosted version |
| **TeamViewer** | The free version is for personal use only | Not in the free version | No free self-hosted version |
| **Apache Guacamole** | Yes (open source) | Yes | Users, groups and permissions, connection history and session recording (with its database extension), all in a browser (no apps of its own); two-step sign-in and single sign-on as further extensions |

**Who it's for:**

- **People who look after their own computers:** a home lab, a desktop
  left at home, a media server, a Raspberry Pi in a cupboard.
- **The family's IT person:** help a relative with a link they open, a code
  they read out and nothing left installed afterwards.
- **Small teams:** one server, accounts with roles, computers shared with
  the people who need them, and an activity log of who connected where.

### How it fits together

```mermaid
flowchart LR
  subgraph You
    app["Periscope app<br/>(Android, Linux, Windows)"]
    browser["A browser"]
  end
  server["Periscope Server<br/>(Docker: web interface,<br/>accounts, relay)"]
  subgraph Computers
    agent["Periscope Agent<br/>(Linux, Windows)"]
    rdp["RDP, VNC or SSH hosts"]
  end
  app -- "sign in, find computers" --> server
  browser -- "sign in, Connect" --> server
  agent -- "always connected" --> server
  app == "direct, or through the relay" ==> agent
  browser == "direct, or through the relay" ==> agent
  app == "RDP, VNC, SSH" ==> rdp
```

The server brokers each connection and relays it only when the two ends
can't reach each other; the picture, sound, input and files go straight
between device and computer whenever they can.

## Principles

- **Self-hosting is and will remain free.** The app, the agent, the server
  and their source code will never be paywalled.
- **No trackers, no analytics, no telemetry.** The only things Periscope
  contacts outside your own server are listed in
  [What Periscope Contacts Outside Your Server](docs/security.md#what-periscope-contacts-outside-your-server),
  each with how to turn it off.
- **Your connections are yours.** Every agent connection is encrypted end to
  end (WebRTC, DTLS) between the device and the computer; each side's
  identity is pinned, so not even your own server can read or alter a
  session it relays. (A browser that can't connect directly or through the
  relay, the web terminal and the web console's own RDP and VNC go through
  the server instead: the docs say exactly [what it can
  see](docs/security.md#what-the-server-can-and-cant-see).)
- **Open source under AGPL-3.0.** Every line that touches your screen,
  your files and your passwords is readable.

---

![Periscope's Computers page: five computers as cards with their last picture or terminal screen, online, asleep and offline, with Kind, Tags and sort filters](docs/screenshots/01-computers.png)

![A remote desktop session: the session bar at the top with the computer's name, mouse mode, fit and special keys, and the special keys row along the bottom](docs/screenshots/02-session.png)

![The Recordings page: recorded sessions listed by computer with who took part, when, how long and how large](docs/screenshots/03-recordings.png)

<p>
  <img src="docs/screenshots/04-computers-phone.png" width="300" alt="The Computers page on a phone: five computers with status, address and tags, and the Computers, Sessions, Files and You tabs along the bottom">
  <img src="docs/screenshots/05-server-overview-phone.png" width="300" alt="The Server Overview page on a phone: what needs attention, such as backups and two-step sign-in, and what's fine">
</p>

---

## Status

Periscope is a public preview: every protocol works end to end in the app,
and the agent and server are newer. "Working" below means it works in use;
where something has only been proven in a test setup or not at all, the
line says so. [Tested On](docs/tested-on.md) gathers it by platform and
feature.

### The app

| Area | State |
|---|---|
| Host manager, tags, search, reachability | Working |
| Wake-on-LAN | Working in test setups (simulated networks and routers) |
| Several Wake-on-LAN routers, each for its own networks and VLANs | Written; tested against simulated routers only |
| SSH terminal with host key verification | Working |
| Find in the terminal, scrollback included | Working |
| SSH agent forwarding | Working, tested against OpenSSH |
| SSH through a jump host (Connect Through, ProxyJump), chains included | Working, tested against OpenSSH |
| Two-step SSH sign-in (verification codes, keyboard-interactive) | Working, tested against a keyboard-interactive server |
| Import from `~/.ssh/config` | Working, checked against `ssh -G` |
| SSH keys: generate, import, install on host | Working |
| SFTP file browser: upload, download, rename, delete | Working |
| Two-pane file browser on wide screens; Files from RDP and VNC hosts | Working |
| RDP clipboard files, both directions | Working, tested against a Windows 11 virtual machine |
| Copy files on Linux, paste on the remote; drag and drop onto a session | Working, tested against a Windows 11 virtual machine |
| Copy files on the remote, paste on Linux, fetched only as they're pasted (FUSE) | Working, tested against a Windows 11 virtual machine |
| Operating system detection and logos | Working (SSH, SSH banner, VNC version); machines behind one address told apart by their trusted keys |
| Diagnostic logging, shared, copied or saved | Working |
| SSH port forwarding: local, remote, SOCKS | Working |
| VNC and RDP through an SSH host (Connect Through) | Working |
| System keys (Alt+Tab, Windows key) sent to the remote | Working on Linux; written for Windows, untested there |
| Command bar (Ctrl+K: "wake kitchen", "files media"), keyboard shortcuts (Ctrl+/ lists them) | Working |
| Own title bar on Linux and Windows | Working |
| Several sessions at once, as tabs you can move and group | Working |
| Per-monitor view of multi-monitor RDP desktops | Working where the server maps a surface per monitor |
| Find hosts: local network (mDNS and a port sweep) and Tailscale | Working |
| VNC | Working, tested against TigerVNC and libvncserver in containers (Tight with JPEG by quality, ZRLE, CopyRect, Raw) |
| VNC sign-in with a Mac's own account (Apple Remote Desktop auth) | Written; tested against a simulated Mac only |
| Encrypted VNC (TLS, RealVNC's RSA-AES) and UltraVNC's Windows sign-in (MS-Logon II) | Working in test setups only |
| RDP | Working (EGFX: RemoteFX Progressive, H.264 AVC420, planar, ClearCodec; keyboard, mouse, wheel) |
| Clipboard sharing (text, both directions, VNC and RDP) | Working |
| Remote pointer shapes (VNC and RDP) | Working |
| RDP audio playback (PCM and Opus) | Working; krdp sends none |
| RDP desktop sized to the window, resized live | Working where the server allows; krdp keeps its own size |
| Credential storage in the system keychain | Working |
| Frame pipeline (Rust to platform texture) | Working, benchmarked |
| Sessions kept alive in the background (Android) | Working, with a notification and Disconnect All |
| Picture-in-picture (Android, and a small window on Linux and Windows) | Working |
| View Only, Recent Hosts, and `ssh://`, `vnc://` and `rdp://` links | Working |
| Hardware video decoding on Android (H.264 from a remote desktop, checked against the app's own decoder first) | Working |
| App lock: PIN (Argon2id) and fingerprint or face | Working |
| Encrypted backup and restore (Argon2id, XChaCha20-Poly1305) | Working |
| Synced Connections: hosts, keys and snippets kept on a Periscope Server, locked with a sync passphrase it never sees, merged host by host between devices | Working |
| Import from .rdp files, Remmina and aRDP; open .rdp files on Android | Working |
| Quick Connect from the search bar | Working |
| Remote keyboard layouts (11), AltGr | Working over RDP |
| Automatic MAC address lookup for Wake-on-LAN | Working: Windows (NetBIOS), Avahi, an SSH relay, or a desktop's ARP table |
| Launcher shortcuts, a home screen widget and a Wake-on-LAN Quick Settings tile (Android) | Working |
| SSH snippets and a terminal key bar | Working |
| RDP folder sharing | Written; Android and Linux (not Windows); untested against Windows |
| RDP microphone | Written; untested against Windows |
| Remote Desktop Gateway | Written; untested against a gateway |
| Foldable and tablet layouts | Working |
| In-app updates | Working: APK on Android, AppImage on Linux, installer or zip on Windows (the Windows update that puts the old version back if the new one fails: built, not tried on a PC) |

### Periscope Agent and Periscope Server

| Area | State |
|---|---|
| Agent on Linux (Wayland, KDE Plasma tested; the desktop's remote desktop portal) | Working |
| Screen capture from the graphics card, H.264 encoding on it (VA-API: AMD and Intel) | Working on AMD, 60 fps at 1080p; more than 60 frames a second proven in test setups only; Intel unchecked |
| H.264 and H.265 on an NVIDIA card with its own driver on Linux (NVENC), and its Wayland screen for the whole-computer install | Working on a GeForce RTX 4090 (KDE Plasma, three monitors); other cards unchecked |
| H.264 in software where no graphics card encodes it (most virtual machines), or on Windows no encoder of its own (Safe Mode) | Working (OpenH264) |
| Every monitor, or one at a time, picked while connected | Working |
| Follow Remote Cursor and Follow Remote Window Focus (the view goes to the monitor the pointer or window in use goes to) | Working in test setups (Linux, a one-monitor Windows 11 virtual machine); two real monitors unchecked; window focus on Windows and X11 only |
| Sound, with mute | Working |
| Clipboard both ways: text, pictures and files (Wayland data control: KDE Plasma, Sway, Hyprland) | Working; not on GNOME |
| Files: browse, send, fetch, drag and drop, copy and paste | Working |
| Cancel for every transfer, and Stop for the person at the other end (the agent's tray menu, a phone being helped) | Working; Windows tray built, not tried on a PC |
| Quality that follows the network (bitrate, frame rate, then size) | Working, tested on a narrowed relay |
| Connection quality shown (green, amber, red) with round trip and path | Working |
| Reconnecting in place after a network change (Wi-Fi to mobile data and back) | Working, app and browser |
| Connecting where only web traffic gets through (UDP blocked, or the server behind a Cloudflare Tunnel): through the server over HTTPS | Working; the server can see that session, and the viewer says so |
| Ways in: pairing with a typed code, allow once, password, one-time code, ask every time (Allow, Allow 10 Min, View Only or Deny at the computer) | Working; the Windows question tried on a Windows 11 virtual machine |
| Tray icon and a settings page on the computer | Working |
| Connection Notices at the computer when someone connects and leaves | Working |
| Uninstall from the computer, or by an admin from the server | Working |
| Server in Docker: accounts, roles, invites, password policy, a health check | Working |
| Signed-In Devices (End, End All Others), and `periscope-server reset-password` for a locked-out admin | Built; proven by automated tests only |
| Alerts: a computer offline, failing backups, a filling disk (webhook or email) | Offline alerts working; backup and disk alerts proven by automated tests only |
| Two-step verification (authenticator codes, recovery codes) | Working |
| Single sign-on (OpenID Connect: Authentik, Authelia, Keycloak, Pocket ID, Google; tested against Dex) | Working against Dex in a test setup; the named providers unchecked |
| Adding computers: install links, deploy keys for many, shared computers | Working |
| Pushed agent updates (Deploy, Update All) | Working |
| Help Someone: a one-off link or QR code, nothing left installed | Proven in test setups only (Chromium's stand-in screen on Linux) |
| Session Reports for help sessions: who helped, what was asked and answered, the chat, files and the agent's log, kept 90 days, export to text, CSV or JSON | Proven in test setups only (Linux) |
| Recordings kept on the server (Record Sessions): every session on a joined computer recorded by its agent without re-encoding, played in the browser, downloaded as MP4, kept 30 days within 10 GB by default, for admins and the computer's owner | Proven in test setups only (Linux, a Windows 11 virtual machine) |
| Share links: watch one computer for 15 minutes to 7 days, optionally a number of opens, asked at the computer first | Working |
| Sessions (who is connected where, with End Session) and Server Overview (what's worth checking) | Working |
| Get Help in any computer's browser: watch-only screen sharing with pointing and chat (Windows, Mac, Chromebook, Linux) | Proven in test setups only (Chromium's stand-in screen on Linux) |
| Periscope Help for Windows: control for one session from a download, nothing installed, handed over from watching without a new code | Proven in test setups only (a Windows 11 virtual machine); unsigned |
| Keep Periscope Agent after being helped (asks every time), and a tip on RDP and VNC hosts for adding it | Built; proven by automated tests only |
| Get Help on an Android phone: its screen shared, taps and typing through Accessibility, files both ways, its sound | Proven in test setups only (a stand-in for the phone on a Linux desktop), not on a real phone |
| Block Keyboard and Mouse while helping (owners and admins; Ctrl+Alt+Del takes them back) | Proven in a test setup on Linux (X11 in a container); Windows built, not tried on a PC |
| Privacy Mode: the computer's screens hidden behind a page saying who's working on it while you see the desktop, its keyboard, mouse and sound held, locked when you leave (owners and admins; Ctrl+Alt+Del ends it) | Windows 10 (2004) and later with the agent as the service, tried on a Windows 11 virtual machine, not on a PC; not on Linux |
| Run Command on one computer or many (owners and admins; as the agent's account or the signed-in person, PowerShell or sh, live results, Stop, kept 7 days; off for the server or at a computer) | Tested on Linux (a test setup, 2 agents and an older one) and a Windows 11 virtual machine (the service: as SYSTEM and as the signed-in person); not on a PC |
| Port Forwarding in an agent session: a port on your device (127.0.0.1 only) reaches a service on the computer, or with its permission another computer near it, with no SSH (owners and admins; off at the computer in the agent's settings; Activity records each) | App on Linux, Windows and Android; tested on Linux (a test setup, direct and through the relay); the browser viewer and web console show it as app-only |
| Remote Printing: what a program on the computer prints to its Periscope printer comes to you as a PDF, to print (in the system's own print dialog or PDF app, never read by Periscope itself) or save; only from the account whose session you're viewing (Windows on the built-in Microsoft Print To PDF driver, Linux through CUPS; Activity records each) | App and browser viewer; tested on Linux (CUPS in a test setup) and a Windows 11 virtual machine |
| Sleep, Restart and Shut Down through the agent, no SSH login needed | Restart tried on a Windows 11 virtual machine, Sleep and Shut Down built, not tried on a PC |
| Restart and Reconnect: the session waits through a restart and connects again by itself, for every viewer that was on it (app, browser viewer, web console card and page) | Tried on Linux (a test setup) and on a Windows 11 virtual machine |
| Restart in Safe Mode (Windows, the agent installed as the service), with a Safe Mode chip and Restart Normally | Tried on a Windows 11 virtual machine, not on a PC |
| Lock on Disconnect (the computer locks when the last person controlling it leaves) | Linux tried without locking (a dry run); Windows built, not tried on a PC |
| Together: up to 6 people on one computer from one picture, one in control and the rest watching (Join from In Use, Ask, Give and Take Control, Remove, Invite), everyone's named pointer at the computer and on every viewer, the person at the computer winning, a slow watcher never slowing the others (app, browser viewer, web console) | Tested on Linux (a test setup, 3 browser viewers) and a Windows 11 virtual machine (the service: three browsers, pointers on the console and not in the picture, the person's own mouse and keyboard winning, Privacy Mode with three on); on Wayland the person's own mouse can't be told from Periscope's |
| Get Help with more than one helper: Invite a Helper (a one-time link, asked of the person being helped, opened in a browser or pasted into the Periscope app) and Hand Over, on a Windows or Linux computer being helped (a phone or browser being helped keeps one helper) | Tested on Linux (a test setup, 3 browser viewers) and a Windows 11 virtual machine (three browsers on the service, Get Help with Invite a Helper and Hand Over); the app's invite in the Linux test setup (its sign-in, its offer and session, used and run-out invites) |
| Activity log, with undo for what changed, and export to CSV or JSON | Working |
| Server backups: scheduled in the server's own time zone, downloads locked with a passphrase (`age -d` opens them), fresh copies fetched from elsewhere with a token | Built; proven by automated tests only |
| Web console: SSH terminals and RDP/VNC desktops in the browser (an admin turns it on), with the app's terminal settings, Trusted Servers and Files at the shell's folder | Working |
| Web console: Wake-on-LAN and Wake Routers, Ctrl+K command bar, installs as an app from the browser | Working |
| The web console learns what a host runs and its MAC over SSH, as the app does | Tested against OpenSSH in a test setup |
| Browser viewer: touch, keyboard, monitors, files, clipboard, sound | Working |
| Game controllers as virtual Xbox controllers (browser, Android, Linux and Windows app) | Working in test setups (virtual Xbox controllers) |
| A pen as a pen at the computer: pressure, tilt, eraser and barrel button, for drawing programs (app and browser viewer; Windows 10 1809 or later, Linux X11 and Wayland through uinput) | Proven in test setups only, with synthetic pens: Linux (read back with libinput) and a Windows 11 virtual machine (read back as a program's pen messages) |
| Mouse capture for games | Working in test setups in the browser, on Android and Linux (X11 and Wayland); Windows app built, not tried on a PC; RDP sends relative movement to a computer that takes it (else, as VNC always does, moves the pointer by as much) |
| Direct connections across the internet (STUN), relay when there's no way | Working; direct across networks depends on the routers |
| Agent on Windows (DXGI, Media Foundation/NVENC/AMF, a service for the whole computer by default) | Working on a PC with an NVIDIA card (NVENC); AMD (AMF) unchecked |
| Virtual display at the viewer's size and refresh rate (KDE Plasma 6; Windows with the Virtual Display Driver) | Working in test setups (KDE Plasma 6; Windows in a virtual machine) |
| Game Mode: smooth motion and the least delay first | Working |
| Chat between the viewer and whoever's at the computer (Sent, Seen and typing; a card at the computer, a notification when Periscope isn't in front) | Working |
| Leave a Note: a message for whoever uses the computer next, on a card there once nobody's connected (from a session, or the computer's page while it's offline; Delivered and Read on the page) | Proven in a test setup on Linux (Wayland); Windows built, not tried on a PC |
| Draw on the computer's screen (laser, pen, highlighter, arrow, box, Keep): from the app and the browser viewer, while controlling or only watching, over everything at the computer with "(name) is drawing", clicks going through; on a phone or browser being helped too | Proven in test setups only: Linux (KDE Plasma, GNOME through Xwayland, X11 with and without a compositor), the Android emulator, and a Windows 11 virtual machine (the service over the signed-in desktop and over UAC's prompt, and a person's own agent; left out of the picture, clicks go through); Share My Screen shows it in the page only (a browser can't draw over other windows) |
| H.265 (HEVC) where both ends support it | Working |
| Hardware decoding in the Linux and Windows app (VA-API, Direct3D 11) | Working on Linux (AMD tested); Windows built, not tried on a PC |
| Pictures straight from the graphics card to the screen (Linux app on Wayland) | Working in tests; Windows built, off unless `PERISCOPE_ZERO_COPY=1` is set |
| Recording a session (the app: MP4 with the agent's sound; the browser: WebM) | Working |

---

## Apps

- **Android.** Signed APK on the [Releases page](https://github.com/traceapps/periscope/releases), Android 8.0 and up. It updates itself.
- **Linux.** An AppImage on the Releases page (x86_64 and aarch64), for Linux with glibc 2.39 or later (Ubuntu 24.04, Debian 13, Fedora 40 and newer). It updates itself.
- **Windows.** An installer, or a zip to run without installing, on the Releases page. It updates itself.
- **Any browser.** The server's web page is a full client: computers, remote desktops (agent, RDP and VNC), terminals and files, with nothing to install.
- **macOS and iOS.** Not available (see Support).

---

## Install

**The app** needs nothing else: point it at an RDP, VNC or SSH host and go. See [Install](docs/install.md).

The Windows files aren't signed yet. Periscope has applied to the SignPath Foundation for free code signing: see the [Code Signing Policy](docs/code-signing.md).

**Periscope Server** is one container on an always-on machine, behind HTTPS (a Cloudflare Tunnel or any reverse proxy), with one UDP port forwarded for the relay. Published to two registries with the same tags, for x86_64 (amd64) machines: `ghcr.io/traceapps/periscope-server` (primary) and `traceapps/periscope-server` on [Docker Hub](https://hub.docker.com/r/traceapps/periscope-server) (mirror). The `dev` tag follows the pre-releases, this preview included. The snippet below uses GHCR; swap in `traceapps/periscope-server:dev` if that suits your setup. Minimal `compose.yml`:

```yaml
services:
  periscope:
    image: ghcr.io/traceapps/periscope-server:dev
    container_name: periscope
    restart: unless-stopped
    ports:
      - "28740:28740"      # web page, the app, the agents (HTTPS via your proxy)
      - "28740:28740/udp"  # the relay
    environment:
      PUID: 1000
      PGID: 1000
      PERISCOPE_PUBLIC_URL: https://periscope.example.com
      PERISCOPE_RELAY_ADDRESS: relay.example.com:28740
    volumes:
      - periscope-data:/data
volumes:
  periscope-data:
```

```bash
docker compose up -d
```

On first start the log (`docker compose logs periscope`) shows a setup link with a one-time code; open it to create the first admin account. [DEPLOY.md](rust/crates/periscope-server/DEPLOY.md) has every step, and [Periscope Server](docs/server.md) in the user guide covers using it.

**Periscope Agent** goes on each computer. From the server's web page, **Add Computer** gives a one-line install command for it (Linux or Windows). Without a server, download the agent from the [Releases page](https://github.com/traceapps/periscope/releases) (`periscope-agent-linux-x86_64`, `periscope-agent-linux-aarch64` or `periscope-agent-windows-x64.exe`) and run it with `install` on the computer, then add it in the app as an **Agent** host. See [Periscope Agent](docs/agent.md).

---

## Env vars

The server's settings, all optional but the first two:

| Variable | Default | Purpose |
|---|---|---|
| `PERISCOPE_PUBLIC_URL` | - | The address people open, e.g. `https://periscope.example.com`. Also decides whether cookies need HTTPS. |
| `PERISCOPE_RELAY_ADDRESS` | - | The relay's address and UDP port from outside, or `off` behind a tunnel that carries no UDP. |
| `PERISCOPE_PORT` | `28740` | The web page, the API, and the relay on UDP. |
| `PERISCOPE_DATA` | `/data` in the image (otherwise `data` in the folder the server is started from) | The data folder: one SQLite file plus backups. |
| `PERISCOPE_STUN` | Cloudflare's and Google's | Public address services for direct connections across the internet, or `off`. |
| `PERISCOPE_SMTP_*` | - | Email for invites, password resets and alerts. |
| `PERISCOPE_OIDC_*` | - | A single sign-on provider (Authentik, Authelia, Keycloak, Pocket ID, Google). |
| `PERISCOPE_ALERT_WEBHOOK` | - | Where alerts go: a watched computer offline, failing backups, a filling disk (ntfy, Gotify, Apprise, Discord, Slack). |
| `PERISCOPE_BACKUP_SCHEDULE` | - | Server backups: `off`, `daily`, `weekly` or `monthly`. |
| `TZ` | system's (UTC in the container) | The server's time zone, which scheduled backups follow (e.g. `Europe/Berlin`). |
| `PERISCOPE_WEB_TERMINAL` | - (off) | `on` lets people open SSH terminals and RDP and VNC desktops in the web console (Server > Features > Web Terminal and Remote Desktops). |
| `PERISCOPE_TRUSTED_PROXIES` | - (one proxy) | How many reverse proxies stand in front, so sign-in limits and Activity see real addresses: `2` for a tunnel in front of a proxy, `0` for none. |

Environment values take priority over the web page's Server settings and lock them there. The full list, with every option, is in [Settings from the environment](docs/server.md#settings-from-the-environment).

---

## Data persistence

Everything the server keeps is one SQLite file in its data folder, with its backups beside it. Mount `/data` and the container is otherwise stateless. The app keeps its hosts in its own folder and its passwords and keys in the system keychain.

## Updating

```bash
docker compose pull
docker compose up -d
```

The database migrates on start. Agents update from the server (**Deploy**, **Update All**), and the app updates itself.

---

## Tech stack

The app is Flutter (Android, Linux, Windows), with Rust for the protocols (IronRDP, vnc-rs, str0m for WebRTC) bridged by flutter_rust_bridge, and SSH in Dart (dartssh2). Periscope Agent is Rust (PipeWire, VA-API, DXGI, NVENC, AMF, Media Foundation). Periscope Server is Rust (axum, SQLite, russh for the web terminal) with a Svelte 5 web console built in, published as a Docker image on GitHub Container Registry.

---

## From TraceApps

Periscope is from **TraceApps**, the maker of [NutriTrace](https://github.com/traceapps/nutritrace), [LiftTrace](https://github.com/traceapps/lifttrace), [CookTrace](https://github.com/traceapps/cooktrace) and [NoteTrace](https://github.com/traceapps/notetrace). Same principles, its own job: the Trace apps keep a record of your life, and Periscope reaches your computers. Docs for the family at [traceapps.github.io/docs](https://traceapps.github.io/docs/).

---

## More

[ARCHITECTURE.md](ARCHITECTURE.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [CHANGELOG.md](CHANGELOG.md) · [SECURITY.md](SECURITY.md) · [Tested On](docs/tested-on.md)

## Translations

Periscope is translated with [Weblate](https://weblate.org/), a free web platform for libre translation projects. No coding required: pick your language, translate the strings, submit. Missing strings fall back to English, so a partial translation is safe to use. Translations show in the app; the web console is English only.

Start translating at [hosted.weblate.org/projects/periscope/](https://hosted.weblate.org/projects/periscope/). See [CONTRIBUTING.md](CONTRIBUTING.md#translating) for how it works.

## Support

Periscope is free and open source, and always will be. No paid tier, nothing behind a donation, no telemetry. It's built and maintained by one person.

**The current goal is a Mac and an iPhone.** Building Periscope for macOS or iOS needs the Mac, and testing on a real phone needs the iPhone. The same fund covers Fathom and the Trace apps, which need the same hardware, so it's one goal rather than several. The itemized breakdown is on the [Support page](https://traceapps.github.io/docs/support/).

Helping doesn't have to cost anything: starring the repo, reporting bugs with detail, and [translating](https://hosted.weblate.org/engage/periscope/) all count.

[![Ko-fi](https://img.shields.io/badge/Ko--fi-Toward_a_Mac_and_iPhone-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/traceapps) [![GitHub Sponsors](https://img.shields.io/badge/GitHub_Sponsors-Sponsor_monthly-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/TraceApps?metadata_app=periscope&metadata_from=readme)

## License

[AGPL-3.0](LICENSE): the app, the agent, the server and the web console.
