# Linux: running as a system service

Status: L1 built 2026-10-01 (X11 backend proven against Xvfb: capture, pointer, keyboard; per-thread file identity proven as root in a container; unit verified with systemd-analyze). L2 and L3 below not started. Design written 2026-10-01. Research (cited, with what is verified and what
is not) is kept with the project notes; this is what we decided from it.
Companion to windows-system-service.md, whose threat model carries over.

## Why, and what is out of reach

The per-user service (systemd user unit, portal capture) cannot reach: the
sign-in screen (SDDM, GDM, LightDM greeters), a rebooted computer before
anyone signs in, lock screens that are not part of the user's session
(LightDM's lock switches to a greeter), or a session after sign-out. A root
service can. Not possible by design (nor by RustDesk and Sunshine): watching a
user session that is not the active one on the seat (fast user switching).

## Decision: one root daemon, exclusive with the per-user service

Like Windows: one install or the other. The system service is the agent
itself, as root, serving everything with its own backends; there is no
user-side helper to coordinate with (the portal needs one, so the system
service does not use the portal). The per-user install stays the default and
the right choice for a laptop where the person wants the portal's consent
prompt and no root.

Backends, chosen per active session (logind `Seat0.ActiveSession`, never by
user name) and re-evaluated whenever it changes:

| Active session | Capture | Input |
|---|---|---|
| X11 (any greeter on X: LightDM, SDDM default, GDM-on-Xorg; any X11 desktop incl. XFCE, MATE, Cinnamon, KDE-X11, GNOME-X11) | X11 grab (XShm, XFixes cursor, XDamage to idle) with the right `XAUTHORITY` | uinput on seat0; XTEST as a fallback |
| Wayland greeter or lock, or Wayland user session | DRM/KMS scanout export (root, `CAP_SYS_ADMIN`), imported into VA-API (`DRM_PRIME_2`) | uinput |
| KDE Wayland user session | later: KWin's screencast and fake-input protocols as an alternative to DRM (no consent needed, VERIFIED in KWin master) | later |

Stages: **L1** X11 capture, uinput input, service skeleton, logind session
following, xauth discovery, files as the person, admin-only settings,
packaging. **L2** DRM/KMS export plus VA-API import (the Wayland greeter and
lock cell; needs hardware testing, the capture of a real session's screen
must be tested with the owner's consent). **L3** KWin protocols; handoff
polish; deb/rpm/AUR packaging.

## Threat model (additions to the Windows one)

- The daemon is root and serves the network. It must be a root-owned binary in
  a root-owned path (`/usr/local/libexec/periscope-agent/`), data in
  `/var/lib/periscope-agent` mode 0700. A user-writable binary or config is a
  privilege escalation.
- Files run as the signed-in person: a dedicated OS thread does raw
  `SYS_setgroups`, `setfsgid`, `setfsuid`, the file work, then restores. glibc's
  `setgroups` and `setuid` broadcast to all threads, so they are not used.
  Nobody signed in (greeter): file transfer says so.
- The settings page (127.0.0.1:8740/settings) and the CLI settings commands
  act for the whole computer: root, or members of `wheel`/`sudo`/`admin`
  (checked from the connection's owner in /proc/net/tcp, and the process
  uid for the CLI); anyone else is refused.
- A stream of the greeter and lock screen is what an attacker wants: the
  agent only streams to a viewer that passed pairing, password, one-time
  code or ask-first, as always; no extra local socket exposes frames.
- systemd hardening that still allows what is needed: `ProtectSystem=strict`
  with `ReadWritePaths=/var/lib/periscope-agent`, `ProtectHome=read-only`
  (`tmpfs` not usable: it reads `/home/<user>` as the person only for
  files), `DevicePolicy=closed` with `DeviceAllow` for `char-drm`, `/dev/uinput`,
  `/dev/dri`, `NoNewPrivileges=yes`, capability bounding set limited to
  `CAP_SYS_ADMIN CAP_SETUID CAP_SETGID CAP_DAC_READ_SEARCH CAP_SYS_PTRACE`.
  Not usable: `PrivateUsers`, `PrivateDevices`, `ProtectProc=invisible`.

## Distros and desktops

Debian, Ubuntu, Fedora, openSUSE, Arch: all systemd, all ship logind. The
unit is the same everywhere; packaging is a generic tarball plus
`install-service` first (the agent writes its own unit), then deb, rpm and an
AUR PKGBUILD. Session discovery uses logind (D-Bus where available;
`loginctl` text on older systemd). The user's sessions' X display comes from
logind `Display`, validated as `:N`; the `XAUTHORITY` is found per DM:
LightDM `/var/run/lightdm/root/:N`, SDDM the `-auth` argument of the greeter's
Xorg, GDM `/run/user/<gdm uid>/gdm/Xauthority`, a signed-in person `~/.Xauthority`
(or from the session's processes' environment as a last resort).
