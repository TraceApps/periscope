# Windows: running as a SYSTEM service

Status: built and proven on the Windows 11 VM, 2026-10-01 (written as a design
first, as agreed). Proven: service starts at boot and supervises a SYSTEM worker
in the console session; the worker follows the session across sign-out (1 -> 2);
UAC's secure desktop and the sign-in screen are captured and drivable from a
browser viewer; files list the signed-in person's home, not SYSTEM's; the
settings page refuses a standard user and admits an administrator; the
one-liner joins a server. Not yet done: tray as a client of the service,
files on the clipboard from the service, DPAPI machine-scope hardening.

## Why

The per-user agent (HKCU Run, as the signed-in person) cannot do what the
competition does on Windows:

- **Before sign-in and after sign-out** (a restarted PC at the sign-in screen).
- **The lock screen and the sign-in screen** (a different desktop).
- **UAC prompts** (the secure desktop: DXGI duplication and SendInput from a
  normal process are refused there).
- **Surviving the user** signing out, switching users, or another user
  signing in (fast user switching).

All of it needs a process running as LocalSystem in the console session.

## How others do it (read from their source, 2026-10-01)

RustDesk (`src/platform/windows.rs`, `windows.cc`): a Windows service
(LocalSystem) polls `WTSGetActiveConsoleSessionId` every interval, and starts
`--server` in that session with a **duplicated `winlogon.exe` token** via
`CreateProcessAsUserW` (`LaunchProcessWin`; the user-context helpers use
`explorer.exe`'s token). On a session change it closes the server and starts
another in the new session. The server follows the input desktop with
`OpenInputDesktop` + `SetThreadDesktop` (`selectInputDesktop`). The service
and its children talk over a local IPC channel, and the service checks the
caller (`authorize_service_scoped_ipc_connection`) before obeying it.
Sunshine and AnyDesk use the same shape: a SYSTEM service, a SYSTEM capture
process in the session, desktop switching.

## Design

Three roles, one binary (`periscope-agent`):

1. **Service** (`periscope-agent service-run`, LocalSystem, automatic start,
   delayed). Tiny and network-free: it only keeps one **worker** alive in the
   active console session (poll `WTSGetActiveConsoleSessionId`; also handle
   `SERVICE_CONTROL_SESSIONCHANGE`), restarts it on exit or session change,
   and stops it on stop/shutdown.
2. **Worker** (`serve --service`, SYSTEM, in the console session). Does what
   `serve` does now, plus follows the input desktop (default / winlogon /
   UAC) for capture and input. Token: the service's own, duplicated with
   `TokenSessionId` set to the console session (LocalSystem holds `SeTcb`);
   no dependence on finding `winlogon.exe`.
3. **Per-user agent** stays as it is (no admin install) and remains the
   default install. The service is a second, opt-in install for "unattended
   access" computers.

Identity-sensitive work does not run as SYSTEM:

- **Files** (browse, send, save): the worker runs file operations on a thread
  that **impersonates the signed-in person** (`WTSQueryUserToken` +
  `ImpersonateLoggedOnUser`, reverted after). Remote file access is limited to
  what that person can open, and files they receive are theirs. At the
  sign-in screen (nobody signed in) file transfer is off.
- **Opening a link, showing a prompt on the user's desktop**: `CreateProcessAsUser`
  with the person's token.
- **Clipboard**: SYSTEM in the session can use WinSta0's clipboard; text and
  pictures only as now. Files on the clipboard follow the file rule above.

## Where things live

- **Program:** `%ProgramFiles%\Periscope Agent\periscope-agent.exe`. Never
  the per-user folder: a SYSTEM program a standard user can replace is a
  privilege escalation. Inherits Program Files' ACL (Users: read/execute).
- **Data:** `%ProgramData%\Periscope Agent` with an explicit ACL: SYSTEM and
  Administrators full control, nobody else (protected, no inheritance).
  Device identity and secret, paired devices, password hash, server link, log.
  Standard users cannot read the device secret.
- **Self-update:** the worker updates the Program Files copy (it can write
  there; users cannot). Rename-aside as today. The platform-check added in
  97baa1b applies.

## Threat model

Assets: the machine (SYSTEM), the person's files, the device secret, the
agent's pairing list.

| Threat | Mitigation |
|---|---|
| Local standard user replaces the SYSTEM binary or a DLL | Program Files only; no DLL beyond system ones loaded from user-writable paths (statically linked FFmpeg/OpenH264/Opus; verify with a dependency walk); service path quoted |
| Local standard user reads or edits the device secret, pairings, password hash | ProgramData ACL (SYSTEM + Administrators only) |
| Local user abuses the settings page on 127.0.0.1:8740 to pair a device or set a password (it now acts for a SYSTEM agent) | In service mode the settings page and the loopback API require an elevated administrator: the caller's TCP peer is mapped to its process (GetExtendedTcpTable) and that process token must be an elevated member of Administrators; otherwise read-only. Changes can always be made with the CLI from an elevated prompt. |
| Local user talks to the service/worker (named pipe) to make it do things | No pipe in v1. Service and worker share nothing but the worker's exit code and the console session id. If a pipe is added later: DACL SYSTEM/Administrators, `FILE_FLAG_FIRST_PIPE_INSTANCE`, caller token checked |
| A remote viewer escalates to SYSTEM-level file access | Files run impersonating the signed-in person, not SYSTEM; off at the sign-in screen |
| A remote viewer controls UAC and the lock screen | By design (this is the feature). Gated by the existing Control right, by pairing/password/ask-first, and recorded in the server's Activity. "Ask every time" is shown on the current input desktop, so it works on the lock screen |
| Worker crashes or hangs, leaving no access | Service restarts it (backoff); service recovery options set (restart after 5 s, 30 s, 60 s) |
| Install/uninstall tampering | Needs elevation (UAC) to install, update the service, or uninstall; nothing in the user's profile is trusted as SYSTEM |
| Secrets in logs | Log in ProgramData (admin-readable); same redaction as today |
| Fast user switching / RDP sessions | Follow the console session; RDP sessions are out of scope (a note says so) |
| Service starts before the network | Worker already reconnects to the server by itself; retries with backoff |
| Mixed installs (per-user and service together) | Installing the service removes the per-user Run entry and stops that copy; the per-user install refuses while the service is present |

Not in scope for v1: capturing RDP sessions, multiple simultaneous users,
a service-to-user pipe, hardware-protected storage of the secret (DPAPI
machine scope is a later hardening: it would protect against offline disk
reads, not against Administrators).

## Build order

1. Service skeleton: install/uninstall/start/stop, supervise a worker in the
   console session, logging to ProgramData. Proven on the VM at the sign-in
   screen after a reboot.
2. Data and program move to ProgramData/Program Files with ACLs; per-user to
   service migration (and back).
3. Desktop following (winlogon/UAC/lock) for capture and input.
4. File operations impersonating the person; settings gate (elevated admin).
5. Tray as a per-user client of the service; installer one-liner
   (`install.ps1 -System`, elevates itself); docs; server shows "runs as a
   service" on the computer's page.

Testing: the VM (WINVM) over SSH as `qemu` (local admin). Services need an
elevated install: an elevated scheduled task as before. Reboots tested with
the libvirt domain. Secure-desktop capture is verified by triggering UAC
(`Start-Process -Verb RunAs`) in the interactive session while a viewer is
connected.

## Linux, later

The user service can't reach the sign-in screen or a rebooted computer. A
system service doing DRM/KMS capture (independent of the compositor and the
greeter) plus uinput input would, with the same ACL and threat model; and it
hands over to the portal path once someone is signed in. To design after the
Windows service has been lived with.
