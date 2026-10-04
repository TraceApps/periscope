# Windows: the service (and the person's own install)

How Periscope Agent runs on Windows, and why. Code: `rust/crates/periscope-agent/src/win/system.rs`
(the service), `win/service.rs` (the person's own install), `carry.rs`, `upgrade.rs`.

## Two ways to run

| | Service (default) | This person (fallback) |
|---|---|---|
| Installed by | `install-service` (asks an administrator once) | `install` (no administrator) |
| Runs as | SYSTEM, from startup | the signed-in person, from sign-in |
| Program | `%ProgramFiles%\Periscope Agent` | `%LOCALAPPDATA%\Programs\Periscope Agent` |
| Data (identity, `server.json`, `access.json`) | `%ProgramData%\Periscope Agent` | `%APPDATA%\Periscope Agent` |
| Logs | `%ProgramData%\Periscope Agent\logs` | `%LOCALAPPDATA%\Periscope Agent\logs` |
| Sign-in screen, lock screen, admin prompts | yes | no |
| Reports `runs_as` | `service` | `person` |

Windows puts the sign-in screen, the lock screen and UAC prompts on the
Winlogon secure desktop, which only SYSTEM can open (`OpenInputDesktop`).
A person's own agent can't capture it or send input to it. That's why the
service is the default: every remote access tool built for reaching your own
computers installs one (researched 2026-10-04: TeamViewer Host, Chrome Remote
Desktop, Jump, Splashtop Streamer, ScreenConnect Access; Parsec's per-user
mode still installs a SYSTEM helper).

## The service: two parts, one program

- The **service** (`service-run`, LocalSystem) only keeps one **worker** alive
  in the console session: no network, no files. It follows console session
  changes (sign-in, switch user) and starts the worker again if it ends (an
  update ends it on purpose).
- The **worker** (`serve-system`): SYSTEM, in the console session, on
  `winsta0\default`. It's the agent. It follows the input desktop
  (`win/desktop.rs`), so capture and input move to Winlogon and back.

## Threat model

- The program is in Program Files and the data in ProgramData; a standard
  user can change neither (`lock_down`: SYSTEM and Administrators only, no
  inheritance). A SYSTEM program a standard user could replace would hand
  them the computer.
- Files are read and written **as the signed-in person**, never as SYSTEM (a
  viewer sees what that person could open). With nobody signed in, file
  transfer says so.
- The settings page (`127.0.0.1:8740/settings`) opens for administrators
  only. The command-line settings act on the service's data when it's
  installed, and need an administrator's prompt.

## Installing

`install.ps1` (served per install link or deploy key) runs
`install-service --join <link>`; if that fails (no approval), it runs `join`
and `install`, the person's own install. `install-service.ps1` is the service
only, kept for old links.

A management tool running the script as SYSTEM installs the service without a
prompt (`elevated()` is already true).

## Upgrading, as the same computer

The server knows a computer by its identity's fingerprint (and owner).
Installing the service used to make a new identity, so the server listed a
second computer and the old one stayed offline. Now:

1. The person's process (not elevated) runs itself elevated with
   `install-service --from "<its data folder>"`. The folder is passed
   because the elevated process may be another account (an administrator
   typing their password), with a profile of its own. Run elevated already
   (an administrator's PowerShell), the install uses its own account's
   folder; run as SYSTEM (a management tool), there's no person's agent.
2. For a service **not installed before**, the elevated process copies
   `identity`, `server.json`, `access.json` and `detailed-logging` into
   ProgramData (over anything an earlier, uninstalled service left): plain
   files only, never a link or a junction, 1 MB at most each. A link given
   is still joined (the server treats the same identity and owner as the
   same computer).
3. Once the service runs, the person's copies are deleted (two agents never
   share an identity), by the elevated process and again by the person's
   own, and the person's install gives way (`give_way`: stopped, out of the
   Run key, the Start menu and Settings > Apps).

A declined approval exits with 1223 (`DECLINED`); only then does
`install.ps1` fall back to the person's own install. Any other failure
stops the script (the join link may be used already).

**Upgrade to Full Access** (computer's page, admins; or the settings page)
sends `upgrade` to the person's agent, which starts `install-service` as a
process of its own (never changing the serving process, which with UAC off
would already be elevated) and says after 10 minutes if nobody approved it;
it stays under way until that install ends, so a second prompt can't be
started over the first. The service's install tells the person's agent to
quit; its quit handler clears its copy and entries first, as that person. Nobody can approve it from afar:
the prompt is on the secure desktop the person's agent can't show. The
server marks it done when the computer reconnects with `runs_as: service`
(`agents.rs`), and gives up after 15 minutes without that.

## Known gaps

- The person's program file stays in `%LOCALAPPDATA%\Programs` after an
  upgrade (it may be the running process); nothing starts it.
- Remote desktop (RDP) sessions to the same computer aren't captured; the
  worker follows the console session.
