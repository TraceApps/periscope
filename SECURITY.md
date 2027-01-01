# Security Policy

Periscope reaches into other people's computers, so a security problem in
it matters. Thank you for reporting one privately.

## Reporting a vulnerability

**Don't open a public issue.** Use GitHub's private vulnerability
reporting instead: open the repository's
[**Security** tab](https://github.com/TraceApps/periscope/security) and
choose **Report a vulnerability**. Only the maintainer sees the report.

Please include:

- what an attacker can do, and what they need first (an account, a role, a
  share link, a help link, being on the same network, a setting turned on
  or off);
- the Periscope version (in the app or the web console under **Settings >
  About**; an agent's on its settings page or its computer's page) and the
  platform;
- the steps to reproduce, and a proof of concept if you have one;
- whether you'd like to be named in the advisory.

The fix goes into a release with a GitHub security advisory that credits you unless you'd
rather not be named. Please give that time before you talk about it in
public.

## Rewards and duplicates

There is no bug bounty and no paid reward. Confirmed reports are credited
in the advisory and the release notes. One report per problem: a report of
something already reported is closed with a pointer to the first one, and
everyone who reported it before the fix is credited.

## Supported versions

Only the latest release, preview and dev releases included, gets security
fixes. Update before reporting if you can, and say if you can't.

## In scope

- **The Periscope app** (Android, Linux, Windows): stored passwords and
  keys, the app lock, backups and sync, certificate and host key pinning,
  links it opens (`ssh://`, `vnc://`, `rdp://`, help invites), the updater.
- **Periscope Agent** (Linux, Windows): who it lets in and with what
  rights, its settings page, the Windows service and its tray program,
  Run Command, Port Forwarding, Remote Printing, Privacy Mode, Block
  Keyboard and Mouse, file transfer, the uninstaller and updater.
- **Periscope Server and its web console**: sign-in, two-step verification,
  single sign-on, roles and sharing, invites, share links, help links and
  Invite a Helper, the relay, the HTTPS bridge, the web terminal and web
  desktops, Recordings, Session Reports, Activity and its export, backups.
- **The browser viewer** and **Periscope Help for Windows**.
- **The end-to-end encryption** between a device and a computer: anything
  that lets the server, the relay or anyone on the network read or change
  a session [it shouldn't be able to see](docs/security.md#what-the-server-can-and-cant-see).

## Out of scope

- What [Security and Backups](docs/security.md#what-the-server-can-and-cant-see)
  already says the server can see (the HTTPS bridge, the web terminal, web
  RDP and VNC), unless it sees more than that.
- An admin of your own server doing what admins are allowed to do.
- A server reached over plain `http://` from outside your own network,
  which the app and the web console warn about.
- The Windows files being unsigned, and antivirus warnings about them.
- Bugs in RDP, VNC or SSH servers that Periscope connects to, and in
  third-party sign-in providers.
- Denial of service that needs an account to flood the server, and
  findings from automated scanners without a way to exploit them.

The [security page](docs/security.md) describes how each part is meant to
work, which helps tell a flaw from a design choice.
