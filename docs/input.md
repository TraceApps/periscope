# Touch, keyboard and mouse

Settings for all of this are under **Settings > Touch and Input**.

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
(Settings > Touch and Input). In a browser, these are in the web console's
**Settings > Remote Desktop**, kept for that browser, and the web console's
sessions and the browser viewer follow them. When a desktop is zoomed in, two fingers pan
it instead of scrolling.

## The on-screen keyboard

Type normally; text reaches the remote as key presses in the remote's
layout (**Type as Key Presses**), which every server understands.

**Show Special Keys** opens the key bar with each session: Esc, Tab, Ctrl,
Alt, the Windows or Super key, arrows and function keys. Modifiers are sticky:
tap Ctrl, then C, for Ctrl+C.

## Hardware keyboards and mice

A Bluetooth or USB keyboard works as it would on a computer, shortcuts
included, and hides the on-screen key bars. A mouse clicks, right-clicks and
scrolls directly.

**Remote Keyboard Layout** should match the layout the remote machine uses
(US, German, French and eight more), so symbols land where the keycaps say.
It follows your phone's language by default and can be set per host.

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
gives them back until you click the remote desktop again (it also opens the
session's toolbar with the keyboard on it; **Esc** puts it away), and
**Ctrl+Alt+End** sends Ctrl+Alt+Del, which no app can take from Windows. On
Linux with Wayland, KDE or GNOME may ask once whether Periscope may take
them.

A session takes the keyboard as soon as it shows the desktop, so you can
type straight away.

## The toolbar from the keyboard

**Ctrl+Alt+Home** opens a session's toolbar and puts the keyboard on its
first button, in the app, in the browser viewer and on the web console's
desktop page, as Microsoft's Remote Desktop brings up its connection bar.
Tab or the arrow keys move along it, Enter or Space presses a button, and
**Esc** puts it away, your typing going back to the computer. The toolbar
stays open while the keyboard is on it.

If a key misbehaves, **Show Input Log** (Settings > About > Diagnostics)
lists every key Periscope sends, which is useful in a bug report.
