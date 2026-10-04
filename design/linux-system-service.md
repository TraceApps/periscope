# Linux: the system service (and the person's own install)

How Periscope Agent runs on Linux. Code: `rust/crates/periscope-agent/src/hostd.rs`
(the system service), `service.rs` (the person's user service), `capture/x11.rs`,
`capture/drm.rs`, `carry.rs`.

## Two ways to run

| | Person (default, for now) | System service |
|---|---|---|
| Installed by | `install` (no root) | `install-service` (sudo or pkexec) |
| Unit | `~/.config/systemd/user/periscope-agent.service` | `/etc/systemd/system/periscope-agent-system.service` |
| Program | `~/.local/bin/periscope-agent` | `/usr/local/libexec/periscope-agent` |
| Data | `~/.config/periscope-agent` | `/var/lib/periscope-agent/config` (root, 0700) |
| Logs | `~/.local/state/periscope-agent/logs` | `/var/lib/periscope-agent/logs` |
| Capture | the desktop's remote desktop portal (Wayland), PipeWire | X11 directly, or the kernel's display buffers (DRM/KMS) on Wayland |
| Sign-in screen, before anyone signs in | no | yes |
| Clipboard | yes | not yet |
| Reports `runs_as` | `person` | `service` |

## Why the person's install is still the default

On Windows the service loses nothing, so it's the default there (see
`windows-system-service.md`). On Linux, today, it does: the clipboard isn't
carried, Wayland desktops are read from the GPU's scanout buffer (8-bit RGB,
tried on KDE with an AMD card; the pointer's image isn't in it), and real
sign-in screens (SDDM, GDM) aren't tried yet. The default flips once the
system service matches the person's agent. Until then, the computer's page
says **This Person** and shows the command to run at the computer.

## What the service watches

`hostd.rs` asks systemd-logind which graphical session is active on the seat
(never guessing a user name), which X display it uses, and the authority
file that lets root connect to it (LightDM, SDDM, GDM and a person's own X11
session keep it in different places). Wayland sessions and greeters go
through DRM/KMS, with input through uinput. Sound comes from the signed-in
person's PipeWire. Files are handled as the signed-in person, never as root.
The settings page opens for administrators only (root, or `sudo`, `wheel` or
`admin` members).

## Upgrading, as the same computer

As on Windows: the person's process runs `install-service --from
~/.config/periscope-agent` through sudo or pkexec. For a service not
installed before, root copies the identity, `server.json`, `access.json` and
`detailed-logging` into its data folder and skips joining when it already has
a server. The person's process then deletes its copies and gives way
(user unit disabled and removed). So the server keeps one computer.

**Upgrade to Full Access from the server isn't offered on Linux**: a user
service has no terminal for sudo, and pkexec needs a polkit agent in the
person's graphical session, which a systemd user unit isn't part of. The
page shows `periscope-agent install-service` to run at the computer instead.
