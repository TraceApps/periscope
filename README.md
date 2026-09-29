# Periscope

A remote access client for Android, Linux and Windows. RDP, VNC, SSH and
Wake-on-LAN in one place, built to be fast, legible and honest about what it is
doing.

**How to use it:** the user guide is in [`docs/`](docs/index.md) (an MkDocs
site; `mkdocs serve` previews it).

**Coming to Apple devices:** Periscope has no Mac or iPhone app yet, because building and testing them needs a Mac and an iPhone. [Chip in on Ko-fi](https://ko-fi.com/traceapps). Periscope stays free either way.

## Status

Early, but every protocol works end to end with keyboard and mouse input.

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
| Keyboard shortcuts (Ctrl+K and more, Ctrl+/ lists them) | Working |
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

Three throwaway Docker servers back the end-to-end tests that need a real
peer. Nothing in the normal test run needs Docker; these tests skip unless
their environment variable is set.

| Fixture | Used by | Run |
|---|---|---|
| `test/fixtures/sshd` | SSH keys, SFTP, port forwarding | `PERISCOPE_SSHD=127.0.0.1:2222` |
| `rust/crates/periscope-vnc/tests/fixtures/vnc-color` | VNC color order, clipboard | `cargo test -p periscope-vnc -- --ignored` |
| IronRDP's own server, in process | RDP everything | `cargo test -p periscope-rdp` |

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

[![Ko-fi](https://img.shields.io/badge/Ko--fi-Toward_a_Mac_and_iPhone-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/traceapps) [![GitHub Sponsors](https://img.shields.io/badge/GitHub_Sponsors-Sponsor_monthly-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/TraceApps)

## License

AGPL-3.0-only.
