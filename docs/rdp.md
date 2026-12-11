# Remote Desktop (RDP)

RDP reaches **Windows** (Pro, Enterprise and Server editions have the
server built in) and **Linux**: GNOME and KDE Plasma both have a Remote
Desktop server built in, and **xrdp** adds one to almost any other desktop.
Periscope uses H.264 and RemoteFX, so the desktop stays smooth and sharp
even over mobile data.

Sound comes through from Windows, GNOME and xrdp. KDE's Remote Desktop
(krdp) doesn't send sound.

## Signing in

- **Authentication** in Edit Host: leave it on **Automatic** unless the
  server refuses. Most Windows machines need **NLA**; KDE hosts
  need **TLS Only**.
- **Certificates**: the first time you connect, Periscope shows the server's
  certificate fingerprint and asks whether to trust it. If it ever changes,
  Periscope warns you before sending your password. Trusted certificates are
  listed under **Settings > Security > Trusted Servers** (RDP Certificates),
  each with **Forget**, in the app and the web console.
- **When it can't sign in**, or the computer ends the session, Periscope
  says why in plain words, with what to do: see
  [Troubleshooting](troubleshooting.md#rdp).

## The desktop

- **Resolution**: **Match This Device** sizes the desktop to your screen and
  follows it when you rotate, resize the window, or fold and unfold a
  foldable. Or pick a fixed size. KDE hosts always use their own screen size.
- **Scaling** (Settings > Remote Desktop): **Automatic** fits the desktop,
  except on a phone held upright with a wide desktop, where it fills the
  screen top to bottom instead of leaving most of it black; turn the phone
  and it fits again. **Fit** always shows the whole desktop, **Fill** fills
  the screen and pans, **Actual Size** is sharpest for text. Pinch to zoom
  any time. While a zoomed desktop moves, an overview in the corner shows
  where you are; drag on it to go somewhere else. The web console and the
  browser viewer show the same overview.
- **Hardware Video Decoding** (on by default, on Android and in the Linux and
  Windows app): H.264, which most Windows PCs send, is decoded by the
  device's video hardware instead of its processor, which saves battery and
  heat (on Linux through VA-API, on Windows through Direct3D 11). Periscope compares the first
  frames against its own decoder and only switches when they match and
  arrive on time. KDE's krdp sends H.264 too (encoded on the PC's graphics
  card where it can), as do most Windows PCs and GNOME.
- **Capture Mouse** (the **More** menu, on Android with a mouse, Windows and
  Linux; and in the web console) keeps the mouse in the session. A
  computer that takes relative mouse movement gets the mouse's movement as
  it is, which games that turn the view with the mouse need; others (xrdp
  and FreeRDP 3.15's servers, for two) get the pointer moved by as much as
  the mouse goes, so those games work better through an agent.
  **Ctrl+Alt+Shift+Z** lets it go (Esc in the web console).
- **Performance** (**Show Performance** in the toolbar's **More** menu) shows how the session is
  doing: frames a second with a half-minute trace, bandwidth, the network's
  round trip (Android and Linux), the codec and the desktop's size. It
  stays on until you hide it, for VNC too. In the web console the round
  trip is the whole way: your browser to the server, and the server to the
  computer.
- **Monitors**: a machine with several screens can be shown all at once or
  one at a time from the toolbar's **Monitors** button.
- **View Only**: watch the screen without sending your mouse, keyboard or
  clipboard. Switch it from the **More** menu (**Take Control** switches
  back, as does the glasses button on the toolbar while it's on), or make it the
  host's default (Edit Host > Display > View Only).
- **Back and forward mouse buttons** work, as on the computer itself.
- **Picture-in-Picture**: keep watching a session small while you use
  other apps. On Android it happens as you leave the app (**Settings >
  Remote Desktop > Picture-in-Picture** turns that off), with Disconnect on
  the small window; on
  Windows and Linux the toolbar's button shrinks Periscope into a small
  window on top of the others. Drag it, resize it from its corner, and
  double-click it to come back. It's watch-only; VNC sessions have it too.
- **Use All Monitors** (Edit Host, Display): the other way round, a session
  across every monitor on your computer, one remote screen each. Windows,
  KDE Plasma and X11 desktops; GNOME on Wayland doesn't let an app span its
  window. F11 gives the window back.
- **Quality**: **Automatic**, **Best**, **Balanced** or **Low Bandwidth**,
  app-wide or per host. It decides the desktop's effects and tells the
  server what kind of network this is:

  | Quality | Wallpaper | Animations | Visual Styles | Font Smoothing |
  | --- | --- | --- | --- | --- |
  | Best | On | On | On | On |
  | Automatic | On | Off | On | On |
  | Balanced | Off | Off | On | On |
  | Low Bandwidth | Off | Off | Off | Off |

  Each can also be set on its own for a host (Edit Host, This Host Only):
  a slow link with smooth fonts kept, say, or Best without the wallpaper.
  Windows honors these; a KDE desktop (krdp) streams its screen as it is.

Tap the tab at the top of the screen to bring back the toolbar. Its
**More** menu (a sheet from the bottom on a phone) has **View Only**,
**Capture Mouse**, **Send Ctrl+Alt+Del**, **Type Clipboard Text** (for login
screens and password prompts that won't take a paste), **Copy the
Computer's Clipboard** (when it has something), **Send Files**, **Browse
Files**, **Shared Files**, **Mute**, **Save Screenshot**, **Record Session**
(an MP4 on this device, pictures only; see
[where saved files go](files.md#where-saved-files-go)), **Show
Performance**, **Session Info**, [**Power**](wake.md#sleep-restart-and-shut-down)
and **Disconnect**.

## Sound, microphone and clipboard

- **Play Sound** brings the remote's sound to this device.
- **Send Microphone** lets the remote hear this device's microphone, for
  calls on the remote machine. Android asks for permission the first time.
  Its button says whether it's on, muted, waiting for the computer to ask,
  or that no microphone could be opened here (none, or another app has it).
- **Share Clipboard** keeps text in step both ways: copy on one side, paste
  on the other.

All three can be set app-wide or per host.

## Files

With Windows, **files copy and paste like text**:

- **From the remote**: copy files in Explorer. On Linux, paste them in your
  file manager; they come over as the paste runs, never before. Elsewhere a
  card offers to **Save** them: on a phone to **Downloads** (folders
  included), on a computer to Periscope's folder in Downloads.
- **To the remote**: on a Linux or Windows computer, copy files or folders
  in your file manager and paste in Explorer, or drag them onto the session
  and they're pasted where you drop them. Anywhere, **Send Files** in the session menu picks files; paste
  them in Explorer, or tap **Paste Now** to send Ctrl+V.

KDE's krdp shares text only. See [Files](files.md) for the other ways,
including a folder the remote sees as a drive (**Share a Folder**, on
Android and Linux; not in the Windows app) and the SFTP file browser.

## Remote Desktop Gateway

For machines behind a Remote Desktop Gateway (common at work), fill in the
**Remote Desktop Gateway** section of Edit Host: **Gateway Address**, and
**Gateway Username** and **Gateway Password** if they differ from the
host's. The web console's desktop connects through it too.

A gateway replaces an SSH tunnel: a host uses one or the other. For a
machine that only an SSH host can reach, use **Connect Through** instead
(see [Connecting through another SSH host](ssh.md#connecting-through-another-ssh-host)).

## Keyboard

Keys go to the remote as the keys they are, so shortcuts and games work.
Set **Remote Keyboard Layout** (app-wide or per host) to the layout the
remote machine uses, so symbols come out right. See
[Touch, keyboard and mouse](input.md).
