# Touch, keyboard and mouse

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
  the app and the web console. This hasn't yet been checked end to end with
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
