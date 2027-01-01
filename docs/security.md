# Security and Backups

## What Periscope keeps, and where

- **Passwords, SSH keys and tokens** are kept by the system's own secure
  storage (the Android Keystore, the Secret Service on Linux, Windows' data
  protection), never in Periscope's plain files. On Linux that needs a
  Secret Service running (GNOME Keyring or KWallet); desktops such as i3,
  sway or Hyprland may have none. Without one (or with it locked), Settings
  > Security says so, the host editor asks before saving a host without its
  password, and Quick Connect, keys, Set PIN and imports say what wasn't
  kept.
- **Hosts and settings** are in Periscope's app folder.
- **Trusted identities**: the RDP certificates and SSH host keys you've
  accepted, listed under **Settings > Security**, where you can forget one.

## Periscope Agent and Server

- **Every agent connection is encrypted end to end** (WebRTC's DTLS and
  SRTP) between your device and the computer. Each side has a lasting
  identity: the app pins the computer's the first time, as it does an RDP
  certificate, and the computer knows your device by its own.
- **Pairing** uses the six-digit code the computer shows for a key exchange
  (SPAKE2): the code never crosses the network, and a wrong guess learns
  nothing.
- **Relayed connections** pass through your server still encrypted; it
  can't see or change them. A few kinds of session do go through the server
  in the clear to it: see [What the server can and can't see](#what-the-server-can-and-cant-see).
- **Who may connect to a computer** is set on it: paired devices, a
  password, one-time codes, and **Ask Every Time**, where the person at the
  computer chooses Allow, Allow 10 Min, View Only or Deny (see
  [Letting people in](agent.md#letting-people-in)).
- **Your server account** can have [two-step verification](server.md#two-step-verification)
  (authenticator codes, with recovery codes), and
  [Signed-In Devices](server.md#signed-in-devices) in Account lists every
  browser and app signed in as you, to end one or all the others. Taking
  someone's access away ends their sessions at once, and a server restored
  from a backup signs everyone out. Changing your account's email address
  takes your password (a forgotten password is reset through it), and a
  server backup holds no invite, reset link, install link, deploy key or
  share link, so a copy of one lets nobody in with them.
- **Share links** let someone without an account watch one computer, for as
  long as the link lasts and as many opens as you allow; the computer asks
  first unless you turn that off (see [Share links](server.md#share-links)).
- **Signing in to your server** should be over `https://` from anywhere but
  your own network. An address typed with `http://` to anything but this
  computer or a private network (home ranges, Tailscale, single names and
  `.local`) gets a line under it, in the app and on the web console's sign-in,
  setup and invite pages: "Not encrypted: your password and everything after
  it can be read on the way to this server." Signing in still works. A server
  whose HTTPS certificate this device doesn't trust (self-signed, expired, or
  for another name) is said in those words, with what to do: give it a
  certificate from a public authority (Caddy and most reverse proxies get one
  from Let's Encrypt by themselves), or use its `http://` address on your own
  network. The app doesn't offer to trust a certificate by hand.
- **The agent's settings page** answers only on the computer itself, and
  only to its own tray icon's link.
- **Help codes** (Help Someone) work once and for an hour, and guessing is
  limited; the person being helped needs no account, and is asked before
  anyone sees their screen. They can stop any file on its way, from the
  agent's tray menu or the phone. Sharing from the browser is watch-only
  by design: the page can't take control of anything, and it shares only
  the screen or window they pick, until they stop. **Periscope Help** (for
  control on Windows) installs nothing and changes no settings, runs only
  for the one help link it was downloaded with, asks before anyone
  connects, and ends when its window is closed. **Keep Periscope Agent**,
  offered when a browser help session ends, installs nothing unless the
  person chooses it (its install link runs out within the hour), what it
  installs asks every time before anyone connects, and Activity says the
  computer was kept after being helped. The link is appended to
  the program as your server hands it out: a copy carries only that link,
  and it still asks before anyone connects. A helper's session offers
  Connect to it only when your server says it was handed over from the
  person they're watching.
- **Block Keyboard and Mouse** is only for a computer's owner and admins
  (never through a share, never on a computer someone is being helped on),
  an admin can turn it off, and **Ctrl+Alt+Del** at the computer always
  gives them back. It ends when the viewer disconnects, and Activity
  records it.
- **Privacy Mode** is for the same people as Block Keyboard and Mouse, and
  an admin can turn it off. The page at the computer is left out of the
  picture by Windows itself (WDA_EXCLUDEFROMCAPTURE), so only the viewer
  sees the desktop; the keyboard, mouse and speakers there are held.
  **Ctrl+Alt+Del** at the computer always ends it and locks. If it ends any
  other way than the viewer turning it off (they leave, the connection
  doesn't come back, the agent stops or crashes), the computer is locked
  before the page goes. What it changed is written down while it's on, so
  the service, or the agent's next start, puts it back and locks. Activity
  records each start and how it ended.
- **Recordings** ([Record Sessions](server.md#recordings), off to start)
  are seen only by admins and the computer's owner (for what was recorded
  while it was theirs), and deleted only by admins; Activity records each
  play, download, delete and removal by the limits. A computer sends only
  its own recordings, with its own secret, and only while Record Sessions
  is on (or for one made before it was turned off); one computer may hold
  at most half the space recordings may take, counting what's still
  arriving, so it can't push the others' out or fill the disk. The app's
  player gets a link that's asked again as you for each piece: it stops
  10 minutes after the player last used it, after 6 hours, or at once when
  you sign out, are removed, or may no longer see it; the web console uses
  no link. People named in a recording that the server didn't let in itself
  are shown as unconfirmed. On the computer, recordings waiting to be sent
  are readable only by the agent's own account. Privacy Mode sessions are
  recorded with everything the viewer saw.
- **Run Command** (from a computer's page or a selection of computers) is
  only for a computer's owner and admins. The server checks that for every
  computer before anything is sent; someone a computer is shared with, a
  share link, and a computer that's only there for a help session are
  refused, as is any command over 16 KB. Activity records each run before
  it's sent, with how it ended. The agent takes commands only from its own
  server over the connection it signed in with (nothing listens for them),
  never during a help session, and runs them as the account chosen: the
  agent's (SYSTEM on Windows or root on Linux when it's the service) or
  whoever is signed in. Nothing shows at the computer; the agent's log names
  who ran what. An admin turns it off for everyone in **Server > Features >
  Run Command**, and **Allow Run Command** in a computer's agent settings
  turns it off there whatever the server says. See
  [Run Command](server.md#run-command).
- **Remote Printing** sends what's printed to the computer's **Periscope**
  printer to whoever's in control there with files allowed, never to
  someone watching or a guest without files, and tells the person at the
  computer of each printout. A printout goes only to someone viewing the
  session of the account that printed it: on a computer several people
  use at once (Remote Desktop sessions, or several accounts on Linux), one
  person's printout never reaches whoever is viewing another's session,
  and they're told it wasn't printed. In a help session, the person being
  helped prints on purpose and is told of each printout. On Windows its
  port sends each job to the agent on 127.0.0.1, which takes it only from
  Windows' print spooler (the connection's process is
  `System32\spoolsv.exe`); the agent holds that port alone
  (`SO_EXCLUSIVEADDRUSE`), and the printer is paused whenever the agent
  isn't listening (the service stopped or updating, the agent starting),
  so jobs wait in the spooler rather than going to another program that
  took the port. On Linux the CUPS backend hands a job only to a listener
  that is the printing person's own agent or the system service (checked
  by its user id), over a socket in their own runtime folder (or root's).
  **Allow Remote Printing** off removes the printer where the agent
  installed it, refuses printouts otherwise, and lets go of any waiting.
  See [Remote Printing](agent.md#remote-printing).
- **A printout is untrusted.** CUPS doesn't vouch for the account a job
  says it's from (`lp -U` names anyone), and on Windows anyone signed in
  may print to the printer, so anyone on the computer can send a PDF to
  whoever is in control there. Viewers treat every printout as coming from
  a stranger: it must be a PDF from its first byte; its name is cleaned
  on the viewer's side, whatever the computer said (always ending `.pdf`,
  without characters that hide or reorder text, never a Windows device
  name such as `CON`); and Periscope never reads the PDF itself. Android
  hands it to the system's print service as it is; the Windows and Linux
  app opens it in the system's own PDF app (on Windows marked as from the
  Internet zone, so PDF apps that sandbox such files do); the browser
  viewer opens it in the browser's PDF viewer. The app writes printouts to
  a folder of the session's own that only your account can open, and
  deletes it after the session.
- **Port Forwarding** (an agent session's More, in the app) is only for a
  computer's owner and admins, as the server says when they connect, never
  in a help session, for a share or for someone connecting straight to the
  agent. The ports open on 127.0.0.1 of the device only. The agent checks
  every target by the addresses its name has at the computer: the computer
  itself unless **Allow Forwarding to Other Computers** is on there (it's off
  by default), never every address, broadcast, multicast, link-local, a
  cloud's metadata address, the agent's own port or the Periscope server
  it's joined to, and nothing at all with **Allow Port Forwarding** off.
  Each viewer has 32 forwards and 256 connections at most. The settings
  page never takes the agent's own connections as an administrator's.
  Activity records each forward started and stopped, with the addresses
  it reached. See
  [Port Forwarding](agent.md#port-forwarding).
- **Lock on Disconnect** locks the computer when the last person
  controlling it leaves (see [Lock on Disconnect](agent.md#lock-on-disconnect)).
- **Several people on one computer** (see [Together](browser.md#together)):
  joining someone gets nobody in who couldn't connect anyway. A newcomer
  comes in the way any connection does (paired, the password, a code, the
  server's word, or allowed at the computer), and Join only means they watch
  beside whoever's there. Up to 6 people at once. One person is in control;
  everyone else's mouse, keyboard, files and clipboard are dropped at the
  computer itself, whatever their app or page sends. Anyone who may control
  the computer can ask for control; it's given by whoever has it, or taken
  without asking only by the computer's owner or an admin (or by anyone
  when nobody's in control). Whoever's in control, the owner and admins can
  remove someone, never an owner or admin unless they're one themselves; a
  removed viewer isn't let back by itself, only when its person reconnects,
  and then watching. A share link's guest and a watch-only share only ever
  watch. The person at the computer always wins: their own mouse or
  keyboard pauses the input from afar (Windows and X11; Wayland can't tell
  the two apart). Joining, control changing hands and removals are in
  Activity.
- **Invite a Helper** (a help session on a Windows or Linux computer) asks
  the person being helped before the new helper sees anything, the same as
  for the first helper: an invite never lets anyone in silently. The
  Periscope app looks an invite up before using it (its computer's
  certificate fingerprint, to check the computer answering by, without its
  addresses or other details); looking doesn't use it up, only connecting
  does. The link
  works once, for 15 minutes, only for someone signed in to your server
  (claimed by the first to connect with it, so two opening it at once
  can't both get in), and afterwards only for the one who used it (to reconnect, while the help
  session lasts). Only a helper in the session or an admin can make one,
  never a helper who came in through an invite. Making one, using it and
  **Hand Over** are in Activity. A phone or a browser being helped takes one
  helper at a time, and has no invites.
- **Session Reports** of help sessions hold the chat, the files' names and
  sizes, how often the clipboard was used (never what was in it) and the
  agent's log for that session. Only the helpers who were in it and admins
  see one, and it's deleted after 90 days. The person being helped is told
  before each helper connects that a report goes to the helper's server.
  See [Session Reports](server.md#session-reports).
- **Export Activity** gives a file of only what that person may see in
  Activity: an admin everything, a computer's owner that computer's
  History. Treat the file as you would the log itself: it names people,
  computers and addresses. See [Export Activity](server.md#export-activity).

## What the server can and can't see

Your server is yours, but it helps to know what passes through it.

- **The Periscope app to a computer's agent, direct or through the
  server's relay:** nothing. The session is encrypted between the two ends,
  each checks the other's identity, and the relay only passes packets it
  can't read.
- **A browser to a computer's agent, direct or through the relay:** the
  same, with one difference worth knowing: the viewer page itself comes
  from your server, so it rests on trusting that server.
- **A browser that can't connect either way** (a network that blocks
  WebRTC, or a server reached only through an HTTPS tunnel with its relay
  off): the server connects to the computer itself and passes the picture
  and your input to the browser over HTTPS. The server can see that
  session. The viewer says so when it starts, and Session Info shows
  "Through the server, encrypted (TLS)".
- **The web terminal, and Remote Desktop and VNC in the web console:** the
  server makes the SSH, RDP or VNC connection for the browser, so it sees
  the session and the password typed for it (it keeps neither).
- **Who may connect:** the server vouches for each viewer to the agent. A
  computer set to Connect Right Away lets in whoever the server sends, so
  whoever controls the server can reach it; **Ask Every Time** puts a person
  at the computer in the way of that.

## What Periscope Contacts Outside Your Server

Periscope has no telemetry, no analytics and no crash reporting, and no
account with anyone but your own server. These are the only things it
contacts that aren't yours:

- **Public address services (STUN).** In a session through a Periscope
  Server, each end asks a public address service what its own address looks
  like from the internet, so the two can connect directly across it. By
  default those are Cloudflare's (`stun.cloudflare.com:3478`) and Google's
  (`stun.l.google.com:19302`). The service sees the address the question
  came from, and nothing of the session. `PERISCOPE_STUN` on the server
  names your own services instead, or `off` for none (see
  [Settings from the environment](server.md#settings-from-the-environment)):
  the agent, the browser viewer, the Periscope app and a phone or browser
  being helped all follow it. The app learns the server's services with its
  list of computers; signed in to a server older than this release, which
  doesn't name them, it still asks the two default services (unless it's
  started with `PERISCOPE_STUN=off` in its own environment, which Linux and
  Windows allow and Android doesn't), so update the server first. With
  none, the two ends connect directly only where they can already reach
  each other, and otherwise through your relay. A session straight to an
  agent, with no server, asks none.
- **GitHub, for the app's updates.** The app asks GitHub
  (`api.github.com`) for Periscope's releases, at every launch by default,
  and downloads an update from GitHub when you press **Download &
  Install**. Turning **Automatic Update Checks** off in **Settings >
  About** stops the checks; **Check for Updates** then asks only when
  pressed. See [Updates](updates.md).
- **GitHub, for the two Windows drivers.** Only when an admin presses
  **Install** or **Update** for **Controller Support** or **Virtual
  Display** on a computer's page: the agent on that Windows computer
  downloads the driver from its project's GitHub release and checks it
  against a SHA-256 checksum built into the agent before running it. See
  [Drivers on Windows](agent.md#drivers-on-windows).
- **Tailscale, if you give the app a token.** **Find Hosts > Tailscale**
  with an **API Access Token** asks Tailscale's API (`api.tailscale.com`)
  for your devices. Without a token nothing is asked.

Everything else goes where you point it: the hosts and servers you add, and
on the server the mail server, alert webhook and single sign-on provider an
admin sets up. Agents get their updates from your server, not from GitHub,
and the web console and browser viewer load everything from your server.
The links under Support (GitHub, Ko-fi, the docs) open in your browser when
you press them.

## App lock

**Settings > Security > Lock Periscope** asks for a PIN (and, if you like,
your fingerprint or face) to open the app. **Lock After** chooses how long it
can be in the background first: immediately, 1, 5 or 15 minutes, and **Lock
Now** locks it at once. On a
computer (Linux, Windows), where the window can stay open all day, it
also locks after that long with no key or mouse input in Periscope's window
(a minute at least, for Immediately); using a remote computer through the
app counts as input, with the mouse captured or the system keys taken too.
Open sessions keep running while it's locked, but nothing you do reaches
them: a captured mouse is let go and the system keys go back to this
computer, until you capture the mouse or click the remote desktop again
after unlocking. On Android 13 and later Recent Apps shows no picture of
it. The wait after five
wrong PINs counts on a clock that setting the system's time forward doesn't
move.

The PIN's hash is in the system keychain. When the keychain can't be read
(locked, or not started yet), Periscope stays locked and says so; a PIN tried
then doesn't count as wrong. Unlock or start the keychain and try again.

A forgotten PIN can't be recovered. The only way back in is **Erase
Everything**, which removes all of Periscope's data from the device.

## Sync passphrase

The passphrase that locks your synced connections can be made for you:
**Generate a Strong One** in the sync passphrase box makes a 25-character key
(about 125 bits, no look-alike characters) to write down or keep in a password
manager. **Account > Synced Connections > Sync Passphrase** shows the one this device
holds, to copy, save to a file, or type on another device. Nobody, the server's
admins included, can reset it: without it the synced connections can't be opened
(the hosts you still have on a device are untouched).

## Backup and restore

**Settings > Backup and Import > Save a Backup File** saves your hosts, and
if you choose, their passwords, SSH keys and settings, to one file. Backups
are **always encrypted** with a password you pick (a list of hosts is a map of
your machines). Keep that password safe: nobody can open the backup without
it, including you.

**On the server.** Signed in to a Periscope Server, **Synced Connections >
Sync to the Server** keeps the same encrypted copy there (locked with a **sync passphrase** you
choose, which the server and its admins never see), **Restore from the Server**
brings back the latest or one of the last five versions, and **Delete from the
Server** removes them (and stops syncing on every device, so none puts them
back). **Change Sync Passphrase** re-encrypts what's kept with a new one and
the other devices ask for it; Sync to the Server never changes it silently. A
new phone signs in, then restores.

**Keep in Sync Automatically** does that for you: after a change (a few
seconds later), when the app opens or comes back, and every ten minutes, the
app pulls what the server has, merges it with what's on the device and
pushes the result. It merges host by host: a host added, edited or deleted on
one device goes to the others, a delete holds unless another device edited that
host, and a host edited on two devices keeps the server's and asks you:
Account > Synced Connections shows "N Changes to Review", with what differs, and
you use this device's, use the server's, or keep both (this device's as "(this device)"). By default it carries hosts, their saved
passwords, SSH keys and snippets (you choose whether passwords and keys go);
a device that doesn't sync passwords and keys leaves the ones on the server as
they are for the others; the app's look, wake, session and terminal settings follow you too, the newest
choice winning (Sync App Settings, on by default; text size, where files are saved, the app
lock and the signed-in account stay per device). See [the server's
guide](server.md#syncing-connections).

**Restore a Backup File** brings the hosts in on this or another device,
alongside what's there or replacing it. A file saved by a newer Periscope
says to update the app first, before asking for its password. The app lock is never included.

## Reporting a vulnerability

Please report it privately, not in a public issue: open the repository's
**Security** tab on GitHub and choose **Report a vulnerability**
([SECURITY.md](https://github.com/TraceApps/periscope/security/policy)
says what's in scope). Say what an
attacker can do, what they need (an account, a role, a setting), the version,
and the steps to reproduce. The fix goes into the next release, with an
advisory that credits you unless you'd rather not be named.
