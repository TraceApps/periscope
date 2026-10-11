# Changelog

## [Unreleased]

### Added

- **Server Overview** (the web console's Server and the app's; admins): the version, people and computers online, then a line for each thing worth checking (backups, agents behind, admins without two-step, alerts with nowhere to go, email, the public address, when the relay last carried a connection, the password policy, agent downloads and disk space), what needs you first, each opening where it's fixed. It replaces General's About card.
- **About and Support in the web console** (Settings, for everyone, as in the app): the server's version, **Open Source Licenses** (everything the server ships, the agent and the web page included, searchable by name), and Support with Ko-fi and GitHub Sponsors.
- **The web console installs as an app:** from the browser's menu (Install, or Add to Home Screen), it opens in a window of its own with Periscope's icon, and the title bar follows your theme. On a phone or tablet, a session opens in that window, with Back to Computers when it ends. When the server can't be reached it says so, with Try Again, instead of the browser's error page. It only keeps the page's own files; your computers and sessions always come from the server.

### Changed

- **About This Computer in groups, the same in the app and the web console:** Software, Hardware, Storage, Network and Streaming, where it was one long list. Drives are listed by letter with the system one tagged, and a bar turns brass only when it's nearly full. Windows shows its Build rather than a Kernel, Signed In shows the person at the computer (or No One) rather than the service's own account, Public Address replaces Connects From when it is one, and sizes count in 1024s on both sides, as Windows does (the web said 17.1 GB for 16 GB of memory). **Video Encoder** replaces Picture and says what sessions really used: "H.264 and H.265 on the graphics card (NVIDIA NVENC)", or "in software" (from agents updated with this release).
- **A new look, the same in the app, the web console and the browser viewer:** quiet graphite around the screens you came to see, and brass for everything you act on (buttons, selection, focus, links). Online, asleep and offline are told apart by light and shape as well as color: a disc, a crescent and a hollow ring, with a ring around the disc while someone's connected and a dotted ring while checking. Waking is moonlight, turning green when the computer's up; something that needs you (an update, a warning) is brass. The light theme now reads as well as the dark: every pairing passes WCAG contrast. One file of design tokens feeds all three, so they can't drift apart.
- **Type you can read aloud:** Atkinson Hyperlegible, drawn so I, l and 1, or O and 0, can't be mistaken, for help codes, setup codes and addresses read to someone. Nothing is smaller than 12 points, and labels are no longer in capitals. The terminal keeps a narrow coding typeface, now the same in the web console as in the app.
- **The browser viewer follows your look:** light or dark, pure black and your accent, as the web console has them, instead of its own dark colors.
- **Accent colors:** Brass (Periscope's own), Copper, Orchid, Azure, Indigo and Graphite, each well away from the status colors, so a dot never looks like a button. Any color you pick yourself is toned just enough that its text and the labels on its buttons pass contrast in both themes.
- **Lists simply appear,** without each card rising in turn.
- **One way around, the same in the app and the web console:** the sidebar has Computers, Sessions and Files, and for admins Activity, People, Deploy and Server. Your name at its foot opens Account, Settings, Keyboard Shortcuts and Sign Out. On a phone, Computers, Sessions and Files are tabs, and a fourth, You, lists the rest, each with a way back to it (the app's Bottom Bar setting is gone: the tabs are how you get around). The web console gains a Files page, as the app has, and its Settings page, which was the server's, is now called Server; how the page looks in your browser moved from Account to Settings. In the app, signing in to a server and your account moved out of Settings, and the server's pages are in the sidebar instead of under Manage Server.
- **One Computers list, the same in the app and the web console:** computers with the agent and saved hosts side by side in your groups, help sessions first and what's shared with you last, where the app had the server's computers in a section of their own and the web console its saved hosts in a separate list below. On the web, each has the same card: its last picture (dimmed while asleep, its system's mark while off), status, kind, address and tags; click it to connect (asleep, it's woken first), and its menu has the rest. One filter bar on both sides: search (with `tag:`, `status:` and the rest, in the app too), Status (All, Online, In Use, Asleep, Offline), Kind, Tags, Sort and View (Grid, List or Compact). One **Add** offers Add Computer, Add Host and Import Hosts (and Find on This Network in the app), Help Someone sits beside it, and the summary counts everything. Pick computers to Wake, Move, Tag, Update or Remove together from the list itself, in the app as on the web; the app's separate Computers page is gone. A group's Rename renames it for its computers and saved hosts alike.
- **One Share sheet for a computer, a saved host or a group,** the same in the app and the web console: Everyone on This Server first where it applies, a search once there are more than six people, each person with their initial, and for a computer what each may do summed up in plain words (no longer in the online green). A saved host is shared from its menu on the web too, where it was buried in Edit.
- **One host editor:** the web console's has the app's protocol tiles and its sections in the same order (Protocol, Connection, Display, Network, Group and Tags, Notes), with the same words; the app's Agent tile is gone from new hosts (Add Computer installs the agent), and labels stay above their fields in the app, as on the web. Disclosures in the web console turn a caret instead of showing the browser's triangle.
- **Help Someone in the app reads out a code, as the web console does:** nine digits in threes and the page to type them at, the link and the command for someone who'd rather paste, and how far they've got (opened the page, then ready), where the app only made a link to send. The same words on both sides.
- **One computer page, the same in the app and the web console:** its name and how it's doing ("Asleep, last seen 16 min ago"), then Connect (Wake and Connect when it's asleep), Files and Share; About This Computer as a fact sheet; its settings as one list; its agent, access and history; and Remove apart at the end. The app's page gains Connect and Files, and the web's loses its grid of boxes, the latest picture, and Remove between Share and Wake.
- **One Sessions page, the same in the app and the web console:** Yours first (in the app, what's open on that device, to switch to or disconnect; in the web console, the computers open in the browser's other tabs, with Disconnect), then Everyone for an admin, or who is On Your Computers for anyone else, with End Session. In the app it's the first of the session tabs, where Sessions used to be your tabs alone and the server's list was a page further in.
- **One empty Computers screen, the same in the app and the web console:** Periscope's mark, Nothing Here Yet, and Add's choices laid out to pick from, where the app had a page of selling points and four buttons and the web console two empty boxes. Add in the header steps aside while they show.
- **The waking dialog says what a wake went through in words,** in the app and the web console: "Sent through Garage Pi, Studio PC and Media Server." The addresses a wake from this device went to, and a router's interfaces, are in Details instead of a line of addresses under the wait.
- **Find Hosts says what you've saved already:** "Saved as Office Desktop", with its system's mark where it's known, and the count of what's been found while it's still looking.
- **One connecting page, and one for when it can't connect or ends, in the app, the web console and the browser viewer:** the computer's last picture as the hero, with what it runs on its corner, and one line saying how far it's got, where the app had a row of steps, the browser viewer a note in a black page, and the web console a spinner. Couldn't Connect and Disconnected say why, then offer the way back on the left, Try Again or Reconnect, and Wake and Connect last when it's asleep (now in the browser viewer and the web terminal too); on a phone they stack, with that on top. The toolbar, special keys and stats are out of the way on both pages. The browser viewer's words use straight apostrophes, as everywhere else.
- **Reconnecting says the same everywhere:** "Connection lost. Reconnecting in 4 s (2 of 3)", counting down, with Cancel and Reconnect Now, over the picture as it was, grayed, in the app, the web console's remote desktop and terminal, and the browser viewer (which tries for a minute and a half, so it has no count). The web console waits 2, 4, then 8 seconds between tries, as the app does.
- **Trusting a host asks the same way in the app and the web console:** Trust This Host? with Cancel and Trust and Connect the first time; Host Key Changed (or Certificate Changed) with the key trusted before beside the one now, Disconnect as the main button and Trust New Key in red. The web console's changed key used to look much like a new one, with the same teal button. SSH fingerprints are in groups of four on both sides, to compare by eye; certificates stay in colon pairs, as openssl prints them.
- **Session bars fit a phone:** the computer's name, the connection, one button for the moment (View Only, unread chat, or the microphone), Special Keys and More, which takes Touch Mode, Fit, the keyboard, Full Screen and Monitors, the same in the app, the web console and the browser viewer, where the viewer's seven icons cut the name to "St…". The toolbar's tab is a thumb's height to hit (it was 12 pixels), shows the connection as bars rather than only a color in the browser viewer, and the bar folds away after 3 seconds everywhere. The web console's remote desktop no longer shows a Round Trip it never has.
- **A share link's guest sees whose computer it is:** "Shared by Alex · 30 min left" under the name, with Leave, and none of the controls a watcher can't use (Touch Mode, Special Keys). A link that has run out opens a page saying so, instead of bare text.
- **Recording says so in words:** a red dot and "Recording 0:05", instead of "● REC" in capitals; the viewer's menu says Stop Recording without the time.
- **The browser viewer's Performance is the app's card:** frames a second with its trace, then the numbers in pairs, each with a dot and its name in words, where it was a line of lowercase figures; it no longer says "Looks good." while the picture waits in the buffer.
- **Special Keys say Win, Cmd or Super, by what the computer runs,** the same in the app, the web console and the browser viewer (which said Meta), with the arrows as icons; the app's key caps use the interface's typeface.
- **The web terminal on a phone is the terminal:** no console header or bottom tabs, one bar with back, the sessions and +, text size, colors and Clear behind Aa, Copy and Paste on the key row (arrows as icons), and the terminal sized to the room above the keyboard, where it had about 40% of the screen.
- **Files in the web console have a row menu** with Rename and Delete, as the app's, instead of both buttons on every row.
- **The same words for the same settings in the app and the web console:** Password Sign-In is one switch that's on when passwords work (the web console's was "Turn Off Password Sign-In", the other way round); the three backups have three names, a **Backup File** on a device, **Synced Connections** for your account (Sync to the Server, Sync Now) and **Server Backups** for the server; **Wake Routers** in a **Wake** section; and the password policy, computer pictures, web terminal, alerts address (ntfy, Gotify or Apprise Server, or Webhook) and server name say the same on both sides, from one list of words. Deploy keys count computers added, not uses.
- **Activity in the app reads like the web console's:** grouped by day, the same thing in a row folded into one line with a count and its time span, the time of day on each line rather than a full date, a line saying it keeps 90 days, and Nothing Here Yet or Nothing Matches when it's empty. People, invites and deploy keys in the app say "Last active 51 min ago" and "works until Friday at 7:34 PM", where they showed full dates, and a deploy key shows how its computers are reached (Ask Every Time or Connect Right Away), as on the web.
- **Each person has a page, in the app and the web console:** their role, two-step verification, when they were last active and joined, their own computers, their recent activity, and what an admin can do for them as labeled buttons, with Remove apart at the end. The lists are just people, with a role pill, where the web console had a role menu that changed someone's role as soon as it was touched, and the app hid everything in a sheet. Making someone an admin asks first; stepping down applies at once, with Undo. The server's Activity can be asked for one person's.
- **Server settings in the app have the web console's sections:** General, Sign-In, Notifications, Features, Connection, Server Backups and Diagnostics, each a page, where the app had one long page. Where the server keeps its files moved from General to Diagnostics on both sides, and the web console's switches are on the right everywhere, as the app's.
- **Smaller admin fixes:** the Server Backups schedule applies as soon as it's picked (the time and how many to keep save with a Save that shows once they change), and typing in them is no longer put back by the page refreshing; a page an older server doesn't have says so ("needs a newer Periscope Server. Update the server, then Try Again") instead of "Not found"; the app says plainly when its connection engine didn't load, with Copy Details; the app's Appearance says what follows your account; deploy key actions are labeled buttons; Copy is the main button on the server log, on both sides; removing a sign-in method in the app is a plain button.
- **Setting up a new server is a link:** its log prints a link to open for each of its addresses (under Docker, the public address and one for the machine running it), with the setup code in it and a QR code of the first, where it printed only the code. A link from an earlier start shows the code field again, to type the new one. The setup page fills the code in from the link, and Restore from a Backup is a quiet link under the form. Setting up, accepting an invite and choosing a new password ask for the password once (it can be shown, and on the web the strength meter says how good it is), and the app's sign-in takes the server's setup link pasted in, code and all.
- **A new server starts by adding this computer:** the first page an admin sees is Add This Computer, with the command for the computer it's open on ready to copy, a line that waits for it to check in, and Connect the moment it does, where it was an empty list and a dialog that asked for a group and how it's reached before showing any command. Add Computer's dialog ends with Connect too, and the install link's page says It's In once the computer has joined. A link kept for a reload is checked with the server first, and the page steps aside as soon as a saved host or another computer is added.
- **The app starts with a welcome:** on a first launch, Sign In to Your Server (its address, or a new server's setup link) or Use Without a Server, where it opened on an empty list with signing in three levels down.
- **Two-step sign-in sends the code itself:** on the web and in the app, the sixth digit signs in without a press of Verify, and a code pasted as "123 456" is taken as is. On the web, Back sits quietly under the card instead of beside Use a Recovery Code.
- **New app icons, in the new colors:** the launcher on Android, the Linux and Windows apps, the web console's install icons and favicon, and the Windows agent are Periscope's mark in brass on graphite, where they were teal on a blue tile; Android's themed icon follows. The agent's tray icon is the mark with the same dots (green connected, brass asking, red recording, faded offline): in the panel's own color on KDE, light or dark to match the taskbar on Windows, brass elsewhere. The agent's Linux notifications show the mark in brass, where they named a theme icon most desktops don't have. Android's launcher shortcuts, widget and Quick Settings tile use the app's own icons, and the widget, splash, web app frame, offline page, emails and the Periscope terminal theme moved to the new colors.
- **One icon per meaning, the same everywhere:** every icon in the app, the web console and the browser viewer now stands for exactly one thing, with the same picture on every side. An agent computer shows Periscope's own mark and a VNC host a monitor with a play button, where both were one screen-cast icon; RDP is a desktop tower on both sides, apart from Computers' monitor; Connect is one plug everywhere (it was a play button, a monitor, a terminal or an arrow depending on the screen) and Disconnect its unplugged pair; Deploy is a rocket, Shut Down the power symbol and the Power menu a charging plug, View Only a pair of glasses, the key bar's arrow keys solid arrows, and Find on This Network binoculars. 170 of 284 meanings changed picture; the full table is design/icon-meanings.json, and a test keeps new icons to it.
- **Connect grows the picture into the session:** in the app, a session opens out of the card's picture rather than the whole card; in the web console, a saved host's card grows into its desktop or terminal, and on an installed phone the computer viewer opens out of it too. A computer that wakes, or joins while the list is open, lights its picture once with a ring of green. Reduced motion turns all of it off.
- **The app shows how strong a new password is,** as the web console does: setting up a server, accepting an invite, a reset link and Change Password show the meter, what would make the password better, and, on a server that asks for Strong, hold the button until it is. The server judges it (a new `POST /api/password-strength`), the same way it judges its policy, so the meter and the server can't disagree.
- **A command bar, Ctrl+K, in the app and the web console (also / there):** type a computer's name, address or tag and Enter connects; a word first does something else ("wake kitchen", "files media", "page garage", "share studio"). With nothing typed it lists what you used last (computers too, from any app or browser, from the server's activity log) and every place to go to; an address offers Quick Connect (on the web, Add Host). Ctrl+K was the search; that's Ctrl+F now.
- **The app's cards match the web console's:** the preview is the card, lit when the computer is on, dimmed asleep and down to its system's logo when it's off or previews are off (where a grid pattern stood in), with the status in words and the address under it rather than a pill over the picture, and Wake in place of the address when it's asleep. List rows are the web's too: a hairline between them instead of a box around each, and the status in words. "In Use by" someone reads the same everywhere.
- **One set of icons everywhere:** Phosphor, the same glyph for each thing in the app, the web console and the browser viewer, where the app had Material icons and the web console a set of its own. Inside the app, Periscope's mark is the line mark in your accent, as on the web.

### Fixed

- **A computer that sleeps or drops off the network shows offline within a minute,** in the web console and the app. The server waited for a message to it to fail, which a sleeping computer never makes happen (and a tunnel in between, such as Cloudflare Tunnel, never lets happen), so it could show online for many minutes, then asleep. Now one that hasn't answered for 45 seconds is offline, with Last Seen when it was last heard from. A help session now waits 10 minutes for its computer to come back (a lid closed for a moment), where it waited 2.
- **The web console's Activity page no longer breaks on today's events:** grouping by day named its time "t", which hid the page's words, so any event from today or yesterday stopped the page from showing.
- **Sharing a computer in the web console keeps your choices:** its page refreshing behind the Share dialog every few seconds put back who had it, undoing what you'd just picked.
- **A server's computer that's off but can be woken shows as Asleep,** in the app and the web console, with Wake beside it, where it showed Offline (the web console's Asleep was never reached). Search finds them with `status:asleep`.
- **The web console wakes a computer wired to another network:** a computer on Wi-Fi beside the server but wired elsewhere was taken to be on the server's network, so the server broadcast where it couldn't hear and stopped there, without trying a Wake Router. It now wakes through the Wake Through of the same machine saved as a host, as the app does; goes by the network of its wired address, whatever order it reported them in; and when nothing reaches that network, tries a Wake Router, then that network's broadcast address and the computer's own address.
- **A computer shows online again as soon as it wakes:** its agent didn't notice that its connection to the server had died while it slept, so the server showed it offline for up to 10 minutes. The agent now reconnects when it wakes, and whenever nothing has come from the server for over a minute.
- **Online and Offline on the web console's Computers page cover saved hosts too:** picking Online still listed saved hosts that didn't answer. A host still being checked shows until its answer comes.
- **Activity in the app names every change:** turning computer pictures on or off showed as "Jay: pictures_on". The server keeps a list of everything it records, and a test fails if either side has no words for one, or if the two sides' Activity filters differ; the app's People filter now includes computer pictures, as the web's did.
- **A run of the same thing within the same minute shows one time** in the web console's Activity, instead of "8:22 PM to 8:22 PM".
- **Settings search only finds what's there:** it listed App Lock's settings on devices whose Security page doesn't have them, and its fingerprint setting where there's no fingerprint or face to unlock with.
- **An older server says so:** the app said "The server answered 404." on a page the server doesn't have yet; it now says to update Periscope Server.
- **A system's version is shown once:** "Ubuntu 24.04.3 LTS 24.04" in the browser viewer's Session Info and on the computer's page in the app and the web console.
- **Making someone an admin asks first,** in the app and the web console, where the web's role menu changed it as soon as it was picked.
- **Connect Through's hint fits the choice:** with Direct chosen, it explained how an SSH host resolves addresses.
- **The web console fits a phone:** invite links' Copy and Cancel, the email field's Save and the host editor's Username ran past their edges; the bar for selected computers covered the tab bar; and Settings' tabs past the screen's edge had nothing to show they were there.

### Security

- **A device can't pass itself off as another:** a computer knew a device by the certificate its offer named, read loosely, while the encryption checked whichever certificate the connection's own reader took. An offer could name a paired device's certificate in a way only the first read, and connect with its own: anyone on the network who knew a paired device's fingerprint could get in unattended. Offers and answers are now read strictly (every certificate line well-formed and the same) and held to the certificate the encryption will check, on the computer and in the app alike.
- **An ask-first share link always asks:** a browser that had just watched through one link (or another way) was let straight back in through an ask-first link, with that link's rights, without anyone at the computer allowing it. Coming straight back after a dropped connection is now only for the same device, the same way, with what it was let do before (a viewer let in to watch only stays so), and only if it was allowed at the computer when that way asks. Leaving, End Session, another device taking over, a new password or a removed paired device all mean the door again.
- **Allow for 10 Minutes is for that device:** it was kept by the name the viewer goes by, so others with the same name (anyone holding the same share link) were let in too. It's now kept for that device, come that way.
- **Ask Every Time asks for passwords and one-time codes too:** they let a device in without anyone at the computer, though Ask Every Time is meant to ask for every connection.
- **End Session holds when nobody is watching at that moment:** sent between a dropped connection and its reconnect, it waited and ended the next viewer instead, and the reconnect got straight back in.

## [1.0.0-dev10] - 2026-10-04

### Added

- **The tray icon says what's going on:** a dot at its bottom right, green while someone's connected, red while they're recording, amber while someone's asking to connect, and the icon faded when the agent can't reach its server; pointing at it says the same in words. Windows 11 keeps it on the taskbar rather than under the arrow, unless you hide it.
- **Connection Notices:** whoever's at the computer gets a notification when someone connects and when they leave (on by default; a dropped connection that comes straight back isn't announced twice). Turned off on the computer's page (app and web console) or the agent's settings page; it shows in Activity.
- **Virtual displays on Windows:** an admin installs **Virtual Display** from a Windows computer's page (app and web console), and **Monitors > Virtual Display** in a session then adds a display the size of your screen, beside the computer's own (which keep their layout), and the primary display in Game Mode while you look at it. A computer with no monitor plugged in gets one, so there's a desktop to show. It uses the Virtual Display Driver (MIT licensed, signed), needs the service, and shows in Activity.
- **Driver updates are watched:** the drivers the Windows agent installs (ViGEmBus for controllers, the Virtual Display Driver) are each pinned to a release and checked for newer ones every week, and the computer's page offers Update when one's out.
- **Upgrade to Full Access:** a Windows computer whose agent runs for one person can become the service from its page (admins, app and web console) or from the agent's settings page at the computer, once someone there approves Windows' prompt. It keeps its identity, its place on the server and its paired devices, so it stays the same computer, with no second entry and nothing to pair again. The same goes for `periscope-agent install-service` from a terminal, on Windows and Linux.
- **Runs As** on a computer's page and the agent's settings page: **Service** (from startup, at the sign-in and lock screens and admin prompts) or **This Person** (limited). Upgrading shows in Activity.
- **The sign-in screen is said, not frozen:** when the sign-in screen, lock screen or an admin prompt comes up on a computer whose agent runs for one person (so it can't show them), the app and the browser viewer say so over the picture.

### Changed

- **Windows says "Periscope Agent":** its notifications, Task Manager, Explorer and firewall prompts name the agent and show its icon, instead of "periscope-agent.exe".
- **A still screen turns sharp:** once the picture stops changing after motion (scrolling, a dragged window), the agent sends it a few more times, and each one fixes up what was blurred while it moved (text after scrolling, a window after dragging), instead of leaving it soft until the next change. A picture held back by a bad moment on the network now climbs back by itself on a still screen too, more slowly than on a busy one.
- **Frames stay on the graphics card (NVIDIA on Windows):** the screen goes straight from the card to its encoder, instead of to memory, converted there and back again. Other cards go through memory as before, and it switches back by itself if anything fails; a `no-gpu-path` file in the agent's settings folder turns it off.
- **A lost packet no longer holds up the pointer:** pointer moves go on a channel of their own, unordered and never resent, from the browser viewer and the app alike, so on Wi-Fi or a phone network a lost one is simply replaced by the next instead of stalling everything behind it. Clicks and keys stay in order, each with the pointer where it was. Older agents get moves as before.
- **The pointer keeps up with your hand:** pointer moves that pile up while the computer's desktop is still taking the last one are folded into the newest (and a captured mouse's movements added up), so the pointer doesn't trail behind on a busy desktop.
- **Less work while nobody's watching:** the computer's sound is only encoded while a viewer is listening. Measured on Linux, the idle agent went from about 1.6% to 0.5% of a processor core.
- **Add a Computer asks the platform, then who it's for:** Windows or Linux (the one you're on to start with), then **Whole Computer** (the service: from startup, at the sign-in and lock screens) or **Just Me** (only while you're signed in), each with what it means and one command to copy. The same on the install link's page and deploy keys, in the web console and the app. New install scripts for Windows' Just Me and Linux's Whole Computer.
- **Windows installs the service by default:** the install command (Add a Computer, the install link's page, deploy keys) installs Periscope Agent for the whole computer, asking for an administrator's approval once, the way remote access tools install for the computers people reach. Without that approval it installs for the signed-in person, as before. Add a Computer on the web console and deploy keys show the Windows command beside the Linux one, as the app does, and the separate service command is gone. Linux still installs per person by default, until its service does everything the per-person agent does.

- **Logs come one per session, small enough to read whole:** a computer's agent keeps a log for each session (from a viewer's first try until 30 seconds after the last one leaves) and one for the time between sessions, each at most 256 KB (its start and newest lines kept when it fills), with the time on every line. A line repeated straight after itself is counted instead of written again, and the per-second network reports and buffer notices that filled most of a detailed log are left out. The newest 20 sessions are kept, 5 MB at most. **Get Logs** on the computer's page (web console and app) and the agent's settings page list them by session, with who, when, how long and how big, each to read, filter, copy or download. The app's Diagnostics does the same for its own log, now kept on the device so a session that ended with the app can still be copied, and the Server Log is kept to 256 KB too.

- **Pictures, sound and input go out the moment they're ready:** the agent used to look for a finished picture every half millisecond or so, which Windows stretched to as much as 15 ms. Now the encoder, the screen and the sound wake it the moment something's ready. The app does the same for what it receives, and for your taps, keys and controllers. While someone is connected to a Windows computer, the agent also asks Windows for its finest timer, keeps Windows from slowing it down to save power, and schedules the threads that carry the picture ahead of other work. With nothing to do it now loops about a quarter as often (measured on Linux: 1,300 times a second down to 350).
- **Install Controller Support is for admins**, as updating an agent is: it puts a driver on the whole computer.
- **Detailed logging times each picture:** each second, the agent's log gives how long a picture took from the screen to the encoder, through the encoder and onto the network, with the largest frame sent. The browser viewer and the app add how long they held a picture before decoding it.

### Fixed

- **A Windows computer running the service has its tray icon right away:** after installing or upgrading to the service (or an update), someone already signed in had no icon until they signed in again. The service starts it for them, and an icon from before an update hands over to the new one.
- **A browser on the same network as a Windows computer connects straight across, not through the server's relay:** Windows Firewall dropped what the browser sent before the agent had sent it anything, and a browser hides its own address from the computer. The service now lets viewers in through Windows Firewall (UDP on any network; its page over TCP on private and work networks only), and takes the rules away when it's uninstalled.
- **The Linux app no longer crashes when it's quit with a session open:** a picture arriving as it closed aborted it.
- **A Windows computer running the service can update more than once:** the second update failed with "can't move periscope-agent.exe aside: Access is denied", because the service's own process still ran the build the first update had set aside. That build is now moved out of the way and cleared once nothing runs it.
- **Pasting on a Windows computer pastes what you just copied:** in the browser viewer, Ctrl+V into programs that read the clipboard straight away (Windows Terminal) pasted the computer's old clipboard and a right click always did, and the app did the same within 2 seconds of copying. Ctrl+V and right clicks now send what you copied first. For right clicks the browser asks once to let the viewer read the clipboard.
- **No more stuck Windows key in the browser viewer:** a key whose release went to another window (the Meta key opening the desktop's launcher, a shortcut that took focus) stayed down on the computer, so every letter typed after it was a shortcut. The viewer now lets go of its keys when it loses focus, and lets go of any modifier the next key says isn't held. (The app already did.)
- **A connection a router cuts short says so:** when a computer is reached but a router on the way drops the rest (a one-way route between two networks, or a router's NAT acceleration), the app and the browser viewer say that, instead of "didn't answer".
- **The agent says why it can't show the lock or sign-in screen:** an agent installed for one person can't reach them (only the service can), and its log now says so instead of "Access is denied".
- **A Linux computer joined to a server stays on the server's agent:** opening the app put the agent it carries back in place whenever the two differed, undoing each update from the server (so the computer kept saying it needed one). The app now leaves an agent joined to a server alone, leaves the system service alone, and only puts its own in place when it's newer.
- **Removing a computer that runs the service, uninstalling it too, removes the service:** it used to remove a per-person install only, leaving the service running and unjoined.
- The agent's Get Log on Linux works for the system service too.
- A failure that repeats with every picture or every key (encoding, sending, input to a desktop that's gone) is logged every 10 seconds with a count, not each time.
- A wake-up signal inside the agent that couldn't be sent no longer leaves that connection waking late for good.
- **Installing controller support can't stay stuck:** an approval prompt nobody answers at the computer is given up on after 10 minutes (an answer that comes later is still reported), the computer's page takes an install it hears nothing about for 15 minutes as failed and offers Try Again, an install under way when the agent reconnects shows where it is, and the page says Installed when controllers work but Windows lists no version. The installer is checked again once saved and can't be changed until it has run.
- The app's computer page stops checking on an install or update while the app is in the background.
- The browser viewer no longer reloads the picture when the sound starts.
- **The web console's Agent Log stays put:** it fetched the log again every few seconds while open (back to the bottom each time, and an Activity entry each time).
- **The app's log viewer handles a large log:** filtering waits for a pause in typing and only the lines in view are drawn; Copy on a phone takes the newest part when the whole log is too big for the clipboard (and says so), and Copy and Share say when they fail.
- **Keep On set at the computer while the server couldn't be reached is kept** when the agent connects again, instead of the computer's page turning it off; a change made on the page while the computer was away still reaches it.
- **A recording in the app ends cleanly where the picture changes size or format** (a remote desktop resized, a fallback from H.265), instead of a frozen or broken file, and Video waits until a recording is saved. Closing the session while a recording is starting no longer leaves it running.
- Recording and log file names are made safe for any host or computer name.

### Security

- **The Windows service no longer shows a tray icon of its own:** its worker runs as SYSTEM, and that icon's menu opened the browser and windows as SYSTEM on the signed-in person's desktop. The person's own tray icon does all of it.

## [1.0.0-dev09] - 2026-10-04

### Added

- **Install Controller Support, when you choose:** a Windows computer's page, on the web console and in the app, shows its controller support driver (ViGEmBus) with Install Controller Support or Update Controller Support, and follows the install as it goes. Nothing installs on its own. A computer running Periscope as a service installs it quietly; otherwise Windows asks for an administrator's approval at that computer. Only its owner or an admin can start it, and it shows in Activity.
- **Logs can be copied, not only downloaded, and detailed logging can stay on:** a computer's agent log opens in a viewer with Filter, Copy and Download (Save in the app), on the web console and the app alike; Detailed Logging offers For an Hour or Keep On (until turned off, the log kept to its last 10 MB on Windows).
- **The app has the web console's session extras:** Record Session (MP4, saved on the device; the computer shows a notice), Frame Pacing and Video codec choice for Periscope computers, a live Send Microphone button in RDP, Copy the Computer's Clipboard, and in the terminal Smaller Text, Larger Text, Color Scheme, Copy, Paste and Clear.
- **Wake diagnostics, in the app and the web console:** the waking dialog has **Details**, showing what that wake did (the MAC and address it went to, the route and why, a router's interfaces and the command run there with its result, what the server answered, each resend, and how it ended). The server logs every wake as `wake:` lines, and admins can read its latest log lines in **Settings > Diagnostics > Server Log** on the web or **Manage Server > Server Settings > Server Log** in the app, with a filter, Wake Only, Copy, and Download (Save or Share in the app). The app's diagnostics log gets `WAKE` lines too.
- **Wake Through for agent computers** (the Computer page in the app, the computer's page in the web console): pick one of your SSH hosts, a router say, to send a computer's wake-up from inside its network, as saved hosts already can. Each person who can wake a computer picks their own, and the app and the web console share the choice. Leave it on Automatic for the usual order (an agent computer on its network, this server, or your Wake Routers).
- **Confirm Before Waking is shared with the web console** (Account > Wake Routers there, Settings > Wake in the app): with it on, both ask before any wake; with it off, both wake straight away.
- **Every wake shows the waking dialog, in the app and the web console:** Wake on a saved host or a computer, and the Computer page, show the beacon, how many wakes went out and for how long, then "{name} Is Awake" with Connect, or why it may not have arrived with Keep Trying. Closing it keeps watching and says when it's up. In the app, a computer from the server now wakes the same way as a host saved on the device, asking first when Confirm Before Waking is on and sending through your Wake Router when the server needs it.
- **A wake from the web console that nothing on the computer's network can send goes straight to its address**, as the app's does alongside its broadcast. It can cross from one network to another, and arrives where the router in front of the computer still knows it or its network card answers for it while asleep; if it doesn't come up, the wait says so and suggests a Wake Router on its network.
- **Wake Routers in the web console, one list with the app** (Account > Wake Routers): the routers set in the app's Settings > Wake are now kept with your account, so the app and the web console share them, with Add Router, Detect Networks, Edit Networks, Make Default and Remove on both. When no agent computer on a machine's network is online (or the server runs in Docker), the web wakes saved hosts and agent computers through the router serving that machine's network, asking for the router's sign-in (not saved), as the app does.
- **Export Hosts in the app** (Settings > Backup and Import): your hosts as a file, without passwords, keys, jump hosts or tunnels, in the same format as the web console's Export Hosts, and the app imports those files too. Import now treats a different username on the same address as a different host, as the web console does.
- **Saved hosts on the web are organized like the app's:** sort by Recently Used, Name, Online First or Order Added; tag chips and `tag:` searches filter hosts too; groups collapse, and can be renamed, ungrouped or shared from their menu; Duplicate; Files opens a host's files without a terminal; Edit Host shows its Trusted Key with Forget; Import reads .rdp, Remmina, ssh_config and Periscope JSON files and Export saves your hosts as JSON; and `/`, `n` and `?` are keyboard shortcuts.
- **Web desktops on a phone or tablet work like the app:** Show Keyboard (or a three-finger tap) brings up the device's keyboard and types into the computer in its own keyboard layout; tap to click, long press or two-finger tap to right-click, two fingers to scroll, pinch to zoom and pan, Fit or Actual Size, Trackpad mode with the computer's pointer, and the magnifier. 3840 × 2160 and Server's Own Size (VNC) are new desktop sizes, and a VNC desktop now really takes the size chosen.
- **Web terminal, closer to the app:** hosts that ask for a verification code or other questions at sign-in (keyboard-interactive, 2FA) can be opened, with the questions shown in the sign-in card; a dropped connection reconnects by itself up to three times, keeping the scrollback; Ctrl+Shift+F opens Find; password managers can fill the sign-in; and Choose Key File loads a private key from a file.
- **Waking on the web works as in the app:** saved hosts show whether they answer (online, asleep, offline), Wake keeps checking until the host is up and then offers Connect, and opening a sleeping host (or a session that couldn't reach one) offers Wake and Connect: the same beacon, wake count and clock as the app, resending every 15 seconds for up to two minutes, then connecting by itself when it answers.
- **Hosts shared with you, in the app too** (with web console hosts sync on): a Shared with You section lists hosts other people on the server shared with you, read only, with Save a Copy. Your own hosts get Share (Everyone on this server, or chosen people), the same as the web console, and the server switch for the web terminal is in the app's Server Settings.
- **Files, Power and several sessions in the web terminal:** a Files button browses the host over SFTP (open, download, upload, make folders, rename, delete), a Power button sleeps, restarts or shuts it down over the same connection (asking for the `sudo` password if needed), and the **+** opens more sessions as tabs, to the same host without signing in again or to another host. File actions and power changes are in Activity.
- **The look follows you between the app and the web console:** theme, accent, pure black, less motion and the terminal's color scheme, the newest choice winning (with Sync App Settings and the web console's hosts on). Text size and spacing stay per device.
- **Microphone in web RDP desktops:** an RDP host's Connection Options has Send Microphone (the same choice as the app's). When the computer asks for a microphone, the browser asks to use yours and sends it, with a toolbar button to mute it.
- **Trusted keys and certificates are shared between the app and the web console:** trusting an SSH host key or a certificate on one side trusts it on the other where it has none, so you aren't asked twice. Different ones are never swapped, and What Sync Changed says so.
- **The web terminal has the app's conveniences:** Find, text size, the app's seven color schemes, Copy, Paste, Clear, Full Screen, and on a touch screen a key row with sticky Ctrl and Alt, Esc, Tab, arrows, Home, End and paging.
- **Wake Through, on the web too:** a saved host can be woken through one of your SSH hosts (a router, say), the way the app does, and the choice is the same in both. Pressing Wake asks for that host's sign-in (not saved) and sends the wake-up from inside the computer's network, saying which interface it used. When the web can't wake a computer any other way, it now says exactly why: where the computer and the server are, and which of your agent computers are online and where.
- **Quick Connect** (web console, Add Host): opens a terminal or desktop to an address without saving it. The server keeps it for an hour, out of the lists and the app's hosts, then forgets it.
- **Server backups in the app** (Manage Server > Backups; admins): the same as the web console's, with the schedule, the kept list (download, restore, delete), Back Up Now, and Restore From File.
- **Generate A Strong Sync Passphrase, and see it again** (app: Settings > Account > Sync): a made-for-you 25-character passphrase with a note to keep it safe, and a Sync Passphrase screen to copy it, save it to a file, or read it out for another device.
- **Hosts sync field by field, and say what won** (app: Settings > Account > Sync > What Sync Changed): a name changed on one side and notes on the other both stay. Only the same field changed in both places is a clash, settled by the newer edit (the web console's when the times can't tell), with both values kept, the reason shown, and a button to take the other one back. The history also lists what came in, what went out, and hosts added or deleted. The web host list shows when a host was last edited and refreshes by itself.
- **A host looks and works the same in the app and the web console:** its MAC address, favorite, tags, notes, Remote Desktop Gateway, sound, shared files and view only now sync both ways along with the rest, and the system it runs shows as its logo on the web. The web list sorts favorite hosts first and shows tags and notes, and the host form has the same fields (MAC address, tags, notes, favorite).
- **Wake a saved host from the web console:** a host with a MAC address has a Wake button, sent through a computer on its network (or from the server if it's on it) and recorded in Activity.
- **Server backups** (web console: Settings > Backups; admins): a copy of everything the server keeps, made on a schedule (daily, weekly or monthly at a time you choose, keeping the last 1 to 99) or with Back Up Now, each one downloadable and deletable. **Restore** puts the server back to a kept backup or a file you bring (it checks the file, backs the server up first, then restarts), and a brand-new server's first-run page can **Restore From A Backup Instead** with the setup code. Recorded in Activity. `PERISCOPE_BACKUP_SCHEDULE`, `_TIME`, `_RETENTION` and `_PATH` set it from the environment.
- **Hosts in the web console, asked once, and a way to keep one off** (app): the first time a device is signed in to a server that has the web terminal on, it asks whether to show its SSH, VNC and RDP hosts in the web console (you can change it in Settings > Account > Sync), and a host's settings have **Keep Off the Web Console** for one only that device can reach or one you'd rather the server not list. The web Saved Hosts page now says the server has to be able to reach each address.
- **A home and a remote address for the server** (app: Settings > Periscope Server > Server Addresses): set the address you use at home and the one you use everywhere else, change either whenever you like, and the app uses Home when the server answers there and Remote when it doesn't, switching by itself as you come and go. A Home or Remote pill says which is in use, in Settings and on the server's heading in the host list. With one address, nothing changes.

### Changed

- **One version for all of Periscope:** the agent, the server and the web console now carry the release's version, the same as the app (1.0.0-dev09), instead of 0.1.0. Updates to an agent are still offered by its build, so a rebuild is offered too.
- **The app and the web console use the same words:** hosts are kept in Groups, Favorite replaces Star, Connect Once is Quick Connect, a saved host is deleted (after asking), and Reconnect, Shared Files, Play Sound, Send Microphone, Low Bandwidth, Tight Spacing and Special Keys read the same on both. The web console also asks before deleting a file or undoing a change, uses the app's Title Case labels, and its server messages are plainer.
- **More of the app's session screen in the web desktop viewer:** it signs in again by itself (three tries) when the connection drops, records the session to a WebM file with the computer's sound, goes Picture-in-Picture, and connects through a Remote Desktop Gateway. A host can also start view only, without sound or without a session folder. They're in the host's Connection Options.
- **A desktop host's display choices are the same in the app and the web console:** quality, keyboard layout, desktop size and the desktop effects set on the host in either place reach the other (the web's text size stays on the web). They go with Show My Hosts in the Web Console.
- **Display options for web desktops, as the app's host settings have them:** Quality, Desktop Size (follow the window or a fixed size that stays), Text Size on the computer, Keyboard Layout and the desktop effects (wallpaper, animations, visual styles, font smoothing), on the host (Edit) and on the connect form for one session. They live in a Display Options section.
- **The web RDP and VNC desktop matches the app's session screen:** a full-window viewer with the same floating toolbar the agent's browser viewer has (a tab at the top that folds the bar away), full screen that sends Alt+Tab and the Windows key to the computer, sound, a keys row for touch screens (sticky Ctrl, Alt, Shift and Win, arrows, Esc, Tab, F1 to F12, Ctrl+Alt+Del), touch as a trackpad (drag to move, tap to click, two fingers to right-click or scroll) or direct, View Only, Send My Clipboard and Copy the Computer's Clipboard, Session Files, Save Screenshot and Session Info with live numbers.
- **Authentication for RDP hosts on the web** (Automatic, TLS only, NLA), the same setting as the app's, saved on the host and kept the same between the app and the web console. KDE's remote desktop needs TLS only.
- **One search box on the Computers page** narrows the computers and the saved hosts together (words like `tag:` and `status:` still apply to computers).
- **Settings in the web console is a few short tabs** (General, Sign-In, Notifications, Features, Connection) instead of one long stack, in plainer words; a tab has its own address (`/settings#sign-in`).
- **Activity folds a run of the same event into one row** ("T signed in, 9 times", with the time span), unless it can be undone or has changes to show; Deploy's agent builds sit in even cards.
- **The web console reads like the app:** Devices is now **Computers** and holds the saved hosts below the computers (the separate Hosts page is gone; the old address goes to Computers), Sessions has a friendly empty state, the admin pages (People, Deploy, Activity, Settings) sit under an **Admin** heading in the sidebar, and the wording matches the app's (Add Computer, Saved Hosts). The Account page's note about turning on sync points at Settings > Account in the app.
- **A host saved on this device and the same computer on the server offer each other** (app): when a saved host is the same machine as one of the server's computers (matched by address, MAC or name), its sheet has **Connect Through** the server (when it's on, reachable from anywhere), and the server's computer has **Also Saved on This Device**. The server's computer list now includes each computer's wired and Wi-Fi addresses and MACs for this.
- **A server's computers can be woken, and managed, from the host list** (app): an offline computer the server can wake offers Wake in its sheet and in the "offline" note, and every server computer has a Computer Page row (share, tags, history, share link, update) instead of those living only under Manage Server.
- **Sessions and Files cover the server too** (app): the Sessions tab, when empty, shows who else is connected on the server, and Files lists the server's computers that are on and opens their files over a session.
- **Everything about your account and the server is under one card at the top of Settings** (app): it shows who is signed in, the server, the Home or Remote address in use and how syncing is going, and opens Settings > Account, where sign-in, addresses, sync (moved here from Backup and Import), Manage Server, Help Someone and Open Web Console now live. Backup and Import keeps files and imports only.
- **The host list says so when the server is a problem** (signed out, or can't be reached), with a button to sign in again or try again; nothing shows when it's fine.

### Fixed

- **The picture froze when a game or a monitor change switched the computer's resolution mid-session** (clicks stopped working too, until someone connected again). The agent now takes the screen again within a second.
- **A browser's picture could stop changing on a phone while the computer kept sending it.** The browser viewer now notices frames that are decoded but never reach the screen and attaches the video again (then reconnects if that isn't enough). Like the app, it now reports what it decodes and shows to the computer's log every two seconds.
- **On a phone, the browser's picture froze for a moment on the first tap.** That tap turns the sound on, and the sound played from the same element as the picture, which held the picture still while it lined up. Sound now plays from its own element, so the picture never stops. The browser viewer also no longer restyles the video for the computer's pointer shape on a touch screen, applies shape changes at most ten times a second, and shows trackpad mode's pointer from the first picture. The agent's detailed log counts pointer shapes sent.
- **Reconnect did nothing after Disconnect** in the browser viewer (or after another device or the server took the session). It now connects again, and Disconnect says "You disconnected from {computer}."
- **Quality dropped sharply after a single slow round trip on Wi-Fi** (15 Mbit/s down to under 2, with no loss). The agent now backs off only when the delay is still there in the next report.
- **Game controllers say why they aren't working:** the agent's log says at startup whether controllers can be plugged in (on Windows they need the ViGEmBus driver), and checks again for each connection, so installing the driver no longer needs a restart (the computer's page shows Game Controllers once the agent next checks in with the server). The browser viewer reports each controller it finds to the computer's log, names the missing driver in its notice, and no longer says a computer can't take controllers when a button was pressed before the computer had answered.
- **On a phone, the bottom of the session menu (Disconnect) couldn't be reached** when the special keys were showing. The menu now ends above them and scrolls, in the browser viewer and on the web console's desktop page.
- A viewer that hangs up is let go at once, instead of the computer sending it the screen for 30 more seconds.
- **Browsers couldn't connect to a computer when the web console was opened from a public address (a Cloudflare Tunnel, say):** Chrome-based browsers block a public page from reaching your home network unless you allow Local network access for the site. The viewer now says so and how to allow it. Also: the relay answers from the address it was reached at (a server on several networks lost its replies), an agent lets several viewers join at once (a browser retrying no longer knocks out the app), waits 20 seconds before giving up on a dropped connection, and logs exactly why a join failed. Agent viewers get Fit to Window and Actual Size.
- **A Windows computer's disks are named by letter and volume name** ("C: Windows (System)", "D: Games"), in the web console and the app, instead of all showing as Home Disk. The Game Mode item in the app's session menu has its icon.
- **Connecting to a computer on another of your home networks failed when the relay was off or the public address was a Cloudflare Tunnel.** The relay is now always offered on the server's own networks (and its Tailscale address), and an agent at home is told the server's home address for it, never an internet one it can't reach.
- **A Windows computer with Hyper-V, WSL, VirtualBox or VMware is woken by its real network card:** its agent reported their virtual adapters as wired, so the server could pick a virtual adapter's MAC and address for the wake, which never arrives. They're now reported as Virtual and left out of waking (a Hyper-V external switch carrying the computer's own network still counts), and on Linux taps and VMware and VirtualBox host networks are left out too.
- **A wake from the web says when it couldn't have worked:** a server in Docker's usual networking can't reach the computer's network, but used to report the wake as sent. Now it's only "sent" if an online computer on that network passed it on or the server is on that network, and otherwise says what to do (leave a computer with the agent on there, or run the server with host networking).
- **Found by a code review of this release's work:**
  - **Sync can't delete your hosts after a server reset:** the app's record of what it last agreed with the web console is now tied to its server, and a sync that would drop most of this device's hosts at once (a server restored from an older backup, or a different server) keeps them and sends them back, saying so in What Sync Changed.
  - **Long notes and names stay whole here:** only the fields that really changed are written back, so notes cut to the server's limit don't overwrite longer ones, and a trailing space doesn't make a host send again every sync.
  - **Edits made by the app itself no longer win clashes:** a learned MAC address, a found system, a key or a tunnel don't count as an edit.
  - **Quick Connect now connects** (the page used to say "No such host"), closing a terminal tab keeps it closed, the Power dialog no longer sticks after an action, and the microphone is released when a session ends or reconnects.
  - **A backup or restore can't be left half done by a browser that leaves:** they run to the end on the server, and a restore is staged only once it can finish. The backup copy no longer holds the live database, a future-dated backup file can't push out the real newest ones, an unpacked backup is capped, and two restores can't run at once.
  - **Wake only through your own computers, and only for the host's owner;** SFTP delete refuses a disk's top however it's spelled, and an upload keeps the file it replaces until the new one is in place.
  - **The 30-second give-up in the browser viewer no longer fires while someone is typing a password or being asked to allow the connection.**
  - **Windows files:** `/C:/…` paths and odd spellings are understood, back no longer leaves the Files screen after one failed folder, and a path keeps its slash style going up.
- **Back no longer gets stuck in a Windows computer's files (app):** the files screen only knew `/` as the top, so on a Windows computer (`C:\Users\…`) back tried to go up from a path it didn't understand and never left. Windows drives and network shares are understood now, and with a folder that wouldn't open showing, back leaves.
- **A viewer that can't connect leaves a trail in the agent's log:** what addresses it offered (and whether a browser hid its network address), how far the connection got (a path found, encrypted, lost) and how many packets from it ever reached the computer, so a firewall or router blocking the connection is told from anything else.
- **The app says "no way to reach it was found" when a connection never came up,** with how much got through, instead of "the agent went away" (which means a connection that worked and then stopped).
- **A connection that never gets in now says so:** the browser viewer waited on "Still working…" for good when the computer didn't answer. After 30 seconds it shows "Couldn't Connect" with the likely reasons (asleep or offline, a firewall, a network blocking direct connections) and a Try Again button.
- **Account page:** the Reduce Motion switch sits on the right like the others, and the subtitle reads "Signed in as jay (admin)".
- **A host edited in two places no longer loses one of the edits:** the whole host used to go to the server's copy, so a name changed in the app could vanish when the web console had changed anything else. A save in the web console is also refused if the app changed the host since it was opened, and the app doesn't overwrite a host the web console changed while it was sending.
- **A host option the server doesn't keep no longer makes it refuse the whole host** when the app syncs: it is left out and the rest is kept.
- **Browser viewer toolbar and menu on a phone:** buttons that weren't due yet (connection quality, monitors, touch, keyboard, chat) drew as empty boxes in the toolbar; the connection bars and the monitors icon now show dimmed until the computer reports in, and the others no longer take room. The More menu is as tall as the screen you can see and scrolls to its last item, with a soft edge and a slim scrollbar showing there is more.
- **A web desktop remembers the certificate you trust:** "Trust and Connect" is kept for the host, so it isn't asked about every time.
- **Every password field can be shown:** the web terminal and desktop sign-in (password and key passphrase), the single sign-on client secret, and the app's SSH sign-in prompts and agent password box now have the eye to show what's typed.
- **A web desktop that can't connect says where the server tried:** "10.0.0.5:3389 refused the connection" (or "couldn't reach") with what to check, since the connection is made from the server, not from your browser.
- **Computer pictures are never blank:** a blank frame (the video torn down as the browser tab closes, a texture not ready in the app) no longer replaces a computer's last good picture, and the pictures show the system's logo in the corner on the Computers page and a computer's page, as the app's host cards do.
- **A computer no longer stays "in use" by a viewer that vanished** (agent): a phone put away or a tab killed left the agent waiting for a goodbye that never came, so it kept saying someone was connected (and held updates back) for hours. A connected viewer that sends nothing for 30 seconds is now let go.
- **Signed out of the server is no longer a dead end in the app:** when the server says this device's session is over, Settings > Periscope Server shows "Signed Out" with the address that said so and a **Sign In Again** button, and the Manage Server screens offer the same instead of only Try Again. Your hosts and settings stay.
- **Single sign-on works with Authentik and Auth0.** Their issuer addresses end in a slash, which the server took off, so it never recognized them ("unexpected issuer"). Both forms of the address work now.
- **Signing in by a provider with an address someone here already has no longer makes a second account.** When the provider doesn't say the address is verified (Authentik's default since 2025.10), the sign-in is refused with a pointer to add the provider from Account; new accounts only keep an address the provider vouches for.
- **Authelia 4.39 and later sign people in with their name, username, email and groups**, which those versions only give from the provider's userinfo.
- **The apps on Linux and Windows hear about every sign-in error** instead of waiting five minutes when the server turned the sign-in down before it reached the provider.
- **Adding a provider from the app never links it to the wrong person:** a link that ran out is refused, instead of going to whoever the browser was signed in as.
- **Password sign-in comes back on its own** when it was turned off in Settings and the provider an admin signs in by is turned off, the same rule as the environment's setting.
- **The compose file passes `PERISCOPE_OIDC_SCOPES`, `PERISCOPE_OIDC_CLIENT_SECRET_FILE` and `PERISCOPE_PASSWORD_LOGIN` through**; set in `.env`, they were ignored.

### Security

- **The app's single sign-on no longer passes the session through the `periscope://` link**, which another app could claim. The link carries a one-time code that only the app that started the sign-in can turn into a session.

## [1.0.0-dev08] - 2026-10-02

### Added

- **Hosts and a web terminal** (off by default; an admin turns it on in Settings > Security or with `PERISCOPE_WEB_TERMINAL`): each person saves machines on the server and opens an SSH terminal to one from the browser. The host's key is confirmed the first time and refused if it changes. Passwords and keys are typed each time and never kept.
- **VNC and RDP desktops in the browser:** a saved host opens as a desktop with the picture, pointer, keys, clipboard text and Ctrl+Alt+Del. RDP desktops play the computer's sound, and a session folder shows up on the computer as a drive named Periscope and on the page as a Files panel; it's deleted when the session ends.
- **Shared hosts and folders:** share a host, or a whole folder of hosts, with everyone on the server or chosen people. They open it with their own password, and hosts added to a shared folder later are shared too. Share a folder from the web console or from a group's menu in the app.
- **The app's hosts in the web console** (Settings > Backup and Restore > On the Server, off by default): your SSH, VNC and RDP hosts and the ones saved in the web console become one list, both ways, with the app's groups as folders. The server sees where each host is and its user name, never passwords or keys.
- **Keep your connections on the server** (app: Settings > Backup and Restore > On the Server): an encrypted backup of your hosts (and, if you choose, passwords, keys and settings), locked with a sync passphrase the server and its admins never see. Restore the latest or one of the last five versions, or delete it. A new device signed in to a server that keeps your connections offers to bring them in, and Account on the web shows what's kept. `PERISCOPE_SYNC_MAX_MB` limits the size.
- **Keep In Sync Automatically:** merges hosts, snippets (and, if you choose, saved passwords and SSH keys) between your devices host by host, so an add, edit or delete on one reaches the others.
- **Sync App Settings** (on by default): your look, wake, session and terminal choices are the same on every device you sync, the newest choice winning. Things that depend on a device (text and terminal font size, touch aids, folders, the app lock, the signed-in account) stay per device.
- **A screen to review hosts changed in two places:** when a host is edited on this device and on the server, sync keeps the server's and Settings > Backup and Restore > On the Server shows "Changes to Review", with what differs, so you can use this device's, use the server's, or keep both.
- **Share links:** a link to watch one computer for 15 minutes to 7 days (and optionally a number of opens), for someone with no account. Watch only, asked at the computer first unless you turn that off, ending when the link does. On a computer's page and in the app; recorded in Activity.
- **Files in the browser:** a computer's page can browse its folders, download, upload (up to 100 MB), make folders, rename and delete without a screen session, for computers that let people in right away and people with the files right. Everything is in Activity.
- **Computer pictures:** the Devices page shows each computer's last picture, from the browser viewer and from sessions in the Android app (when one ends, and every few minutes). Seen only by people who can connect to it. Settings > Security > Computer Pictures turns it off and deletes them.
- **The performance overlay shows dropped pictures** (app, Periscope computers): pictures skipped per second because the phone's decoder was behind, and gaps from lost packets, with a plain line saying the phone (not the network) is the limit when that's what it is.
- **H.265 (HEVC):** in the browser viewer (Linux computers with an AMD or Intel graphics card that encodes it; Chrome and Edge decode it in hardware), in the Android app (Settings > Video Codec, H.264 by default), and on Windows computers with an NVIDIA or AMD graphics card (not yet tried on real cards). Automatic uses H.265 where both sides can and falls back to H.264 by itself when it won't decode.
- **Record Session** (browser viewer, More menu): saves the session to a WebM file on your computer, with a REC timer, and the computer shows a notice that it is being recorded.
- **View Only and Allow 10 Min when someone connects** (Linux): the notification at the computer offers Allow, Allow 10 Min, View Only and Deny.
- **Linux service for the whole computer** (first stage): `sudo periscope-agent install-service` runs the agent as root from systemd, so a computer is reachable at an X11 sign-in screen and in any X11 session. On Wayland, the system service reads sign-in screens, lock screens and sessions from the display framebuffers (works on KDE Plasma Wayland; not yet tried on a real sign-in screen). `sudo tool/drm_test.sh info|grab|serve` tries it.
- **Windows service tray icon:** who's connected, notices as notifications, and a way to the settings page, for whoever signs in.
- **The app can finish what the web console does:** set up a brand-new server, use an invite or reset link pasted in, turn Computer Pictures on or off, and see the server's data size and agent builds folder.
- **Cleaner computer and server pages in the app:** the access choice on a computer's page no longer wraps, and the two Manage Server rows in Settings are now Manage Server (in the app) and Open Web Console (in the browser).
- **Your shortcuts reach the computer in full screen** (Chrome and Edge): Alt+Tab, the Windows key and Ctrl+W go to it, not the browser; hold Esc to leave full screen.
- **Extra keys in the browser viewer on a touch screen:** a row above the keyboard with Esc, Tab, sticky Ctrl, Alt, Shift and Meta, the arrows, Home/End/paging, Del, Ins, F1 to F12 and Ctrl+Alt+Del.
- **Connecting says where it is:** the browser viewer shows each step and, if it takes a while, says why it might be slow (the computer asleep or offline, or a network blocking direct connections).
- **Activity shows what changed, and can undo it:** changes to a computer, someone's role, the server's name and the password policy show *was → now*, with **Undo** (web and app). It refuses when something has changed again since. An agent update finishing is recorded too.
- **Sign-in provider logos:** Authentik, Authelia, Keycloak, Pocket ID, Auth0 and Google show their logo on the sign-in button, in Account and in the admin list (web and app).
- **Agent update progress:** a computer's page and the Devices list show where an update has got to (sent, downloading with a percentage, waiting until nobody is connected, installing) and, when it fails, why, with Try Again. An agent too old to report progress says so.

### Fixed

- **Hosts shown in the web console no longer vanish from the app:** a host with a very long name or folder, or one an older server won't keep, is cut or left alone instead of being read as deleted on the next sync.
- **A shared folder's sharing ends with the folder:** moving or deleting the last host in a shared folder forgets who it was shared with, so a new folder of the same name starts private.
- **Session folders (RDP in the browser):** closed however the session ends, unfinished uploads no longer linger, and a session ends if the remote computer fills the folder past its limit.
- **Computer pictures from the app** fit the server's size limit for tall or busy screens, and web sound that falls behind is dropped instead of playing late.
- **Notices at the computer go away by themselves** (Linux): "Periscope Agent Is On" and the like stayed on screen until closed. They now show for about 10 seconds (a pairing code for a minute); only the question that needs an answer stays.
- **Updating the Windows agent (per-user install) works:** the new build was refused as "already running" and the old one came back every time, with a visible terminal window. The new build now waits for the old one to end and starts without a window.
- **A computer no longer stays "in use" after its viewer is gone,** which held an update back forever. Restart the agent once (or connect and leave) on a computer stuck like this.
- **The update status in a computer's page stays inside its card** while downloading.
- **Updates no longer get stuck behind a cache:** the server's downloads are never cached (Cloudflare keeps `.exe` files for hours by default), and an agent adds the build's checksum to the address it fetches.

### Security

- The web terminal and web desktops are off until an admin turns them on. They pin each host's key the first time and refuse a changed one, and passwords and keys are typed each time and never kept.
- Share links are watch only, expire, and ask at the computer first unless you turn that off. A shared folder forgets who it was shared with when its last host leaves it.
- Your synced connections are encrypted on your device with a passphrase the server never sees; a push from an out-of-date copy is refused so devices can't overwrite each other.
- An RDP session folder is private to the person who opened it, capped in size and deleted when the session ends.

## [1.0.0-dev07] - 2026-10-01

### Added

- **Offline alerts:** turn on Offline Alerts on a computer's page and the server messages you when it's been offline a while (5 minutes by default) and when it's back, through ntfy, Gotify, Apprise, Discord, Slack or a JSON webhook and/or email to the admins. Settings > Alerts, with Send Test, or `PERISCOPE_ALERT_...` in the environment.
- **Sessions:** a page (and an app screen) of who is connected to which computer right now and for how long, with **End Session**. The viewer is told it was ended from the server and doesn't reconnect by itself. Recorded in Activity.
- **Windows service for the whole computer:** `install-service` (or the Add a Computer page's service command) runs Periscope Agent as SYSTEM from before anyone signs in. You reach the sign-in and lock screens and UAC prompts, and it survives people signing in and out. Files are handled as the person signed in, never as SYSTEM; the settings page and command-line settings are for administrators; the program lives in Program Files and its data in ProgramData with administrator-only access. The per-user install stays the default, with no administrator needed.
- **The app's Performance overlay** for Periscope Agent sessions also shows packet loss and the path (LAN, internet or relay), what the network allows when the picture is held back, and a plain-language line on what's slow.
- **Manage the server from the app** (Android, Linux and Windows): Settings > Periscope Server > Manage Server has your account (name, email, password, two-step with its QR code and recovery codes, sign-in methods), your computers (search, add, rename, tag, share with Control, Files and Clipboard rights, wake, logging and its log, history, remove, and select several to act on together) and, for admins, People, Deploy, Activity and Server Settings (name, password policy, email, single sign-on providers). What your role can do on the web, in one place.
- **Add a single sign-on account from the app:** the server gives the app a one-time permission for it, so a provider can be added to your account without signing in again in a browser.
- **Single sign-on and Forgot password in the apps:** signing in to a Periscope Server from the Android, Linux and Windows apps lists its providers as **Continue with ...** buttons (the password form goes away when passwords are off), and **Forgot password?** sends the reset email. The provider's page opens in the browser, and the server hands the session back to the app (a `periscope://` link on Android, this computer's own loopback address on Linux and Windows; it refuses any other return address).
- **Clearer Performance in the browser viewer:** each number is colored green, amber or red by whether it's fine, frames dropped are shown, and a line says in words what's slow (packet loss, the relay, a slow decoder, the network's limit). **Frame Pacing** (More) offers Lowest Latency, Balanced and Smoothest, for choosing delay against smoothness.
- **Periscope Agent for Windows** (10 and 11, x64): the agent now runs on Windows, installed for the signed-in person with no administrator needed and started at sign-in. Screen capture through Desktop Duplication, H.264 on the graphics card (NVIDIA, AMD, or Media Foundation, with a software fallback), mouse, keyboard, sound and clipboard; game controllers through the ViGEmBus driver. Add a Windows computer with the install link (a PowerShell one-liner) or by hand.
- **Periscope Agent (Linux):** Periscope's own way into a computer. The screen straight from the graphics card at up to the monitor's refresh rate, sound, every monitor, and a clipboard that carries text, pictures and files. Pair a device with a code shown on the computer, allow a connection once, or use a password or a one-time code. A tray icon and a settings page on the computer; uninstall from either.
- **Email and single sign-on from the environment:** `PERISCOPE_SMTP_...` and `PERISCOPE_OIDC_...` (and `PERISCOPE_PASSWORD_LOGIN`) in a `.env` set them, show them locked in Settings, and take priority over what's saved; secrets can come from files (`_PASS_FILE`, `_CLIENT_SECRET_FILE`). A provider set this way stays as an ordinary one if the variables go. New people from a provider are never the first account (setup comes first), and passwords stay on until an admin has linked a provider, so nothing locks everyone out.
- **Email on the server (optional):** set an SMTP server in Settings (or PERISCOPE_SMTP_... in the environment) and people can reset a forgotten password themselves with **Forgot password?**, an admin's reset link also goes to the person's inbox, and an invite can be emailed as it's made. Everyone adds their address under Account. Send Test tries the form without saving it. Asking for a reset says the same thing whether or not the account exists. Without SMTP, everything stays a link an admin hands over.
- **Single sign-on (OpenID Connect):** sign in with Authentik, Authelia, Keycloak, Pocket ID, Google or any OpenID Connect provider. Admins add providers in Settings (the server checks the address as it's saved); people get a Sign in with button, link by verified email or from Account, and a provider can optionally add new people and make admins by a claim (promotions only). Password sign-in can be turned off once a provider works, with PERISCOPE_PASSWORD_LOGIN=on as the way back.
- **Windows agents are matched to the Windows build** on the server's Deploy page and in updates (they report the same processor as Linux, so they were being compared with the Linux build), and the server image now carries the Windows agent, so a Windows install link has something to download.
- **Devices page:** an offline computer that can be woken says so and has a Wake button in its row (then shows Waking… until it answers); wake-ups and tag changes read properly in Activity; names no longer wrap in the list; the list is a proper card layout on a phone.
- **Choose what each person a computer is shared with may do:** Control (pointer, keyboard, game controllers), Files and Clipboard, each on or off. A person with none can only look. The computer's agent holds to it, so it doesn't depend on their browser or app behaving, and Activity names anyone given less than everything.
- **Tags, filters and bulk actions on the server's Devices page:** tag computers, narrow the list with `tag:`, `group:`, `os:`, `owner:`, `status:` and `agent:` (and `-` to turn one around), tick several and Wake, Move, Tag, Update Agent or Remove them together. Every computer is reported on separately, so a bulk action never fails without a word.
- **Wake a sleeping computer from the server:** its page shows **Wake** when it's off and has reported a network address. The server has an online computer on the same network send the Wake-on-LAN packet (and sends one itself when it shares the network), so one always-on computer per site wakes the rest.
- **Periscope Server (Docker):** your own remote access hub. Accounts with roles, invites, password policy and two-step verification; computers added with install links or deploy keys, shared with the people who need them; agents updated from the web page; Help Someone links for one-off support; an activity log. Connections go straight between device and computer where the network allows, and through the server's relay where it doesn't.
- **Any browser as the viewer:** Connect from the server's web page, with touch, the keyboard, monitors, files, clipboard and sound, as in the app.
- **Agent hosts in the app,** and signing in to a Periscope Server to list its computers.
- **Files over agent sessions:** Browse Files, Send Files, drag and drop onto the picture (pasted where dropped), and copy and paste of files both ways.
- **Connection quality** in agent sessions: green, amber or red in the toolbar, a note when the picture is lowered for a slow network and when it's back, and round trip and path in Performance and Session Info.
- **Quality that follows the network:** bitrate, frame rate and then size come down on a slow connection and go back up after.
- **Sessions survive changing networks:** switching between Wi-Fi and mobile data reconnects by itself, keeping the last picture and the monitor you were on.
- **Game controllers in agent sessions:** controllers held at your phone, computer or browser play as Xbox controllers on the computer. The browser and the Android app can also capture the mouse for games (Capture Mouse), with the computer's pointer drawn where it is.
- **Virtual Display** (Monitors menu, KDE Plasma 6): the computer adds a display the size and refresh rate of your screen and shows it alone, so a phone gets a desktop that fills it. It turns with your phone, becomes the primary display in Game Mode (where games open), and goes when you disconnect.
- **A page for each computer** on the server: its system, model, hardware, disks, battery, networks (with MAC addresses) and agent, who can reach it and how, notes, and its history. Rename it, change its group or whether someone at it is asked first.
- **Game Mode** in agent sessions (app and browser): smooth motion first on a slow network (smaller rather than choppier), the least delay from the computer to your screen, and a virtual display as the primary display. Remembered per computer.
- **Chat** between whoever's connected (app or browser) and whoever's at the computer: messages arrive there as notifications with a reply box, and in the agent's settings page and a help session's terminal; nothing is lost when the connection drops.
- **Diagnostics:** detailed logging on an agent for an hour (it turns itself off), from the computer's page on the server or the agent's settings page, and its log fetched from either, without being at the computer.
- **Out-of-date agents** show in Devices, with Update Agent for admins to update just that computer.
- **Help codes:** Help Someone gives a nine-digit code to read out; the person types it at the server's /help page, with no link to send. The helper sees when they've opened it.
- **Appearance on the server's web page** (Account), as in the app: light, dark or the system's theme, an accent color (any color, picked by hue, saturation and brightness), pure black, text size, compact spacing and less motion. Choices like the theme and the device filters slide between options, as the app's do.
- **A collapsible sidebar** on the server's web page (Ctrl+B), as in the app.
- **Files Folder** in Settings, on computers and phones: where every file you save goes. **Choose Where to Send** and **Choose Where to Save** ask for a folder each time instead, and **Send Files Here by Default** picks one per computer.

### Changed

- Files saved from RDP sessions follow the Files Folder and Choose Where to Save.

### Fixed

- **A bad agent update puts the old build back:** a freshly updated agent is on trial, and one that keeps failing to stay up is replaced by the build before it, so an update can't leave a computer unreachable.
- **An agent no longer installs an update that isn't a program for its computer:** it checks the download is a Windows x64 program (or a Linux one for its processor) before replacing itself, so a server that names the wrong build can't leave it unable to start.

### Security

- Agent connections are encrypted end to end (WebRTC), with each side's identity pinned; a relayed connection can't be read by the server.
- Pairing codes are used for a key exchange (SPAKE2) and never cross the network.
- The server keeps passwords as Argon2 hashes and sign-in sessions as hashes, holds back repeated wrong tries, offers two-step verification, and serves its pages with a strict content security policy.
- Single sign-on returns an app only to its own `periscope://` link or this computer's loopback address, never anywhere else; adding a sign-in method from an app uses a one-time ticket good for two minutes.
- The Windows service keeps its program in Program Files and its data in ProgramData, closed to everyone but administrators; files are handled as the person signed in, never as SYSTEM; its settings page opens only for an administrator.
- An agent refuses an update that isn't a program for its own computer, and puts the build before it back if a new one keeps failing.
- An alert webhook address and its token are secrets: shown only as their last characters and never sent back out.

## [1.0.0-dev06] - 2026-09-28

### Added

- **Encrypted VNC:** servers that offer encryption (TigerVNC, servers built on libvncserver, QEMU) are now connected to over TLS, with the VNC password, a user account or no sign-in inside it. A server with a certificate is asked about the first time, as RDP servers are, and a changed certificate stops the connection before any password is sent. Session Info says whether a VNC session is encrypted and whether the server's identity was checked.
- **RealVNC's encrypted sign-in (RSA-AES):** RealVNC Server, which Raspberry Pi OS came with before Bookworm, turns down VNC clients without it by default; Periscope now signs in to it, with the session encrypted. The server's key is asked about the first time and pinned, as certificates are. TigerVNC servers that offer it work too.
- **UltraVNC's Windows sign-in (MS-Logon II):** give the host a Windows username (DOMAIN\name works) and password. Like UltraVNC's own viewer warns, it protects the password only weakly and doesn't encrypt the session; use it on a network you trust, or through an SSH host.
- VNC servers that sign in with a user account and password (not just a Mac's) are supported; the username field now says Username (Optional).
- **The VNC clipboard carries any language** (Chinese, emoji, accented letters) with servers that have the extended clipboard: TigerVNC, and servers built on libvncserver such as KDE's Desktop Sharing and x11vnc. Others still get Latin-1.
- **Less lag on VNC servers that push changes** (TigerVNC, TurboVNC): they send each change as it happens, without waiting to be asked, which saves a round trip per picture over a VPN or mobile data.
- **VNC desktops that can change size follow the window,** as RDP ones do: a virtual desktop (TigerVNC's, for one) is sized to the window and resized with it. Real screens keep their own size. Edit Host, Display, Resolution also takes a fixed size, or Server's Own Size to never ask.
- **Pick a monitor on VNC too:** a VNC desktop made of several monitors (TigerVNC and other servers that report each screen) gets the same Monitor menu as RDP, to show one monitor or all of them.
- **Keys by position on VNC servers that take them** (QEMU and so libvirt and Proxmox consoles, TigerVNC): a virtual machine's own keyboard layout decides what a key types, as with a keyboard plugged into it, so keys no longer come out wrong when the layouts differ.
- **See-through pointers on VNC:** servers that send the pointer with real transparency (TigerVNC) get soft edges and shadows, not a cut-out.
- Session Info shows what a VNC server calls its desktop.
- VNC servers that offer only Hextile or Zlib (older and embedded ones: KVM switches, some Raspberry Pi setups) now get compressed pictures instead of uncompressed ones.
- **View Only** for VNC and RDP: watch a remote screen without sending your mouse, keyboard or clipboard. Switch it from the session's menu, or make it a host's default (Edit Host, Display). While it's on, an eye button in the toolbar takes control again.
- **Back and forward mouse buttons** work in RDP sessions, and in VNC sessions where the server takes them.
- **Picture-in-picture** for VNC and RDP sessions: on Android, leaving the app during a session shrinks it into a small floating window with a Disconnect button (Settings, Remote Desktop, Picture-in-Picture turns that off). On Windows and Linux the toolbar's Picture-in-Picture button shrinks Periscope to a small borderless window above the others: drag it anywhere, resize it from its corner, double-click it or hover for Back to Full Size. It's for watching; back at full size the session takes input again.
- **Use All Monitors** for RDP (Edit Host, Display): the session spreads across every monitor on your computer, one remote screen each, as Windows' own Remote Desktop client does. On Windows and KDE Plasma (and X11 desktops); F11 or ending the session gives the window back. Monitors at different scales keep to one window.
- **RDP desktop effects one by one:** Edit Host, This Host Only, Desktop Effects has switches for Wallpaper, Animations, Visual Styles and Font Smoothing, each starting where the host's Quality puts it, so Low Bandwidth with smooth fonts, or Best without the wallpaper, is a switch away. Windows honors them.
- **Recent Hosts** in the open sidebar and the phone's menu: one tap to connect to a machine you used lately, even from inside another session. Settings, Appearance, Navigation turns it off.
- **Find Hosts** offers Connect for a machine you've already saved, and shows what it's doing while it looks.
- **Files:** the folder path is a row of steps you can tap to go back up, and an empty folder says so.
- **Reconnect Now** on the note shown while a dropped session tries again.

### Changed

- VNC works with desktops up to 8K (7680×4320), so a 5K or 6K Mac, or two 4K monitors side by side, can connect. The limit was 4K.
- A VNC host without a username signs in with its password alone, and a Mac account named "vnc" can now sign in with its username.
- **Settings has nine sections in three groups.** Updates is now part of About, "Backup and Restore" is now "Backup and Import", and the Picture-in-Picture switch moved to Remote Desktop.
- **A dropped session keeps its desktop in sight,** dimmed, under a small note counting down to the next try, instead of the full connecting page.
- **An SSH connection that fails** shows the same page as a remote desktop: what went wrong, Details, Try Again, Wake and Connect where it may be asleep, and Edit Host.
- **On an unfolded foldable,** nothing sits on the crease: the host grid, Settings and other pages, dialogs, menus, the lock screen and Files all keep to one side or split at the fold. Settings pages such as SSH Keys open beside the Settings list.
- **On a phone,** the host filters fit on one row (Sort is inside View), the session toolbar fits (Picture-in-Picture is under More), and key bar keys are taller, with the row fading where there's more to scroll.
- **On a big screen,** search and filters share a row, and Edit Host lays out in two columns.
- **Hosts:** Wake is only offered for machines that aren't online, the View button names the layout that's on, and the Hosts header drops its menu for plain buttons.
- **Files:** dates read the way a file manager's do and follow the 24-hour setting, and a folder that can't be opened offers Try Again.
- **Easier-to-read** descriptions and hints, consistent wording, and Delete in red wherever it appears.

### Fixed

- RDP always told the server it was on a fast local network, even at Low Bandwidth. The network it reports now follows Quality, so Windows can make its own choices for a slower link.
- A VNC session kept a processor core busy the whole time it was open, draining a phone's battery. It now waits for the server and uses almost no processor time between pictures.
- VNC asked the server for a new picture every 16 ms whether or not the last one had arrived. It now asks once each picture has arrived, so a slow link doesn't pile up requests.
- A VNC session ended when the remote desktop changed resolution (or a monitor was plugged in or unplugged). It now resizes to match.
- Accented and other non-English characters copied on a VNC server pasted here garbled, and some copied here arrived garbled there.
- Print Screen, Pause, Scroll Lock, Num Lock, the Menu key, F13 to F24, the keypad with Num Lock off, and media and browser keys did nothing in a VNC session, including the key bar's PrtSc button.
- When a VNC session failed because of what the server sent, it ended without saying why.
- Keyboard shortcuts (Ctrl+K, Ctrl+N and the rest) did nothing until you clicked in the window.
- On a phone, the Sessions tab had no button for the menu.
- Wake-on-LAN's help showed a button label where its explanation belonged.

### Security

- VNC sessions are encrypted whenever the server offers it (VeNCrypt, or RealVNC's RSA-AES), instead of only through an SSH host. A server whose certificate or key isn't the one you trusted is stopped before any password is sent.
- Servers that offer only anonymous TLS (TigerVNC's default) are encrypted too, but can't prove who they are; Session Info says so.
- UltraVNC's Windows sign-in protects the password only weakly and leaves the session unencrypted, as UltraVNC's own viewer warns.

## [1.0.0-dev05] - 2026-09-27

**Heads-up:** Periscope's releases are still private, so the updater needs your GitHub token (Settings, Updates, GitHub Token) to see this one.

### Added

- **SSH agent forwarding:** turn on **Forward SSH Agent** for an SSH host to let it sign in onward (git, the next server) with your Periscope keys, which never leave the device. A note says whenever a key is used, and it's off unless turned on.
- **System keys go to the remote desktop:** on Windows and Linux, Alt+Tab, the Windows key and similar keys reach the remote desktop in full screen instead of switching windows on your computer (Settings, Touch and Input, System Keys, also Always or Never). Ctrl+Alt+Home gives them back, and Ctrl+Alt+End sends Ctrl+Alt+Del.
- **Import from SSH configs:** bring in the hosts from `~/.ssh/config` (Settings, Backup and Restore, Import From SSH Config on a computer, or pick the file anywhere), with their users, ports, port forwards, agent forwarding and key files.
- **Two-step sign-in over SSH:** servers that ask for a verification code (an authenticator app, Duo) or their own questions at sign-in now get a prompt for them, with the saved password filled in where the server asks for it the same way.
- **SSH through a jump host:** an SSH host can now connect through another (Edit Host, Connect Through), as OpenSSH's ProxyJump does, for terminals and the file browser as well as desktops. Jump hosts can chain, and a single-hop ProxyJump in an imported SSH config comes across as Connect Through.
- **Copy files on the remote, paste them on Linux:** files and folders copied in Explorer paste in your file manager (Dolphin, Files), as text does. They come over only as the paste runs, so copying a big file to paste somewhere else on the remote transfers nothing.
- **Copy files on your computer, paste them on the remote:** on Linux and Windows, files and folders copied in your file manager (Dolphin, Files, Explorer) paste in a Windows remote desktop, as text does. Folders arrive whole.
- **Drag and drop files onto a remote desktop:** drop files from your file manager onto a folder window or the desktop in a Windows session, and they're pasted there. The session says when a server can't take files.
- **Several routers for Wake-on-LAN:** add a router for each place you have machines (Settings, Wake on LAN, Routers). Each machine wakes through the router on its own network, read from the router, and anything else through the first one.
- **Waking machines on a VLAN:** a router with a VLAN per network (guest, IoT, a lab) now sends the wake-up packet out the side the machine is on, so machines on every VLAN wake, not only the main network.
- **Support Development** in Settings, About, linking to the fund for a Mac, so Periscope can come to macOS and iOS.
- **Find in the terminal:** search an SSH terminal's output, scrollback included, from the search button or Ctrl+Shift+F. Enter goes to older matches and Shift+Enter to newer ones.

### Changed

- **View menu on the host list:** Grid, List, the new **Compact** (one line per host) or Automatic, and previews and groups on or off, right beside Sort. **Show Groups** off gives one flat list. On a computer, drag a host onto a group's heading to move it there. The Compact Layout setting is now called Tight Spacing, which is what it does.
- **Sidebar on computers and foldables:** always beside the app, slim with its icons or opened out (its top button, or Ctrl+B) with Periscope's name, each place's name, your open sessions under Sessions (one click to any of them, from anywhere) and your favorite hosts to connect to. It slides open and shut, and remembers which you chose. The host list is headed Hosts, as each page names itself. Settings, Appearance, Navigation has the sidebar (Slim or Open) and the phone's bottom bar.
- **The sidebar on phones too:** ☰ at the top of Hosts, Files and Settings (or a swipe in from the left edge) opens the same sidebar as a drawer, with your open sessions and favorites. The bottom bar is now optional (Settings, Appearance, Bottom Bar); on, it slides away as you scroll down a list and comes back as you scroll up.
- A VNC host's username field says Username (Mac Only), and its password field says which password the server wants; VNC servers other than a Mac's sign in with the password alone.
- **Waking shows whether it worked:** after a wake, the machine's card reads Waking… until it answers, then "is awake" with Connect, or after a minute and a half "hasn't answered yet" with Wake Again.
- **Wide windows everywhere:** Settings, Wake-on-LAN, SSH Keys, Trusted Servers, Port Forwards, Diagnostics, Updates, Files and Find Hosts lay their groups and cards out side by side in as many columns as fit (one on a phone, two or three on a monitor, more at 4K), instead of one column in the middle or rows stretched edge to edge. On a book-style foldable, Settings' list ends on the hinge. Touch and Input is now two groups, Touch and Keyboard.
- On a wide window, the host list uses the whole width in every view, rather than staying in a narrow strip in the middle: more columns of cards, list rows side by side, and a Compact line with room for what each host runs, its tags and when it was last used.
- **Periscope's own title bar on Windows and Linux:** a slim, see-through bar with Periscope's name in the middle and minimize, maximize and close at the right, in place of the system's (on Linux, a bar with only a close button). Drag it to move the window, and double-click to maximize.
- On Linux, Periscope's app ID is now app.periscope.remote, as on Android. Hosts, settings, saved passwords and keys come across on first launch, and nothing under the old ID is removed.
- On a computer, a remote desktop takes the keyboard as soon as it shows the desktop, instead of waiting for a click.

### Fixed

- Windows remote desktops that send RemoteFX Progressive (Windows 11 in a VM without a graphics card, for one) ended a few seconds after the first picture, and then reconnected over and over.
- On Linux, an AppImage showed a generic icon in the taskbar and window switcher. It now installs its launcher entry and icon, which also registers it for ssh://, vnc:// and rdp:// links.
- A session that kept failing soon after its first picture was retried forever. It now gets the usual few tries.
- Leaving a remote desktop with the keyboard (Alt+Tab to another window, switching tabs) left keys such as Alt held down on the remote. They're let go of now.
- A remote desktop's Num Lock or Caps Lock could flip on the first key typed after connecting.
- A password or passphrase prompt could briefly use its text field after closing, which showed an error in debug builds.
- A remote desktop that went to sleep or dropped off the network mid-session stayed open, frozen and looking connected, for up to a quarter of an hour, so connecting again brought back the frozen session instead of a new one. Sessions now notice within about half a minute and end, ready to reconnect or wake the machine.
- Checking whether a Linux remote desktop was online made KDE announce "session started" on it, because its server (krdp) starts screen sharing for any connection, even one that never signs in. Periscope now pings those machines first and only knocks on the port when the ping goes unanswered.
- Find Hosts started its network scan before it could read the saved hosts, which showed an error in debug builds.

### Security

- No security changes in this release.

## [1.0.0-dev04] - 2026-09-26

**Heads-up:** Periscope's releases are still private, so the updater needs your GitHub token (Settings, Updates, GitHub Token) to see this one.

### Added

- **Hardware video decoding on Android:** H.264 from a remote desktop (KDE's krdp, most Windows PCs and GNOME) is decoded by the phone's video hardware, for less battery and heat in long sessions. Periscope checks the first frames against its own decoder and switches only when every picture matches and arrives on time; otherwise it keeps decoding on the processor. Settings, Remote Desktop, **Hardware Video Decoding**, and **Show Performance** says "hardware" while it's in use.

### Changed

- Connecting from a host card opens the session out of that card.
- Screen readers now read out host status dots and name each accent color, including which one is chosen.
- H.264 color conversion on computers uses the processor's vector instructions, for smoother H.264 at high resolutions.
- Remote desktops on Android spend less time per frame on memory, for smoother H.264 at high resolutions.

### Fixed

- Smoother remote desktops over Wi-Fi: Periscope answers the server's round-trip checks the moment they arrive, even while a frame is decoding. KDE's krdp sets its frame rate from those checks, and waiting behind a frame made the phone look slower than it is. Color conversion also uses every core.
- Android phones let their Wi-Fi doze between packets, adding up to half a second to round trips, which cost frame rate and made typing lag. Periscope now keeps Wi-Fi awake while a session is open and Periscope is on screen.
- A remote desktop could end with an "H.264 decode" error, for example on reconnecting to a KDE monitor quickly. A frame that can't be decoded now shows the last picture, and Periscope asks the server to start the picture over, so it recovers in moments.
- A connection that signs in but gets no picture no longer waits at the last step: Periscope asks the server to restart the picture, and if that doesn't help, connects again once by itself.
- Connected to a server that keeps its own screen size (KDE's krdp), Periscope asked it to resize many times a second for as long as the session lasted.

### Security

- No security changes in this release.

## [1.0.0-dev03] - 2026-09-24

**Heads-up:** Periscope's releases are still private, so the updater needs your GitHub token (Settings, Updates, GitHub Token) to see this one.

### Added

- **Stays connected in the background:** switching apps no longer drops your sessions. A quiet notification shows what's open, with **Disconnect All**.
- **App lock:** a PIN, plus fingerprint or face unlock. It locks after 1, 5 or 15 minutes away, or at once. Settings, Security.
- **Backup and restore:** hosts, passwords, SSH keys, snippets and settings in one encrypted file. Settings, Backup and Restore.
- **Quick Connect:** type an address in the host search bar to connect without adding the host first.
- **Import from other apps:** `.rdp` files, Remmina profiles and aRDP exports; opening a `.rdp` file on the phone offers it to Periscope.
- **Remote keyboard layouts:** 11 layouts, AltGr included, set from the phone's language or per host.
- **Wake-on-LAN finds MAC addresses itself**, from Windows PCs, from Linux machines that announce them, or over SSH from the machine itself or your router, whichever you have saved. A machine's other hosts (one per screen, say) get the address too. Set Up Wake-on-LAN opens a short panel.
- **Quick Settings tile and launcher shortcuts:** wake a machine from the tile; recent hosts on the app icon; any host on the home screen.
- **SSH snippets and a terminal key bar** with Esc, Tab, Ctrl, Alt and arrows.
- **RDP folder sharing** (Android and Linux), **microphone**, and **Remote Desktop Gateway**.
- **Favorites and sorting** for the host list.
- **Sleep, Restart and Shut Down:** **Power** in a host's menu, a session's menu or an SSH terminal puts the machine to sleep, restarts it or shuts it down over SSH, asking for the administrator password only when the machine needs it (never saved). Routers restart only.
- **A wide desktop fills an upright phone:** the new **Automatic** scaling fills the screen top to bottom instead of leaving most of it black, and fits again when you turn the phone. An overview in the corner shows where you are on a zoomed desktop; drag on it to move.
- **Magnifier:** pointing directly at a small desktop, holding or dragging a finger shows a close-up above it with a crosshair on the exact spot.
- **Performance overlay:** **Show Performance** in a desktop session's menu shows frames a second with a half-minute trace, bandwidth, the network's round trip, the codec and the desktop's size, for RDP and VNC.
- **Opens ssh://, vnc:// and rdp:// links:** a link to a saved machine connects to it; any other opens in Quick Connect. Microsoft's `rdp://full address=...` links work too. On Linux and Windows, Periscope now runs once: opening it again, or a link, brings the open window forward.
- **Home screen widget (Android):** your hosts with whether each is up; tap to connect, or the bolt to wake one without opening the app.
- **Groups:** the host list in sections (Home, Work, Lab) that fold away, set in Edit Host or with **Move to Group**. Remmina's groups come across on import.
- **Linux and Windows builds:** each release carries AppImages, a Windows installer and a Windows zip, and they update themselves.
- **Diagnostics:** Settings, About, Diagnostics records each step of every connection, wake and address lookup, to share, copy or save for a bug report. Off by default, and never holds passwords.
- **SFTP hosts:** a host type for files only. Tapping it opens its files rather than a terminal, for accounts with no shell or a machine you use as a file server.
- **Notes on hosts:** a description for each machine; the first line shows on its card, and search finds it.
- **Connected hosts:** a card shows when a session to it is open, and its menu offers **Go to Session** and **Disconnect**.
- **One-time Wake-on-LAN setup:** Settings > Wake on LAN > Router adds your router over SSH, and then every machine on its network wakes through it (and gets its address found) with no per-host setup. **Add Your Router** also appears in a host's Wake-on-LAN panel.
- **A Files tab** lists every machine you can browse (once each, with its logo) and the file browsers already open.
- **Files for every host:** Browse Files now works from RDP and VNC hosts and from a session's menu, over SSH to the same machine. On wide screens (unfolded foldables, tablets, computers) this device's files sit beside the host's: tap or drag to copy either way. From a terminal, Files opens in the folder you're in.
- **Routers and NAS boxes show their maker:** over SSH, a router or NAS gets its maker's logo and its model and firmware (ASUS, Ubiquiti, MikroTik, pfSense, OPNsense, Synology, QNAP, Firewalla, DD-WRT, and OpenWrt on TP-Link, NETGEAR, Linksys, GL.iNet and more).
- **RDP hosts get a logo without SSH:** an RDP connection now reads the operating system the server declares, so Windows and Linux (KDE) hosts show their logo on the host list even with no SSH login saved. Windows hosts using NLA also show their edition (10 or 11) and build.
- **Knows what each machine runs:** host cards show the operating system's logo (Arch, Ubuntu, Fedora, Windows, macOS and many more), and Edit Host shows its name, version, kernel and architecture. Found over SSH where there's a saved login, otherwise from what the server says about itself.
- **Faster VNC:** servers using Tight (TigerVNC, TightVNC, libvncserver and others) now send JPEG for photos and video, following the quality setting (Best stays lossless).
- **Macs sign in with their own account over VNC:** enter the Mac's username and password; the separate VNC password option is no longer needed.
- **Copy and paste files over RDP:** files copied on a Windows PC can be saved to the phone (Downloads) or computer, and **Send Files** puts files from here on the remote's clipboard to paste. KDE's krdp shares text only.

### Changed

- Unfolded foldables and tablets get a side rail, more host columns and two-pane Settings.
- The desktop resizes when a foldable folds or unfolds.
- A hardware keyboard hides the on-screen key bars.
- The notification permission is asked once a session is running.
- SSH tries the host's chosen key and then your other saved keys before asking for a password, as `ssh` does, so a server that only accepts keys lets you in even when the key isn't chosen (or the wrong one is).
- The host list's tag filters are one **Tags** menu, and on phones the header keeps Wake and Add, with the rest in its menu (pull down to recheck).
- Screenshots (a desktop session's menu) flash as they're taken, and a phone offers to share them.
- Connecting shows the machine's own logo, over a soft blur of its desktop as last seen, and fades into the live desktop.
- Settings has a **Wake on LAN** section (router, waking, tile and widget); Protocol Engine and Show Input Log moved to Diagnostics; **Show Performance** can be left on from Remote Desktop settings.
- A host's **...** or long-press opens a sheet on phones with Connect, Wake, Files and Power up top, and grouped menus on wide screens; long-press no longer opens Edit. A session's menu is grouped too.
- **Settings search:** find any setting by name or what it does; it opens with the setting lit up.
- On phones the host filters fold into **Type** and **Tags** menus beside an icon-only sort, and an SSH terminal's Snippets, Files and Power sit under **...**.
- Every icon means one thing: snippets, groups, port forwards, Wake Through, Power, Reconnect and others no longer share an icon with something else.
- SSH host cards show the terminal as you left it, like desktop hosts show their last screen (Settings, Appearance, Screen Previews turns both off).
- The operating system's logo sits in the bottom-right corner of a host's preview, and its name is on the card.
- After fixing a host's address (or port, username or key), connecting uses the new one; a tab left open from the failed try no longer takes you back to the old address.
- A session ended on the remote machine (someone disconnecting it there, including stopping the screen share on a KDE desktop) stays ended; only a dropped connection reconnects on its own.
- With fingerprint or face unlock on, the lock screen waits on it; the PIN pad appears if you cancel it or tap **Use PIN**.
- Updates are checked against the checksum GitHub keeps for each release file before they install.
- The Licenses page (Settings, About) lists every open-source component, the Rust ones included.
- Android's own cloud backup no longer copies Periscope's data; **Backup and Restore** (always encrypted) is the way to move to a new phone.

### Fixed

- Connection failures are explained in plain words, for RDP, VNC and SSH.
- A failed SSH connection squeezed the title bar.
- A mouse right-click could act as Back and leave the session.
- Some keyboards' keys went as characters, which KDE mishandles.
- The first trackpad tap clicked the top-left corner.
- An RDP connection could hang before the desktop appeared until you backed out and tried again (seen with KDE's krdp).
- The MAC Address field's example looked like a real address.

### Not tested yet

Folder sharing, the microphone, gateways and copying files over RDP haven't been tried against a real Windows machine or gateway, nor the Mac sign-in against a real Mac.

## [1.0.0-dev02] - 2026-09-24

**Heads-up before installing:** Periscope's releases are private for now, so the new updater needs a GitHub token to see them: Settings, Updates, GitHub Token (a fine-grained token with read access to this repository's contents).

### Added

- **Updates:** Periscope checks for new releases and installs them in place, with a Stable or Dev channel, automatic checks at every launch, daily or weekly, and a banner when an update is ready.
- **Wake-on-LAN screen:** the bolt button on the Hosts screen lists every host that can be woken, with a Wake button each, and the ones still missing a MAC address, with how to find it.
- **Wake Through:** a host can be woken by an SSH host on its own network, such as the router, which works from anywhere; set it in Edit Host under Network.
- **MAC addresses fill themselves in** where possible: from the desktop's network table once a host answers, and from an SSH host when you connect.
- **Type as Key Presses** in Touch and Input, on by default.

### Fixed

- Typing on the on-screen keyboard repeated letters over and over on KDE hosts, or dropped some.
- Rotating the phone reconnected every open session.
- Going from Settings back to Hosts or Sessions left Settings on screen.
- Pinch to zoom was usually taken as a scroll.
- Sessions in landscape now use the whole screen, as they do upright.

## [1.0.0-dev01] - 2026-09-23

First test build.
