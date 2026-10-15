# third_party

## irondash_engine_context

A vendored copy of `irondash_engine_context` 0.5.5 with one change: its bundled
`cargokit/gradle/plugin.gradle` is replaced with the version flutter_rust_bridge
ships.

The published package's copy calls `Project.exec()`, which **Gradle 9 removed**,
so the Android build fails with:

```
Could not find method exec() for arguments [...] on project
':irondash_engine_context'
```

flutter_rust_bridge already patched their copy of cargokit to use
`ExecOperations`, so the fix is simply to use theirs. Upstream
`irondash/cargokit` still used `project.exec` when this was vendored.

Downgrading to Gradle 8 is not an option here: Flutter resolves its JDK from
Android Studio's bundle (Java 25) ahead of `JAVA_HOME`, and Gradle 8 does not
support Java 25. Pinning `org.gradle.java.home` does not help either, because
Flutter's compatibility check runs before Gradle does.

**Remove this once irondash ships a Gradle 9 compatible cargokit**, then drop
the `dependency_overrides` entry in `pubspec.yaml`.

### Second change: `compileSdk`

`android/build.gradle` is bumped from `compileSdkVersion 31` to `36`. As a
pub-cache package Flutter's plugin machinery papers over this, but as a path
dependency the package builds with its own value, and 31 is below what its own
androidx dependencies require (`checkDebugAarMetadata` fails with 20 issues).

## ironrdp-rdpdr-native

`rust/crates/periscope-rdp/src/drive_nix.rs` is IronRDP's POSIX drive
redirection backend (`crates/ironrdp-rdpdr-native/src/nix/backend.rs` at
revision b149f500). The crate only builds it for Linux and macOS, and
Android is neither, although it is POSIX and `nix` supports it. Two changes:
paths from the server are confined to the shared folder (upstream lets `..`
walk out of it), and truncation uses `File::set_len`, since libc's
`ftruncate` takes a different integer on Android. Its license is in
`ironrdp-rdpdr-native/LICENSE-MIT`.

## vnc-rs

`vnc-rs` 0.6.0 (MIT OR Apache-2.0, licenses alongside), used through
`[patch.crates-io]` in `rust/Cargo.toml`. The first commit that added it is
the published crate unchanged, so `git log -p third_party/vnc-rs` shows
exactly what Periscope changed:

- **Tight JPEG quality and compression levels** (pseudo-encodings -32..-23
  and -256..-247). Without a quality level, Tight servers never use JPEG.
- **Apple Remote Desktop sign-in** (security type 30, `client/security/ard.rs`)
  so a Mac's Screen Sharing takes its own username and password, chosen when a
  username is set (`VncConnector::set_username`).
- **Version 003.889** (macOS) and any later 3.x handled as 3.8, as libvncclient
  and TigerVNC do, instead of falling back to 3.3.
- **An end-of-update event** (`VncEvent::UpdateEnd`) after each
  FramebufferUpdate, so the client shows whole pictures and asks for the next
  update only once the last has arrived.
- **Hextile and Zlib decoders** (`codec/hextile.rs`, `codec/zlib_raw.rs`), for
  servers with neither Tight nor ZRLE, and the **DesktopName** pseudo-encoding.
- **Cut text in Latin-1**, as RFC 6143 says, both ways; incoming text that is
  valid UTF-8 is taken as UTF-8, since some servers send that anyway.
- **Sign-in chosen and done in `client/negotiate.rs`:** VeNCrypt (X509 and
  anonymous TLS subtypes, with a VNC password, an account or nothing) and the
  older TLS type, over a TLS layer the application supplies
  (`VncConnector::set_tls`); then Apple's account sign-in, the VNC password,
  and none. VeNCrypt's Plain without TLS is never chosen. `VncClient::security`
  says which was used.
- **The Extended Clipboard** (`client/ext_clipboard.rs`): its messages parsed
  and built, carried as cut text with a negative length
  (`VncEvent`/`X11Event::ExtendedClipboard`); the client decides what to say.
- **QEMU key events and extended mouse buttons:** `X11Event::QemuKeyEvent`
  and `ExtendedPointerEvent`, for once the server confirms each with an empty
  pseudo-rectangle (`VncEvent::Supports`).
- **`VncClient::set_desktop_layout`:** asks for a whole layout, several
  screens included, where `resize_desktop` takes only a single screen.
- **Continuous updates and fences:** EnableContinuousUpdates and
  EndOfContinuousUpdates, and fences both ways (`X11Event::ContinuousUpdates`,
  `X11Event::Fence`, `VncEvent::EndOfContinuousUpdates`, `VncEvent::Fence`).
- **RSA-AES sign-in** (`client/security/ra2.rs`): RealVNC's RA2 and RA2_256,
  and their sign-in-only forms, following TigerVNC's `CSecurityRSAAES`; the
  server's key goes to the application to decide on
  (`VncConnector::set_key_check`). aws-lc for RSA and SHA, RustCrypto's `eax`
  for AES-EAX.
- **MS-Logon II** (`client/security/ms_logon.rs`), UltraVNC's Windows account
  sign-in, checked byte for byte against libvncclient's `rfbClientEncryptBytes2`.
- **Cursor With Alpha** (-314, `codec/cursor.rs`): Raw only, which is all
  TigerVNC's server sends, unpremultiplied; and `VncClient::desktop_name`.
- **Framebuffers up to 7680x4320** (was 3840x2160), for 5K and 6K Macs and
  two 4K monitors side by side.
- The crate's examples, integration tests and dev-dependencies are left out, and
  doctests are off.

## ironrdp-graphics

IronRDP's `ironrdp-graphics` crate at revision b149f500 (the one
`rust/Cargo.toml` pins), used through a `[patch]` entry there, with one
change: `SrlDecoder` in `src/srl.rs` decodes the way FreeRDP does
(`progressive_rfx_srl_read`), one entry at a time, with bits past the end of
the stream reading as zero.

RemoteFX Progressive refines tiles with SRL-coded upgrade passes. An encoder
may stop writing an SRL stream once only zeros remain, and Windows does. IronRDP
read each zero run to its end marker up front and required a trailing zero
byte, so against a Windows 11 Pro VM with no GPU (which sends Progressive
rather than H.264) every session ended within seconds of its first picture:
first with `Srl(MissingTerminator)`, then, with only that check removed, with
`Srl(Truncated)`. The raw-bit reader for the same upgrade passes already
reads missing bits as zero. IronRDP's own 238 graphics tests pass, including
its encode and decode round trips; three that expected truncation errors now
check that missing bits read as zeros. Upstream master still has the old
decoder (checked 2026-09-27).

**Remove this once IronRDP decodes such streams**, then drop the `[patch]`
entry.

## irondash_texture

A vendored copy of the `irondash_texture` crate 0.5.0 (MIT) with one change:
on Windows it can make the GPU surface textures it already describes,
`BoxedTextureDescriptor<DxgiSharedHandle>` and
`BoxedTextureDescriptor<ID3D11Texture2D>`. 0.5.0 has their
`TextureInfoProvider` but not the `PlatformTextureWithProvider` that
`Texture::new_with_provider` needs, so only pixel buffer textures could be
made. Periscope's pictures kept on the graphics card (Windows) are a DXGI
shared texture, so they need the first.

The added lines are marked "Periscope" in `src/platform/win32/mod.rs`.
**Remove this once irondash_texture makes them itself**, then drop the
`[patch.crates-io]` entry in `rust/Cargo.toml`.
