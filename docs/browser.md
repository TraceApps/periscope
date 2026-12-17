# In a Browser

Any computer with [Periscope Agent](agent.md) can be used from a web
browser: on a phone, a tablet, or a computer that isn't yours, with nothing
to install.

## Connecting

- **Through your [Periscope Server](server.md):** sign in to its web page,
  find the computer in **Computers**, and press **Connect**. It opens in a tab
  of its own, one per computer: Connect on a computer already open brings
  that tab forward (in the same window when the web console is
  [installed on a phone or tablet](server.md#on-your-home-screen)).
- **On the same network, without a server:** open `http://<computer>:8740`.
  The computer asks how you'd like in, as it does for the app (pairing, a
  password, a one-time code, or someone allowing it), with **Cancel** to back
  out, as in the app.

While it connects, the page shows the computer's last picture (where the
server keeps them) and how far it's got (Connecting, then Waiting for the
first picture), with **Cancel**. If it can't
connect, or the session ends, it says why, with **Back to Computers**,
**Try Again** or **Reconnect**, and **Wake and Connect** when the computer is
asleep and yours to wake. The app and the web console's remote desktop and
terminal show the same. When someone at the computer says no (or doesn't
answer in time), it says "Desk didn't let this browser in. Someone there said
no, or didn't answer in time." with **Try Again** and **Back to Computers**;
nothing asks them again by itself.

It's tested in Chrome and Vivaldi; other Chromium-based browsers (Edge,
Brave) are the same underneath, and get the most (clipboard pictures,
saving straight into a folder). Firefox and Safari should work, with fewer
of those extras.

## The toolbar

A session is always dark, whatever the page's theme, as in the app and the
web console. A small gray tab at the top of the screen opens the toolbar,
the same as the app's, with the same icons, in the same order: the signal,
View Only (while you only watch; tap it to take control), Touch Mode (on
touch screens), Monitors, Fit, Full Screen, Keyboard (on touch screens),
Special Keys, Picture-in-Picture, Draw, Chat and **More**, showing only what
applies. It closes 3 seconds after the pointer (or the keyboard) leaves.
**More** opens under its button, lined up with the bar's right edge; on a
phone it rises from the bottom as a sheet, above the Special Keys row. On a
phone the bar keeps the name, the connection, one button for the moment
(View Only, else Chat while it has unread messages or is open), Special
Keys and **More**, which has the rest, first what the bar left out, in the
bar's own order (Touch Mode, Monitors, Fit, Full Screen, Keyboard,
Picture-in-Picture, Draw, Chat), as in the app and the web console. Short notes
(such as "Slow network: 30 fps") show as a pill below the toolbar and go
after 4 seconds.

A phone being helped through [Help Someone](server.md#help-someone) adds
its **Back**, **Home** and **Recent Apps** to the bar, with
**Notifications** and **Quick Settings** in More. A
[share link's](server.md#share-links) guest sees whose computer it is and
how long the link has left under its name, with **Leave** at the end of the
bar, and no Chat. When someone you're helping from a browser starts
Periscope Help on their computer, a card says "They started Periscope Help,
so you can control their computer." with **Connect**, which opens it.

From the keyboard, **Ctrl+Alt+Home** opens the toolbar with its first button
focused, as in the app and on the web console's desktop page: Left and
Right move along it (Home and End to its ends), Up and Down move through an
open menu, and
**Esc** closes the menu, then the toolbar, and your typing goes back to the
computer. The toolbar stays open while the keyboard is on it and folds away
3 seconds after it leaves; AltGr+Home still goes to the computer. Keys pressed on the toolbar, its menus and its cards stay in the
page. Session Info, Disconnect and the Files questions keep the keyboard
inside them while they're open, and **Esc** closes them.


- **The signal icon:** the connection's quality, as bars, **green**, **gold**
  or **red**; tap it to show **Performance**, the same card as the app's:
  below the toolbar at the left (under the **REC** badge while recording),
  frames a second with its last half minute, bandwidth, round trip, packet
  loss, whether the connection is direct or relayed, and frames dropped,
  decoding time and buffering. Each has a dot, green, gold or red, by
  whether it's fine, and a line says in words what's slow, if anything is
  ("The network is dropping packets", "Going through the relay: a direct
  path would be faster"), then the codec and picture size.
- **Touch Mode** (on touch screens): **Trackpad**, where your finger moves
  the pointer as on a laptop's trackpad, or **Direct**, where you touch what
  you want to click.
- **Monitors:** all of them, one at a time, or a **Virtual Display** (see
  below; not offered while in View Only). Under them, on a computer with
  more than one (a virtual display counts), **Follow Remote Cursor** and **Follow Remote Window Focus**
  show the monitor the computer's pointer or its window in use goes to (see
  [Following the pointer and windows](agent.md#following-the-pointer-and-windows));
  their defaults are in Settings > Remote Desktop.
- **Full Screen.** In Chrome and Edge it also sends your shortcuts (Alt+Tab,
  the Windows key, Ctrl+W) to the computer; hold Esc to leave.
- **Keyboard** (on touch screens): brings up your keyboard to type on the
  computer, with a row above it for Esc, Tab, Ctrl, Alt, Shift, the system
  key (Win, Cmd or Super, by what the computer runs), the arrows, Home, End,
  PgUp, PgDn, Ins, Del, F1 to F12, PrtSc and Ctrl+Alt+Del. Ctrl, Alt, Shift
  and the system key stay down for the next key, from the row or from your keyboard (tap
  **Ctrl**, then type **c**, for Ctrl+C), and are let go after it.
- **Safe Mode:** a chip beside the computer's name while it's in Windows'
  Safe Mode; it opens Power, with **Restart Normally**.
- **Private:** a chip beside the computer's name while Privacy Mode is on
  (only its icon on a phone); clicking it turns Privacy Mode off.
- **More:** View Only or Take Control, Capture Mouse (Release Mouse while
  it's captured), Send Ctrl+Alt+Del, Type Clipboard Text, Block Keyboard and
  Mouse (see [Periscope Agent](agent.md#connecting-from-the-app); for a
  computer's owner and admins, where it can), **Privacy Mode** (see
  [Privacy Mode](agent.md#privacy-mode); the same people, where it can, or
  grayed with why; it asks first the first time in each browser), **Lock on Disconnect** (for the
  computer's owner and admins: the computer locks when this session leaves),
  Copy the Computer's Clipboard, Send Files, Browse Files,
  [**Remote Printing**](#remote-printing), **Port Forwarding** (always grayed
  here, see [below](#port-forwarding)), **Pen Pressure** (once you've used a
  pen, see [Games](#games)), Game Mode, Mute, Save Screenshot, Record
  Session, Show Performance, Session Info, **Invite** (**Invite a Helper** in a help session; see
  [Together](#together)), **Leave a Note** (see [below](#leave-a-note)),
  Frame Pacing, Video, **Power** (Sleep, Restart, Restart in Safe Mode on a
  Windows computer with the agent installed as the service, or Shut Down,
  asking before all but Sleep; when you're signed in to the server and may
  use it; after Restart the page waits on **Restarting** and connects again
  by itself, see [Restart and Reconnect](wake.md#restart-and-reconnect)) and Disconnect. Disconnect goes back to your computers when
  you're signed in to the server (a share link's guest, or the computer's own
  page on the network, gets the page saying it ended, with Reconnect and
  **Details** for the reason). **Ctrl+Alt+End** sends Ctrl+Alt+Del from your
  keyboard, as in the app and the web console.
  **Unblock Keyboard and Mouse** stays there while
  they're blocked, even in View Only. In View Only the computer's pointer
  is drawn where it is, and your own mouse is a plain arrow (turning it on
  lets a captured mouse go).

## Touch and keyboard

On a touch screen it behaves like the app:

- **Tap** to click, **two-finger tap** to right-click, **drag** to move
  the pointer (Trackpad) or drag things (Direct).
- **Two fingers up or down** to scroll.
- **Pinch** to zoom into the picture, and drag with two fingers to look
  around it. Zoomed in, the computer sends a sharper picture. While the
  view moves, an overview of the whole desktop shows in the corner, as in
  the app; drag on it to go somewhere else.
- **Three-finger tap** brings up the keyboard.

A hardware keyboard sends every key to the computer, shortcuts included,
except while you're typing in the page's own fields.

A mouse, or a tablet keyboard cover's touchpad, points where it is and clicks
there, whatever Touch Mode is set, as in the app; the trackpad cursor hides
while it's used. Zoomed in, the picture stays still under the pointer and
scrolls only when you push the pointer against an edge, faster the closer to
the edge, and on past the bottom one over the **Special Keys** bar until you
press a key or leave the window. A pen points where it touches and moves the
pointer as it hovers, but leaves the trackpad cursor shown and doesn't scroll
at the edges, as a stylus in the app.

## Draw

**Draw** (the scribble on the toolbar, before Chat) works in the browser as
in the app (see [Drawing on the screen](input.md#drawing-on-the-screen)):
circle something, point with the laser, draw an arrow. While it's on, a
note under the toolbar says your clicks (or taps) don't reach the computer,
and nothing but your keys does: no clicks, moves or wheel. **Esc** closes
the color picker if it's open, and otherwise leaves Draw (with Ctrl, Alt,
Shift or the system key held, Esc and D aren't Draw's). It's there whenever the computer can show strokes, while you only watch
too, and for a share link's guest.

- **The draw bar** at the bottom of the picture (on a phone, just above
  Special Keys): **Laser** (the first each session), **Pen**,
  **Highlighter**, **Arrow**, **Box**, your color, **Undo**, **Clear** and
  **Keep**. Strokes fade 4 seconds after you finish them; with Keep on they
  stay until you turn it off (a short note says so when you turn it on).
- **Your color** comes from your name (your account's when you're signed in
  to the server, else this browser's; a share link's guest is "Guest").
  Click it, or hold it on a touch screen, to pick another of six; the pick
  is kept in this browser.
- **D** turns Draw on and off while you only watch (in control, D is typed
  on the computer). With a mouse the left button draws; a pen draws at
  once; on a touch screen one finger draws and two fingers still zoom and
  move the picture. On a phone Draw is in **More**, and **Stop Drawing**
  takes the bar's one free button while you draw (View Only and Chat are in
  More meanwhile).
- Leaving Draw keeps what's drawn (it fades as usual); disconnecting takes
  your strokes off the computer's screen, and a reconnect starts clean.

## Chat

**Chat** in the toolbar talks to whoever's at the computer: say you're
about to take over, or ask them to click something. It looks and works the
same in the app and in the browser. On a wide window (720 pixels and up) the
chat sits beside the picture and the picture makes room for it, so nothing
on their screen is hidden behind it; on a phone it's a sheet over the lower
part of the picture, above the keyboard. Enter sends and Shift+Enter starts
a new line.

Each run of messages has its name and time over it ("Sam, 4:42 PM"). Under
your last message it says **Sending** until it reaches the computer, then
**Sent**, then **Seen** once the chat window at the computer has shown it,
and three dots show while they type. Your chat says Seen and typing to them
the same way, only while the chat is open and the window is in front. A
computer whose agent is older than this shows Sending alone, as before.

A web address in a message is a link, shown in full as it was written, and
opens in a new tab only when you click it. A right click (or a long press)
on a message offers **Copy Text**.

A message from them while the chat is closed slides down under the toolbar
for 6 seconds with their name, its first line and **Open**, and Chat counts
what's unread (up to 9, then 9+), with a dot on the toolbar's tab. A soft
chime plays for it while the chat is closed or the tab isn't in front,
unless the sound is muted.

While Periscope isn't in front (another window is, the app is in the
background, or the session is a tab behind another), a message is also your
system's notification, with their name, the message and **Open**, which
brings the session forward with its chat open. In the app you can reply
from it: on Android and in the notification on KDE Plasma there's a reply
box, on Windows a box with **Send**; on other Linux desktops it has Open.
The notification makes no sound of its own (the chime is the sound, so
**Play Sound** off silences both), and none comes while the chat is open in
front. Your system's notification settings for Periscope apply as for any
app. In the browser the notification comes once you've allowed it: the
browser asks the first time you send a message (only on a secure page, the
server's https address or localhost); a browser's notification has no reply
box, so clicking it brings the tab back with the chat open. A message sent
as the connection drops goes when it's back, once.

What's kept: on your side the conversation stays for as long as the
session's tab or screen is open, through reconnects; nothing is written down
anywhere, and it's gone when you close it. What the computer keeps is in
[At the computer](agent.md#at-the-computer).

## Leave a Note

**Leave a Note** in **More** (beside Invite) leaves a message for whoever
uses the computer next, shown on a card there once nobody's connected. It's
the same as in the app; see [Leave a Note](agent.md#leave-a-note) for where
it shows, how notes are kept and the computer page's **Notes Left**.

## Together

Up to 6 people can be on one computer at once, all seeing the same picture.
One of them is **in control** (their mouse, keyboard, files and clipboard
reach the computer) and the others are **watching**. It works the same in
the app and in the browser, and the web console's In Use offers the same
choices before it opens the tab.

- **Joining:** connecting to a computer someone is on asks first ("Desk Is
  In Use": "Alex is connected to Desk. Join to watch with them; you can ask
  for control once you're in."), with **Cancel** and **Join**. The computer's
  owner and admins also get **Take Over**, which gives them control at once;
  nobody is disconnected either way. You get in the way you always would
  (allowed at the computer, paired, a password); Join only says you'll watch
  beside whoever's there. With 6 people on, it says Desk "has as many people
  on it as it can take" and you're connected once someone leaves.
- **The faces:** with two or more on, the bar shows their faces (the first
  letter of each name in their color, whoever's in control first, three at
  most and how many more), with a green dot on whoever is using the mouse or
  keyboard right now. While you watch, a **Watching** chip says why your
  input goes nowhere ("You're watching. Alex is in control.").
- **People:** the faces open the people sheet (a sheet from the bottom on a
  phone, a panel under the faces on a wider window): each person with **In
  control**, **Watching** or **You**. On your own row: **Ask for Control**
  (it says **Asked** while it waits), **Take Control** when nobody is in
  control (or always, for the computer's owner and admins), or **Stop
  Controlling** while you have it. On someone else's row, for whoever's in
  control and the computer's owner and admins: **Give Control** and
  **Remove** (asked first: "Remove Sam?"). Nobody can remove an owner or
  admin unless they're one.
- **The ask card:** an ask for control goes to whoever's in control, as a
  card ("Sam asks for control. You'll keep watching.") with **Not Now** and
  **Give Control**. Unanswered after 30 seconds, it goes, and the one who
  asked is told. With nobody in control, Ask for Control gives it at once.
- **Notices** are quiet and grouped: people joining or leaving within two
  seconds are one line ("Sam and Jodie joined"), and control changing hands
  says who ("Alex gave control to Sam", "Sam took control. You're
  watching.").
- **Named pointers:** everyone's pointer, watchers' too, shows on the
  picture as an arrow in their color with their name; whoever's in control
  has only their name, beside the computer's own pointer. A pointer that
  stays still for 5 seconds fades.
- **Invite**, at the foot of the people sheet and in **More** (so it's there
  before anyone else is on), copies a share link to watch this computer:
  it works once, for an hour, and its guest isn't asked about at the
  computer (unless the computer asks every time). It's for the
  computer's owner and admins, who may make share links; for anyone else
  it's grayed with why, and it isn't there at all when you're not signed
  in to the server. The people sheet closes once it's done, and the notice
  says what happened. A help session has **Invite a Helper** in its place
  (see [Help Someone](server.md#help-someone)).
- **What goes to everyone:** the picture, the sound, Draw and Chat (one
  conversation for all, each message by who wrote it; a share link's guest
  has no chat). **What stays with whoever's in control:** the mouse and
  keyboard, files, the computer's clipboard, which monitor is shown,
  virtual displays, Block Keyboard and Mouse and Privacy Mode. While you
  watch, those rows in More are shown grayed with why.
- **Leaving:** whoever's in control leaving lets control go: nobody's in
  control until someone asks or takes it. A connection that drops keeps
  control for 15 seconds, so a moment's network trouble doesn't hand it on.
  Someone removed sees "You were removed from Desk." with **Reconnect**,
  which joins again watching; they aren't let back by themselves.
- **A slow link** only slows you: a watcher whose network can't keep up
  skips pictures and starts again from the next whole one it has room for,
  and the others carry on at full speed (on the test rig, a watcher held to
  300 kbit/s got about 1 frame a second while the others held 30). The
  picture's quality follows whoever's in control; with nobody in control it
  follows the slowest watcher, never below 1 Mbit/s. It's H.265 only when
  everyone on can take it.
- **The person at the computer always wins:** when they use their own mouse
  or keyboard while someone's in control from afar, the remote input pauses
  for a moment and everyone is told ("Alex at the computer moved the
  mouse"). On Windows and X11; on Wayland the computer can't tell their mouse
  from Periscope's (see
  [Troubleshooting](troubleshooting.md#together-several-people-on-one-computer)).

A computer whose agent is older than this takes one person at a time, as
before: In Use offers **Connect Anyway**, which ends the other session. A
phone or browser being helped also has one helper at a time (see
[Help Someone](server.md#help-someone)).

## Virtual display

On KDE Plasma 6, and on Windows computers with the Virtual Display Driver
(installed from the computer's page, see [Drivers on Windows](agent.md#drivers-on-windows)),
**Monitors > Virtual Display** has the computer add a
display the size and shape of your screen, at its refresh rate, and shows
it alone: a phone gets a wide desktop that fills it, rather than a monitor
squeezed to fit, and a game plays at your screen's own resolution.

It's a display beside the computer's own: new windows open where the
pointer is, and the desktop's panels stay on its monitors. In **Game
Mode** (below), while you're looking at it, it's the **primary display**
too, so games and Steam open on it; the monitor that was primary is again
when you look elsewhere or disconnect. It's made at your screen's full
resolution, at the scale your own apps use (never smaller
than a 1280x720 desktop). Turn your phone and the display turns with it,
its windows staying put.

On Windows it sits to the right of the computer's monitors, which keep their
layout, at 100% scale; turning your phone makes it again at the new shape.

It stays while you're connected, even when you look at another monitor,
and goes as soon as you disconnect (Disconnect, or closing the tab); its
windows move back to the computer's monitors. If the connection drops
instead (Wi-Fi to mobile data), it's kept for a minute, so you come back to
it as you left it.

It's for games, for a computer with no monitor attached, and for working on
a screen the person at the computer isn't looking at. For everyday use, the
computer's own monitors are all you need.

## Games

- **Capture Mouse** (More, with a mouse) keeps the pointer inside the
  picture and sends its movement as a real mouse does, for games that turn
  the view with it. The pointer is drawn where the computer has it, and
  hidden when a game hides it. **Esc**, or **Release Mouse** in More, lets it go. In full screen, shortcuts such as
  Alt+Tab go to the computer too.
- **A pen** (a tablet's stylus, a pen computer's pen) is a pen at the
  computer, with its pressure, tilt, eraser and barrel button, for drawing
  programs, as in the app; **Pen Pressure** in More turns it off. See
  [Pens and drawing tablets](input.md#pens-and-drawing-tablets).
- **Game controllers** plugged into your device (USB or Bluetooth) play as
  Xbox controllers plugged into the computer: press a button on one and
  it's there, for games, Steam and the desktop. The viewer says so, or why
  not (on Windows, until Controller Support is installed), as the app does.
- **Game Mode** (More) puts smooth motion first: on a slow network the
  picture gets smaller rather than choppier (never under 30 frames a
  second), each frame is sent and shown with the least delay, and a
  [virtual display](#virtual-display) you're looking at becomes the
  primary display, where games open. It's remembered for each computer.
  Leave it off for desktop work, where sharp text matters more.
- **Frame Pacing** (More) is how long a frame may wait before it's shown to
  even out a bumpy network: **Lowest Latency** (the default) shows each
  frame the moment it arrives, **Balanced** keeps a couple of frames of
  cushion, and **Smoothest** keeps more, for a poor connection where
  stutter is worse than delay. Game Mode always means the least delay.
  It's remembered in this browser.

## Files

- **Browse Files** opens the computer's folders beside the picture:
  download, upload, new folder, rename and delete. As in the app and the web
  console, the path along the top opens any folder on the way, and the list
  sorts by **Name**, **Size** or **Modified** (its column headers, or **Sort**
  when the panel is narrow); a folder that won't open says why, with **Try
  Again**.
- **Send Files** sends files to the computer's Downloads folder, or to the
  folder chosen with **Send Files Here by Default** (the Files panel's
  **⋮** menu, in the folder you want).
- **Drop files on the picture** and they're pasted where you drop them: in
  the folder window under the pointer, or on the desktop. Folders work too.
  Dropped on the open Files panel, they go into the folder it shows.
- **The ⋮ menu** also chooses whether sending and saving go straight to
  Downloads or ask for a folder each time. Choosing a folder when saving
  needs a browser that can write to one (Chrome, Edge); others save to
  their downloads.
- **Big downloads** are written to disk as they arrive, not held in the
  tab's memory. A file over 200 MB asks where to save it in Chrome and Edge
  and goes straight there; otherwise it's kept in the browser's own storage
  until it's whole, then handed to your downloads. Where the browser offers
  neither (a page on a plain `http://` address, some older browsers), a
  file over 200 MB asks first (**Large Download**), since it has to fit in
  memory. A disk slower than the connection holds the computer back rather
  than piling the file up in memory, and a write that fails (the disk or
  the browser's storage full) ends the download at once, saying why. Each
  viewer tab keeps what it stores to itself: another tab of the viewer never
  clears a file one is still saving, and what a closed tab left is cleared
  by the next one opened.
- **A file that's already there** is never replaced without asking: see
  [Sending a file that's already there](files.md#sending-a-file-thats-already-there).
- **Transfers** lists each file on its way with how far it's come, and
  **Cancel** stops one; nothing half-written is left on either side (a file
  that fails part way is removed from the computer, and one being saved
  into a folder you chose is removed there too, in Chrome and Edge). One the
  person at the computer stopped says **Stopped** ("They stopped this
  transfer.").

## Remote Printing

What a program on the computer prints to the printer named **Periscope**
comes to the browser as a PDF while you're in control, on a card that says
so ("Desk printed Report.pdf", with its pages, size and how many more wait
behind it). **Save** keeps it as a file, and **Print** opens it in the
browser's own PDF viewer in a new tab, which prints it to your printers.
**Remote Printing** in **More** (on to start, kept in this browser) turns it
off for your sessions from this browser, or is grayed with why the computer
can't (its agent's setting, the printer not set up, an older agent). The
card keeps at most 10 printouts (and 256 MB) and says so past that. How the
printer is set up at the computer, and who gets printouts, is in
[Remote Printing](agent.md#remote-printing).

## Port Forwarding

A browser can't open a port on the device it runs on, so **Port
Forwarding** shows in **More** grayed out: "Port Forwarding is in the
Periscope app: a browser can't open a port on this device." Use the app's
**More > Port Forwarding** (see [Port Forwarding](agent.md#port-forwarding)).

## Clipboard

The clipboard needs the page to be on **HTTPS** (your server's address is),
as browsers allow clipboard access only there.

- **Copied on the computer:** text and pictures land on your clipboard.
  Files copied there show a card with **Save**. Where the browser doesn't
  let the page write to the clipboard by itself, **Copy the Computer's
  Clipboard** (More) does it with a click.
- **Copied here:** press **Ctrl+V** (or Cmd+V) in the viewer, and what you
  copied (text, a picture, or files where the browser passes them on) goes
  to the computer and is pasted there.
  More than 200 KB of text is too much to send, and the viewer says so. On
  a Mac the paste is **Cmd+V** (pressed on the computer as Ctrl+V, unless
  it's a Mac too); Ctrl+V there goes to the computer as the keys it is.
- **Share Clipboard** (the web console's Settings > Remote Desktop, on
  unless you turn it off) is this browser's choice for all of the above:
  off, nothing is read from or written to your clipboard by itself, and
  **Copy the Computer's Clipboard** and **Type Clipboard Text** in More
  still work.

## Recording

**Record Session** in the More menu saves what you see and hear to a WebM
file on your own computer when you stop it (nothing is sent anywhere), with a
red **REC** timer below the toolbar at the left while it runs. The computer shows a notice that the session
is being recorded, and another when it stops, so whoever is there knows. It's
one recording for the whole session, however often the connection is made
again (a network change), saved as one file. Disconnecting, or the session
ending, stops it and saves it, as in the app and the web console. It's written to the page's own
storage on disk as it goes where the browser allows (Chrome, Edge and
Firefox), not held in the tab, and stops and saves before that storage runs
out. Closing the tab while recording asks first; if it closes anyway, what
was recorded is offered the next time the viewer opens. WebM files from a
browser don't show their length in some players until they are played or
converted.

That's your own copy. A computer whose server records sessions (**Server >
Features > Record Sessions**) shows a red **Recorded** badge in the same
corner, and a notice once: "This session is recorded, and the recording is
kept on the Periscope Server." That recording is the server's, not this
browser's; see [Recordings](server.md#recordings).

## Video Codec

**Video** in the More menu picks the codec: **Automatic**, **H.264** or
**H.265**. H.265 sends the same picture in less bandwidth (or a sharper one
in the same), and Automatic uses it where both sides can: the computer's
graphics card encodes H.265 (on Linux, AMD or Intel; on Windows, NVIDIA's, AMD's
or Media Foundation's hardware encoder), and the browser
decodes it in hardware (Chrome and Edge do; Firefox has no H.265 in WebRTC).
If H.265 arrives but doesn't show, the viewer says so and goes back to H.264
by itself. The stats line shows which codec is in use, and whether the
browser decodes it in hardware or software where it knows ("H.265,
hardware").

**Settings > Remote Desktop** in the web console keeps the codec, Show
Performance, Follow Remote Cursor, Follow Remote Window Focus, Choose Where
to Send, Choose Where to Save, Confirm Before
Disconnecting, Share Clipboard (and on a touch screen Touch Mode, Pointer Speed, Magnifier,
Natural Scrolling and Special Keys, in the app's order) for this browser, used by every
session from it (this viewer and the web console's own RDP, VNC and
terminal sessions), as the app's settings are for that device. With Confirm
Before Disconnecting on, Disconnect asks first, and so does closing the tab
on a live session (the browser's own question).

## Sound

Sound plays from the start, but browsers hold back sound until you touch
or click the page: your first tap or key turns it on. **Mute** is in
**More**.

## When the network changes

Switching from Wi-Fi to mobile data (or back) doesn't end the session. A
new connection is made beside the old one and takes over as soon as its
picture arrives, keeping the page, sound, zoom and monitor as they were.
When a connection drops outright, the last picture stays on screen, grayed,
under a note counting down to the next try ("Connection lost. Reconnecting
in 4 s"), with **Cancel** and **Reconnect Now**, for up to a minute and a
half. The app and the web console's remote desktop and terminal say it the
same way, counting their three tries.
Each tab is its own session to the computer, so only the same tab is let
straight back in after a drop. Opening a computer that someone else is
using, or that's open in another tab of this browser, offers **Join** (see
[Together](#together)). On a computer whose agent is older than 1.0.0-dev20,
another tab asks "Desk Is Open in Another Tab" with **Use This Tab**,
someone else's session says "Alex is connected to Desk. Connecting here
ends their session." with **Connect Anyway**, and if another device or tab
takes the computer
over, this tab says so and stays off, with **Connect Here** to take it back
when you choose. There, a share link's guest, or someone the computer is
shared with to watch only, can't take over from someone who may do more
there: they're told it's in use, and connected once that person leaves.
