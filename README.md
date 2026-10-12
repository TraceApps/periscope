<h1 align="center">Periscope</h1>

<p align="center"><b>Every computer you look after, from anywhere</b><br/>
<sub>from <a href="https://github.com/TraceApps">TraceApps</a></sub></p>

<p align="center">Remote desktops, terminals and files in one app, and your own remote access platform to go with it.<br/>
Self-hosted, end-to-end encrypted, no accounts with anyone but you.</p>

<p align="center">
  <img src="docs/assets/periscope.png" alt="Periscope" width="160" />
</p>

<p align="center">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
  <img alt="Platform" src="https://img.shields.io/badge/app-Android%20%7C%20Linux%20%7C%20Windows-lightgrey">
  <img alt="Agent" src="https://img.shields.io/badge/agent-Linux%20%7C%20Windows-lightgrey">
  <img alt="Server" src="https://img.shields.io/badge/server-Docker-lightgrey">
</p>

<p align="center">
  <b>Coming to Apple devices:</b> Periscope has no Mac or iPhone app yet, because building and testing them needs a Mac and an iPhone.
  <a href="https://ko-fi.com/traceapps">Chip in on Ko-fi</a>. Periscope stays free either way.
</p>

---

**Jump to:** [What it is](#what-periscope-is) · [Who it's for](#who-its-for) · [How it fits together](#how-it-fits-together) · [Status](#status) · [Install](#install) · [User guide](docs/index.md)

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

- **Periscope Agent** runs on the computer (Linux and Windows; macOS next). It
  streams the screen with the graphics card's own H.264 encoder, at up to
  the monitor's refresh rate, with sound, clipboard (text, pictures and
  files), file transfer and every monitor.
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

## Who it's for

- **People who look after their own computers:** a home lab, a desktop
  left at home, a media server, a Raspberry Pi in a cupboard.
- **The family's IT person:** help a relative with a link they open, a code
  they read out and nothing left installed afterwards.
- **Small teams:** one server, accounts with roles, computers shared with
  the people who need them, and an activity log of who connected where.
- **Coming later:** fleets of computers.

## Principles

- **Self-hosting is and will remain free.** The app, the agent, the server
  and their source code will never be paywalled.
- **No trackers, no analytics, no telemetry.** Nothing phones home.
- **Your connections are yours.** Every agent connection is encrypted end to
  end (WebRTC, DTLS) between the device and the computer; each side's
  identity is pinned, so not even your own server can read or alter a
  session it relays.
- **Open source under AGPL-3.0.** Every line that touches your screen,
  your files and your passwords is readable.

## How it fits together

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

## Status

The app is in active development, with every protocol working end to end;
the agent and server are newer, working daily, and changing fast.

### The app

| Area | State |
|---|---|
| Host manager, tags, search, reachability | Working |
| Wake-on-LAN | Working |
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
| RDP clipboard files, both directions | Working, tested against Windows 11 |
| Copy files on Linux, paste on the remote; drag and drop onto a session | Working, tested against Windows 11 |
| Copy files on the remote, paste on Linux, fetched only as they're pasted (FUSE) | Working, tested against Windows 11 |
| Operating system detection and logos | Working (SSH, SSH banner, VNC version) |
| Diagnostic logging, shared, copied or saved | Working |
| SSH port forwarding: local, remote, SOCKS | Working |
| VNC and RDP through an SSH host (Connect Through) | Working |
| System keys (Alt+Tab, Windows key) sent to the remote | Working on Linux; written for Windows, untested there |
| Command bar (Ctrl+K: "wake kitchen", "files media"), keyboard shortcuts (Ctrl+/ lists them) | Working |
| Own title bar on Linux and Windows | Working |
| Several sessions at once, as tabs | Working |
| Per-monitor view of multi-monitor RDP desktops | Working where the server maps a surface per monitor |
| Find hosts: local network (mDNS and a port sweep) and Tailscale | Working |
| VNC | Working (Tight with JPEG by quality, ZRLE, CopyRect, Raw) |
| VNC sign-in with a Mac's own account (Apple Remote Desktop auth) | Written; tested against a simulated Mac only |
| RDP | Working (EGFX: RemoteFX Progressive, H.264 AVC420, planar, ClearCodec; keyboard, mouse, wheel) |
| Clipboard sharing (text, both directions, VNC and RDP) | Working |
| Remote pointer shapes (VNC and RDP) | Working |
| RDP audio playback (PCM and Opus) | Working; krdp sends none |
| RDP desktop sized to the window, resized live | Working where the server allows; krdp keeps its own size |
| Credential storage in the system keychain | Working |
| Frame pipeline (Rust to platform texture) | Working, benchmarked |
| Sessions kept alive in the background (Android) | Working, with a notification and Disconnect All |
| App lock: PIN (Argon2id) and fingerprint or face | Working |
| Encrypted backup and restore (Argon2id, XChaCha20-Poly1305) | Working |
| Import from .rdp files, Remmina and aRDP; open .rdp files on Android | Working |
| Quick Connect from the search bar | Working |
| Remote keyboard layouts (11), AltGr | Working over RDP |
| Automatic MAC address lookup for Wake-on-LAN | Working: Windows (NetBIOS), Avahi, an SSH relay, or a desktop's ARP table |
| Launcher shortcuts and a Wake-on-LAN Quick Settings tile (Android) | Working |
| SSH snippets and a terminal key bar | Working |
| RDP folder sharing | Written; Android and Linux (not Windows yet); untested against Windows |
| RDP microphone | Written; untested against Windows |
| Remote Desktop Gateway | Written; untested against a gateway |
| Foldable and tablet layouts | Working |
| In-app updates | Working: APK on Android, AppImage on Linux, installer or zip on Windows |

### Periscope Agent and Periscope Server

| Area | State |
|---|---|
| Agent on Linux (Wayland, KDE Plasma tested; the desktop's remote desktop portal) | Working |
| Screen capture from the graphics card, H.264 encoding on it (VA-API: AMD and Intel) | Working, 60 fps at 1080p and up to the monitor's rate (120 Hz tested) |
| H.264 in software where there's no VA-API (NVIDIA's own driver, virtual machines) | Working (OpenH264) |
| Every monitor, or one at a time, picked while connected | Working |
| Sound, with mute | Working |
| Clipboard both ways: text, pictures and files (Wayland data control: KDE Plasma, Sway, Hyprland) | Working; GNOME not yet |
| Files: browse, send, fetch, drag and drop, copy and paste | Working |
| Quality that follows the network (bitrate, frame rate, then size) | Working, tested on a narrowed relay |
| Connection quality shown (green, amber, red) with round trip and path | Working |
| Reconnecting in place after a network change (Wi-Fi to mobile data and back) | Working, app and browser |
| Ways in: pairing with a typed code, allow once, password, one-time code, ask every time | Working |
| Tray icon and a settings page on the computer | Working |
| Uninstall from the computer, or by an admin from the server | Working |
| Server in Docker: accounts, roles, invites, password policy | Working |
| Two-step verification (authenticator codes, recovery codes) | Working |
| Single sign-on (OpenID Connect: Authentik, Authelia, Keycloak, Pocket ID, Google; tested against Dex) | Working |
| Adding computers: install links, deploy keys for many, shared computers | Working |
| Pushed agent updates (Deploy, Update All) | Working |
| Help Someone: a one-off link, nothing left installed | Working |
| Get Help on an Android phone: its screen shared, taps and typing through Accessibility, files both ways, its sound | New; not yet tried on a real phone |
| Activity log | Working |
| Browser viewer: touch, keyboard, monitors, files, clipboard, sound | Working |
| Game controllers as virtual Xbox controllers (browser, Android, Linux and Windows app) | Working |
| Mouse capture for games | Working in the browser, on Android and Linux (X11 and Wayland); Windows app built, not yet tried on a PC; RDP and VNC move the pointer by as much |
| Direct connections across the internet (STUN), relay when there's no way | Working; direct across networks depends on the routers |
| Agent on Windows (DXGI, Media Foundation/NVENC/AMF, a service for the whole computer by default) | Working |
| Virtual display at the viewer's size and refresh rate (KDE Plasma 6; Windows with the Virtual Display Driver) | Working |
| Game Mode: smooth motion and the least delay first | Working |
| Chat between the viewer and whoever's at the computer | Working |
| H.265 (HEVC) where both ends support it | Working |
| Recording a session (the app: MP4 with the agent's sound; the browser: WebM) | Working |
| Fleets | Planned |

## Install

- **The app:** Android APK, Linux AppImage and a Windows installer from the
  releases; see [Install](docs/install.md). It updates itself.
- **Periscope Server:** one container on an always-on machine, behind HTTPS
  (a Cloudflare Tunnel or any reverse proxy), with one UDP port forwarded
  for the relay. [Running Periscope Server](rust/crates/periscope-server/DEPLOY.md)
  has the compose file and every step; [Periscope Server](docs/server.md)
  in the user guide covers using it.
- **Periscope Agent:** from the server's web page, **Add Computer** gives a
  one-line install command for the computer. Without a server,
  `periscope-agent install` on the computer, then add it in the app as an
  **Agent** host. See [Periscope Agent](docs/agent.md).

## Architecture

Flutter for the interface, Rust for the protocol work, bridged with
`flutter_rust_bridge`. The split exists because there is no usable RDP
implementation in Dart, while Rust has maintained ones.

```
lib/                  Flutter: UI, host management, SSH, Wake-on-LAN
rust/crates/
  periscope-core      protocol-agnostic session types
  periscope-api       the bridge surface Dart calls, plus the texture pipeline
  periscope-rdp       IronRDP backend
  periscope-vnc       vnc-rs backend
  periscope-stream    the agent protocol over WebRTC (str0m), shared by the
                      app and the agent: peers, messages, pairing, files
  periscope-agent     Periscope Agent: capture (PipeWire), encoding (VA-API
                      or OpenH264), input, sound, clipboard, files; its
                      browser viewer
  periscope-server    Periscope Server: accounts, devices, relay, and its
                      web interface (Svelte, built into the binary)
```

Decoded frames never cross the Dart FFI boundary. Rust writes them into a
platform texture (`irondash_texture`) that Flutter composites directly, because
copying 1080p frames across the bridge at 60fps would mean pushing roughly half
a gigabyte a second through it. Diagnostics has a **Frame Pipeline Test** that
renders an animated pattern from a Rust thread and reports produced versus
rasterized frame counts, so the path can be measured rather than assumed.

The crate is named `periscope_api` with an underscore on purpose: cargokit
looks for the built library using the package name verbatim, while Rust
converts hyphens to underscores in the filename, so a hyphenated crate name
means the `.so` is silently never copied and the link fails.

SSH is handled in Dart rather than Rust on purpose. A terminal emulator widget
is needed either way, so routing SSH through Rust would add a bridge hop and
gain nothing.

## Design decisions worth knowing

**Wake-on-LAN sends more than a broadcast.** A broadcast magic packet cannot
cross a router, but a unicast one can, because a NIC armed with `wol g` wakes on
the payload regardless of how the frame was addressed. Periscope sends both. The
unicast route depends on the last-hop router still holding an ARP entry for a
sleeping host, and the app says so rather than silently failing, because that is
exactly why wake "works sometimes" in other tools.

**Authentication mode is per host.** KDE's krdp rejects NLA-only clients because
it compares a cleartext password that NLA never supplies, while most Windows
hosts expect NLA. One global default cannot serve both, and guessing wrong looks
like an unexplained instant disconnect.

**Host keys are verified.** `dartssh2` accepts any host key unless told
otherwise, which leaves the connection encrypted but unauthenticated. Periscope
keeps its own known-hosts file, prompts on first contact, and refuses to
silently accept a changed key. A damaged known-hosts file fails closed.

**RDP certificates are pinned.** Remote desktop servers nearly always sign
their own certificates, so there is no authority to check them against, and
most clients either accept anything or nag on every connection. Periscope asks
once, shows the SHA-256 fingerprint, and remembers the answer per host and
port; a different certificate later is called out as a change. The question is
asked after the TLS handshake and before any credentials are sent, so declining
means the server never sees the password, and a test proves it. The handshake
signatures are verified properly: a pin is only meaningful if the server has to
hold the certificate's private key. For krdp, compare against
`openssl x509 -in ~/.local/share/krdpserver/krdp.crt -noout -fingerprint -sha256`.

**SSH keys stay in the keychain.** Private keys live beside passwords in the
system keychain; `keys.json` holds only public keys and fingerprints. An
encrypted key is unlocked once at import. Install on Host appends the public key
to `authorized_keys` and sets the permissions OpenSSH insists on (it silently
ignores a group-writable file, which is the usual reason a key "does not work").
Keys are tested against the real `ssh-keygen` and an OpenSSH server, not only
against the library that made them.

**Passwords are not in the config file.** `hosts.json` is plain text by design so
it can be read, diffed and backed up. Secrets live in the platform keychain.

**Connected is not the same as working.** A session can complete a handshake,
report success and never deliver a frame, so the session layer signals the first
frame separately from connection state.

## Test fixtures

Throwaway Docker servers back the end-to-end tests that need a real
peer. Nothing in the normal test run needs Docker; these tests skip unless
their environment variable is set.

| Fixture | Used by | Run |
|---|---|---|
| `test/fixtures/sshd` | SSH keys, SFTP, port forwarding | `PERISCOPE_SSHD=127.0.0.1:2222` |
| `rust/crates/periscope-vnc/tests/fixtures/vnc-color` | VNC color order, clipboard | `cargo test -p periscope-vnc --test color_order -- --ignored` |
| `rust/crates/periscope-vnc/tests/fixtures/vnc-tiger` | VNC decoders, CPU use | `cargo test --release -p periscope-vnc --test live_tiger -- --ignored --test-threads=1` (port 5910) |
| A libvncserver of your own on port 5905 | Tight with JPEG | `cargo test -p periscope-vnc --test tight_jpeg -- --ignored` |
| IronRDP's own server, in process | RDP everything | `cargo test -p periscope-rdp` |

For an RDP server Periscope won't talk to, `cargo run -p periscope-rdp
--example probe` connects and reports what happens (see its header for the
settings).

The SSH fixture enables `AllowTcpForwarding`, which Alpine's default
`sshd_config` turns off. For the Connect Through test, put both containers on
one Docker network, publish only sshd, and set
`PERISCOPE_TUNNEL_TARGET=periscope-vnc-color:5900`.

## Testing a session without the UI

Both protocols can be exercised from a script, which is how the pipeline and
protocol work was verified:

```bash
# Frame pipeline throughput
PERISCOPE_PIPELINE_TEST=1 PERISCOPE_TEST_WIDTH=1920 PERISCOPE_TEST_HEIGHT=1080 \
  ./build/linux/x64/release/bundle/periscope   # grep PIPELINE

# A real VNC or RDP session
PERISCOPE_VNC_TEST=127.0.0.1:5901 PERISCOPE_TEST_PASSWORD=secret \
  ./build/linux/x64/debug/bundle/periscope     # grep SESSIONEVENT

PERISCOPE_RDP_TEST=host:3389 PERISCOPE_TEST_USER=user \
  PERISCOPE_TEST_PASSWORD=secret PERISCOPE_TEST_AUTH=tls \
  ./build/linux/x64/debug/bundle/periscope
```

`SESSIONEVENT BridgeEvent_FirstFrame` is the one that matters: it only fires
after pixels have actually been decoded and committed, so it distinguishes a
working session from a handshake that succeeded and delivered nothing.

## Color order

The texture layer (`irondash_texture`) is RGBA on every platform, so both
backends produce RGBA directly: VNC asks the server for it and RDP decodes into
it. They once produced BGRA, which swapped red and blue on every frame and was
invisible to every unit test. `crates/periscope-vnc/tests/color_order.rs`
guards it against a solid-red VNC server and is verified to fail under the old
format.

RDP has the same guard without needing anything external:
`crates/periscope-rdp/tests/loopback.rs` starts IronRDP's own server in the test
process with a red desktop, connects the real client to it, checks the pixels,
then sends a move, a click and a key and checks the server received them in
order. It is what caught the handshake running under the 8ms input polling
timeout, which would have failed every RDP connection with more than 8ms of
round trip, meaning every connection over a VPN.

## Android notes

The minimum is Android 8.0 (API 26). Remote audio plays through AAudio, which
the NDK only ships from that level, so the Rust library does not link below it.
Two further fixes live in the build rather than the code: cpal reaches Java
through `ndk-context`, which nothing in a Flutter app initializes, so the
bridge does it the first time it has an engine handle
(`crates/periscope-api/src/android.rs`); and the vendored cargokit exports
`ANDROID_NDK_ROOT` so CMake-built C dependencies such as libopus can find the
NDK.

## H.264

RDP's graphics pipeline decodes H.264 (AVC420) with OpenH264, built from
source into the Rust library. H.264 is advertised to the server only when the
decoder started: IronRDP's default capabilities advertise it unconditionally,
which would let a Windows host choose a codec the client then cannot show.
OpenH264's 32-bit x86 assembly is not position independent, so the vendored
cargokit sets `OPENH264_NO_ASM` for the `i686-linux-android` target only (the
x86 emulator); OpenH264's build script does not track that variable, so after
changing it, delete `build/periscope_api/build/i686-linux-android`.

Cisco's patent license for H.264 covers only the OpenH264 binaries Cisco
distributes, not builds from source. Distributing Periscope with H.264
compiled in is a decision to make knowingly; the `openh264-libloading`
feature of `ironrdp-egfx` is the alternative, loading Cisco's binary at run
time instead.

## Translating

Periscope is translated the same way as Fathom: Flutter's `gen_l10n` with ARB
files. `lib/l10n/app_en.arb` is the English source and the only language
edited in this repository; other languages arrive as `app_<code>.arb` files,
through Weblate or a pull request adding one. Keys are stable names
(`settingsPureBlack`), and anything with a number uses ICU plurals, so a
translation can get "1 host" and "5 hosts" right in its own grammar.

- Add English copy to `app_en.arb`, then `flutter gen-l10n` (it also runs on
  every build). Generated code in `lib/l10n/generated/` is committed.
- Widgets use `context.l10n.someKey`; code with no `BuildContext` uses `tr`.
- `tool/i18n_guard.sh` fails on user-facing literals left in `lib/`.
- `lib/l10n/untranslated_messages.txt` lists what each language still lacks.

## Building

```bash
flutter pub get
flutter run -d linux        # or -d android
flutter test
cd rust && cargo check
```

An AppImage, as the releases carry (CI builds them from a `v*` tag, or from
a push to a `ci/` branch to try a change to the build):

```bash
tool/build_appimage.sh      # build/Periscope-x86_64.AppImage
```

To install a Linux release build for the current user, with a menu entry
and icon:

```bash
flutter build linux --release
linux/packaging/install.sh
```

A release APK is built and stamped with its version (the in-app updater
compares it with release tags) by:

```bash
tool/build_android.sh 1.0.0-devNN
```

Before publishing an APK, check that every native library it needs is in the
APK or part of Android (a missing one installs fine and then opens to a black
screen):

```bash
tool/check_android_libs.sh build/app/outputs/flutter-apk/app-release.apk
```

The app icons (Android legacy and adaptive, Linux, Windows) are drawn by the
same `MarkPainter` the app uses. After changing it, regenerate them with:

```bash
flutter test tool/icons/render_icons_test.dart
```

## Support

Periscope is free and open source, and always will be. No paid tier, nothing behind a donation, no telemetry. It's built and maintained by one person.

**The current goal is a Mac and an iPhone.** Building Periscope for macOS or iOS needs the Mac, and testing on a real phone needs the iPhone. The same fund covers Fathom and the Trace apps, which need the same hardware, so it's one goal rather than several. The itemised breakdown is on the [Support page](https://traceapps.github.io/docs/support/).

Helping doesn't have to cost anything: starring the repo, reporting bugs with detail, and translating (see [Translating](#translating)) all count.

[![Ko-fi](https://img.shields.io/badge/Ko--fi-Toward_a_Mac_and_iPhone-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/traceapps) [![GitHub Sponsors](https://img.shields.io/badge/GitHub_Sponsors-Sponsor_monthly-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/TraceApps?metadata_app=periscope&metadata_from=readme)

## License

AGPL-3.0-only.
