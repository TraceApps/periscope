# Periscope

A remote access client for Android, Linux and Windows. RDP, VNC, SSH and
Wake-on-LAN in one place, built to be fast, legible and honest about what it is
doing.

## Status

Early. SSH and Wake-on-LAN work; VNC and RDP are scaffolded but not yet
implemented.

| Area | State |
|---|---|
| Host manager, tags, search, reachability | Working |
| Wake-on-LAN | Working |
| SSH terminal with host key verification | Working |
| VNC | Not implemented |
| RDP | Not implemented |
| Credential storage in the system keychain | Working |

## Architecture

Flutter for the interface, Rust for the protocol work, bridged with
`flutter_rust_bridge`. The split exists because there is no usable RDP
implementation in Dart, while Rust has maintained ones.

```
lib/                  Flutter: UI, host management, SSH, Wake-on-LAN
rust/crates/
  periscope-core      protocol-agnostic session types
  periscope-rdp       IronRDP backend
  periscope-vnc       vnc-rs backend
```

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

**Passwords are not in the config file.** `hosts.json` is plain text by design so
it can be read, diffed and backed up. Secrets live in the platform keychain.

**Connected is not the same as working.** A session can complete a handshake,
report success and never deliver a frame, so the session layer signals the first
frame separately from connection state.

## Building

```bash
flutter pub get
flutter run -d linux        # or -d android
flutter test
cd rust && cargo check
```

## Licence

AGPL-3.0-only.
