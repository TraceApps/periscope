<p align="center">
  <img src="assets/periscope.png" alt="Periscope" width="120">
</p>

# Periscope

**All your computers, from anywhere.**
<small>From [TraceApps](https://traceapps.github.io/docs/).</small>

!!! note "Public preview"
    Everything planned for this round is built, and it's being tested on
    real hardware now. Some of it has only run in test setups (virtual
    machines, emulators, simulated servers), so expect rough edges, and
    please [report what you find](https://github.com/TraceApps/periscope/issues/new/choose),
    what works as much as what doesn't. [Tested On](tested-on.md) says what
    has been proven where.

Periscope reaches the computers you look after from your phone, tablet or
computer. It speaks **RDP** (Windows, and Linux desktops such as GNOME and KDE
Plasma), **VNC** (Macs, Raspberry Pis, most Linux desktops) and **SSH**,
browses files over **SFTP**, and wakes sleeping machines with
**Wake-on-LAN**. It runs on Android, Linux and Windows, and is built for
foldables and tablets as much as phones.

It also comes with its own remote access platform, for computers behind
someone else's router or when you want more than a protocol gives you:
**[Periscope Agent](agent.md)** on the computer (Linux and Windows),
**[Periscope Server](server.md)** on a machine of yours in Docker, and any
**[browser](browser.md)** as the viewer.

<div class="grid cards" markdown>

- :material-flag-checkered: **[Start Here](start-here.md)**: from nothing to your first session, in five steps.
- :material-download: **[Install](install.md)**: Android, Linux (AppImage) and Windows.
- :material-server-plus: **[Adding Hosts](hosts.md)**: add, find, import or quickly connect.
- :material-monitor: **[Remote Desktop](rdp.md)**: Windows and Linux desktops, with sound, files and more.
- :material-apple: **[VNC and Macs](vnc.md)**: Screen Sharing and every other VNC server.
- :material-console: **[SSH Terminal](ssh.md)**: keys, snippets and port forwards.
- :material-monitor-dashboard: **[Periscope Agent](agent.md)**: fast, sharp remote access to your own computers.
- :material-server: **[Periscope Server](server.md)**: your own hub: people, computers, install links, a relay.
- :material-web: **[In a Browser](browser.md)**: any computer with the agent, from any browser.
- :material-gesture-tap: **[Touch, Keyboard and Mouse](input.md)**: trackpad mode, the key bar, hardware keyboards and system keys.
- :material-folder-sync: **[Files](files.md)**: two panes, drag and drop, copy and paste.
- :material-power: **[Wake-on-LAN](wake.md)**: wake machines that are asleep.
- :material-shield-lock: **[Security and Backups](security.md)**: what's kept where, the app lock, sync and backups.
- :material-update: **[Updates](updates.md)**: how the app keeps itself current.
- :material-lifebuoy: **[Troubleshooting](troubleshooting.md)**: what to try, and how to send a log.
- :material-check-decagram: **[Tested On](tested-on.md)**: what has been proven on real hardware, and what only in test setups.

</div>

## Highlights

- **Your own remote access platform**: [Periscope Agent](agent.md) and
  [Periscope Server](server.md) reach your computers from anywhere, with
  smooth pictures from the graphics card, sound, every monitor, files and a
  clipboard that carries pictures and files, in the app or a browser.
- **All three protocols in one Computers list**, with live previews of each
  desktop, favorites, tags, and the operating system's logo on every card.
- **Help someone with nothing installed**: [Help Someone](server.md#help-someone)
  gives a link and a code; they share their screen from a browser, an Android
  phone or Periscope Help for Windows, and nothing stays behind.
- **Made for working together and for looking after many computers**:
  several people on one computer ([Together](browser.md#together)),
  [Draw](browser.md#draw) on the screen to show what you mean,
  [Privacy Mode](agent.md#privacy-mode), [Run Command](server.md#run-command)
  on many computers at once, [Port Forwarding](agent.md#port-forwarding),
  [Remote Printing](agent.md#remote-printing) and
  [Recordings](server.md#recordings) kept on your server.
- **The web console is a full client**: computers, remote desktops, terminals
  and files from any browser, and it installs as an app.
- **Sessions stay open** in tabs while you switch between them or leave the
  app, and the tabs can be [moved and
  grouped](hosts.md#moving-and-grouping-tabs).
- **Made for touch**: a trackpad mode for precise clicking on a small screen,
  a key bar with Ctrl, Alt, Esc and the rest, and full hardware keyboard and
  mouse support.
- **Files both ways**: a two-pane file browser for any machine with SSH, and
  copy and paste of files over RDP with Windows.
- **Wake-on-LAN that sets itself up**: Periscope finds MAC addresses on its
  own wherever it can, and can wake through your router from anywhere.
- **Private by design**: passwords and keys live in the system keychain, an
  optional app lock guards the app, and backups are always encrypted.

The Windows files are to be signed through the SignPath Foundation: see the
[Code Signing Policy](code-signing.md).
