# Touch, Keyboard and Mouse

Settings for all of this are under **Settings > Touch and Input** in the
app. In a browser, the web console's **Settings > Remote Desktop** keeps
Touch Mode, Pointer Speed, Magnifier, Natural Scrolling and Special Keys (on
a touch screen) for that browser, and the web console's sessions and the
browser viewer follow them.

## Touch

**Touch Mode** decides what a tap does on a remote desktop:

- **Trackpad**: the screen works like a laptop's trackpad. Drag to move a
  cursor, tap to click where it is. Precise on a small screen.
- **Direct**: tap exactly where you want to click.

In both modes:

| Gesture | Does |
| --- | --- |
| Tap | Left click (tap twice for a double-click) |
| Two-finger tap, or long press and lift | Right click |
| Two-finger drag | Scroll |
| Pinch | Zoom |
| Three-finger tap | Show or hide the on-screen keyboard |

To drag (select text, move a window): in **Trackpad**, tap then press and
drag, or long press then slide; in **Direct**, just drag.

**Pointer Speed** and **Natural Scrolling** tune the trackpad.

In **Direct** mode on a desktop drawn small, holding or dragging a finger
shows a **magnifier** above it with a crosshair on the exact spot, since a
fingertip covers what it's aiming at. Turn it off with **Magnifier**
(Settings > Touch and Input, shown while Touch Mode is Direct). When a
desktop is zoomed in, two fingers pan it instead of scrolling.

## The on-screen keyboard

Type normally. On an RDP host, **Type as Key Presses** (Settings > Touch
and Input, on by default) sends what you type as key presses in the
remote's layout, which every server understands; turned off, it goes as
text instead.

The key bar has Esc, Tab, Ctrl, Alt, Shift, the system key (**Win**, **Cmd**
or **Super**, by what the computer runs), the arrows, Home, End, PgUp, PgDn,
Ins, Del, F1 to F12, PrtSc and Ctrl+Alt+Del. **Show Special Keys** on the
session's toolbar shows or hides it, and **Special Keys** (Settings > Touch
and Input) opens it with each session. Modifiers are sticky: tap Ctrl, then
C, for Ctrl+C.

## Hardware keyboards and mice

A Bluetooth or USB keyboard works as it would on a computer, shortcuts
included, and hides the on-screen key bars. A mouse, or a tablet keyboard
cover's touchpad, points where it is and clicks there, whatever **Touch Mode**
is set: left, right and middle buttons, and its wheel or two-finger scrolling.
The trackpad cursor hides while the mouse is used and comes back, where the
mouse left the pointer, when you use a finger again.

Zoomed in, the picture stays still while the mouse moves over it, so zooming
in makes the mouse more precise. To see more of the desktop, push the pointer
against an edge of the screen: the picture scrolls that way, faster the
closer to the edge. With one monitor of several shown, zoomed in past it, it
scrolls as far as that monitor's edges; zooming out past it, or panning
another monitor into view, goes back to all of them on RDP and VNC (a
Periscope computer sends only the monitor chosen, so it stays). Past the desktop's edge (the
**Special Keys** bar below it, and in the app the tab strip and sidebar on a
tablet or a desktop app in a window), pushing on keeps scrolling at full speed
until the pointer comes back over the desktop, you click something out there
(a key on the bar still goes), or it leaves the window. The same goes for the
web console and the browser viewer.

A pen or stylus points directly where it touches, whatever **Touch Mode** is
set, and moves the pointer as it hovers, but it isn't the mouse: the trackpad
cursor stays, and it doesn't scroll at the edges.

**Remote Keyboard Layout** should match the layout the remote machine uses
(English (US), German, French and eight more), so symbols land where the
keycaps say. It follows your device's language and region by default and can
be set per host (Edit Host, in the app and the web console).

## System keys on a computer

On Windows and Linux, **Settings > Touch and Input > System Keys** decides
where Alt+Tab, the Windows (Super) key, Ctrl+Esc and similar keys go during a
remote desktop:

- **Remote in Full Screen** (the default): to the remote desktop while it
  fills the screen (F11), and to your own computer in a window, the way
  Microsoft's Remote Desktop does it.
- **Always Remote**: to the remote desktop whenever it has the keyboard.
- **This Computer**: never to the remote desktop.

They only go to the remote while its session has the keyboard: clicking
another window or switching tabs gives them straight back. **Ctrl+Alt+Home**
gives them back until you click the remote desktop again, or put the
session's toolbar away with **Esc** (it opens the toolbar with the keyboard on
it), and
**Ctrl+Alt+End** sends Ctrl+Alt+Del, which no app can take from Windows (in
the browser viewer and on the web console's desktop page too). On
Linux with Wayland, KDE or GNOME may ask once whether Periscope may take
them.

A session takes the keyboard as soon as it shows the desktop, so you can
type straight away.

## The toolbar from the keyboard

**Ctrl+Alt+Home** opens a session's toolbar and puts the keyboard on its
first button, in the app, in the browser viewer and on the web console's
desktop page, as Microsoft's Remote Desktop brings up its connection bar.
Left and Right move along it (Home and End to its ends), Enter or Space
presses a button, Up and Down move through an open menu, and
**Esc** closes the menu, then puts the toolbar away, your typing going back
to the computer. The toolbar stays open while the keyboard is on it and
folds away 3 seconds after the keyboard leaves it (a click on the desktop,
say), as after the pointer leaves. AltGr+Home isn't taken: it goes to the
computer as usual.

**Settings > Touch and Input > Keyboard Shortcuts** (on a computer), or
**Ctrl+/** anywhere, lists the app's shortcuts: Ctrl+K for the command bar,
Ctrl+F to search, Ctrl+N to add a host, Ctrl+1 to 3 for Computers, Sessions
and Files, Ctrl+, for Settings, Ctrl+B for the sidebar, F11 for full screen
in a session, and Ctrl+Shift+F to find in a terminal. The web console's
list (**Keyboard Shortcuts** in its menu, or **?**) uses keys a browser
leaves free: **/** or Ctrl+K for the command bar, **N** to add a host,
Ctrl+, for Settings, Ctrl+B for the sidebar and Ctrl+Shift+F to find in a
terminal.

## Pens and drawing tablets

A pen at your device goes to the computer as a pen, not a mouse: its
**pressure**, **tilt**, the **eraser** end and the **barrel button** reach
drawing programs there (Krita, GIMP, Xournal++, Photoshop, OneNote,
Windows Ink), as if a drawing tablet were plugged into it. Hovering moves
the pointer without drawing; touching draws, harder for a thicker or darker
line where the program does that; the eraser end erases where the program
supports it; and the barrel button is the pen's own button (a right click
in most programs).

It works from the app with a stylus (an Android tablet's S Pen or USI pen, a
Windows pen, a Linux tablet) and from a browser that reports a pen (Chrome,
Edge, Firefox and Safari on a tablet or a pen computer), in the browser
viewer and so the web console, on a computer with Periscope Agent:

- **Windows** 10 (version 1809) or later, as the service or for one user: a
  pen, as Windows' own pen input (Windows Ink), at any display scaling. With
  the service it keeps working on a UAC prompt and the sign-in screen.
- **Linux**, X11 and Wayland: a virtual drawing tablet called "Periscope
  Pen", which the desktop maps over all its monitors (Periscope places the
  pen there, so it lands where you point on any monitor, a virtual display
  included, as the desktop describes its layout). The agent needs
  write access to `/dev/uinput`: the system service has it; for the agent
  installed for one user, Steam's and KDE Connect's device rules give it,
  or add this rule as root and sign in again:

    ```
    echo 'KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"' > /etc/udev/rules.d/60-periscope-uinput.rules
    udevadm control --reload && udevadm trigger
    ```

**Pen Pressure** in a session's More menu (shown once you've used a pen in
the session) turns it off and on; off, the pen works as the mouse (its tip
the left button). Where the computer can't take a pen,
the row says why: an older agent (**Update the agent**), a Linux
agent without `/dev/uinput`, or Windows before 1809. The choice is kept on
this device (in a browser, in that browser).

A pen goes to the computer only while you're in control, not in View Only,
**Draw** or with the mouse captured (where you may only watch, Pen Pressure
isn't offered). A pen held down when the app goes to the background, the
window is minimized or the browser tab is hidden is lifted at once, so
nothing stays pressed at the computer. While the person at the computer is
using their mouse, a hovering pen from afar doesn't move the pointer. RDP
and VNC hosts get the pen as the mouse.

Pen Pressure is proven with synthetic pens in test setups only; a real pen
is unchecked. See [Tested On](tested-on.md#agent-features).

## Drawing on the screen

**Draw** (the scribble on a session's toolbar, before Chat) lets you show
rather than tell: circle a button, point with a laser, draw an arrow. It's
a mode of its own, so a stroke never turns into a click on the computer:
while you're drawing, your clicks, taps, moves and the wheel don't reach
it (a note under the toolbar says so, "taps" once you touch the picture,
"clicks" with a mouse), and keys still go as usual, except **Esc**, which
closes the color picker if it's open and otherwise leaves Draw (with Ctrl,
Alt, Shift or the Windows or Command key held, Esc and D aren't Draw's). It's offered when the computer can show the
strokes (Periscope Agent on Linux and Windows, and a phone being helped),
while you only watch too.

- **The tools**, on a bar at the bottom of the picture: **Laser** (the
  first each session; a dot with a trail that fades in under a second),
  **Pen**, **Highlighter**, **Arrow** and **Box**, then your color,
  **Undo**, **Clear** (all of yours) and **Keep**. Strokes fade 4 seconds
  after you finish them; with **Keep** on they stay until you turn it off
  (a short note says so when you turn it on).
- **Your color** is worked out from your name (your account's, else this
  device's), the same one wherever you are. Tap it (or hold it) to pick
  another of six; the pick is kept on this device.
- **With a mouse**, the left button draws (right and middle do nothing).
  A **pen or stylus** draws as soon as Draw is on. **On a touch screen**,
  one finger draws, and two fingers still move and zoom the picture (a
  stroke the first finger began is taken back).
- **The D key** turns Draw on and off while you only watch (otherwise D is
  typed on the computer as usual). On a phone's narrow toolbar Draw is in
  More, and **Stop Drawing** takes the toolbar's one free button while you
  draw (View Only and Chat are in More meanwhile).

The person at the computer sees the strokes over everything, with a small
"(name) is drawing" at the top center, and their clicks go through to
what's under them; nothing there takes the keyboard. On a Linux computer
and a phone being helped the strokes are in the picture you see too. On
Windows 10 (version 2004 and later) and Windows 11 they're left out of the
computer's screenshots, recordings and Periscope's own picture, so your
view draws your strokes itself. On Windows they're shown over the sign-in
screen and UAC's prompts too, with the agent installed as the service.

On Linux the strokes show on X11 and on Wayland desktops with KDE Plasma,
GNOME and others that offer an overlay (or through Xwayland). An agent
installed as the system service with nobody signed in (the sign-in screen
on Wayland) has no desktop to draw on, so Draw isn't offered then; see
[Troubleshooting](troubleshooting.md#periscope-agent).

If a key misbehaves, **Show Input Log** (Settings > About > Diagnostics)
lists every key Periscope sends, which is useful in a bug report.

## Accessibility

What Periscope supports today, and where it stops:

- **Keyboard.** The web console can be used from the keyboard alone: a
  Skip to Content link, menus with the arrow keys and **Esc**, and dialogs
  that keep focus inside until they close. In the app, Tab and the arrow keys
  move between controls, the accent swatches included. During a session the
  keyboard belongs to the remote computer (that's the point), so
  **Ctrl+Alt+Home** brings up the session's toolbar with the keyboard on it,
  in the app, the browser viewer and the web console's desktop page (see
  [above](#the-toolbar-from-the-keyboard)).
- **Screen readers.** Buttons and icons have names, the status dots say
  their status in words, and notices are announced as they appear, on both
  the app and the web console. This hasn't been checked end to end with
  each screen reader (NVDA, VoiceOver, TalkBack, Orca); if something isn't
  read or can't be reached, please open an issue. A remote computer's screen
  is a picture: a screen reader on your side can't read what's on it.
- **Text size.** **Settings > Appearance > Text Size** in the app (on top of
  the system's own size) and in the web console (on top of the browser's
  zoom, which works too).
- **Reduce motion.** **Settings > Appearance > Reduce Motion** in the app and
  the web console, and both follow the system's own reduce-motion setting, as
  the browser viewer does. With it on, pages, dialogs, sheets, menus and
  messages appear and go at once, nothing slides or flashes, and anything
  that says it's working holds still (a still ring, a full loading bar, the
  connecting periscope pinging slowly).
- **Color and contrast.** Text meets WCAG AA contrast in both themes, the
  status of a computer is shown by a shape as well as a color, and the
  accent color can be any you pick.
- **Touch.** Controls are at least 44 px to tap on a touch screen.
