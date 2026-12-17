# Wake-on-LAN

Periscope can wake a machine that's asleep, then connect once it's up.
**Wake Before Connecting** (Settings > Wake, on by default) does it
automatically when you open an asleep host that Periscope can wake.

**Wake-on-LAN** (the lightning button on Computers, in the app and the web
console alike) lists what you can wake, each with **Wake** (and **Online**
once it answers), including your server's computers, and saved hosts that
still need a MAC address, with **Add MAC** and how to find one.

## While it wakes

Every wake shows the same dialog, in the app and the web console: **Waking
Desk** with a beacon while it waits, which way the wake went ("Sent through
Router."), and how many wakes have gone and for how long, since the wake is
sent again every 15 seconds while it waits. Once the machine answers it
says **Desk Is Awake**, with **Connect**; a Wake and Connect goes on and
connects by itself. After two minutes with no answer it says **Desk Did Not
Answer**, with what to check and **Keep Trying**. **Details** shows each
step the wake took (with **Copy**, for a bug report), and **Connect Anyway**
connects without waiting. Closing the dialog while it waits doesn't stop
watching: the card says it's waking, and a note says when it's up (with
**Connect**) or that it hasn't answered (with **Wake Again**).

**Confirm Before Waking** (Settings > Wake, off by default) asks before
every wake, for those who want each one to be deliberate.

A Windows computer woken this way shows its screen: Windows leaves the
display off and the session locked without its lock screen, so the agent
turns the display on when it needs to, and keeps the computer awake while
it's watched. It's also back online sooner after a sleep: the agent tries
the server every second for half a minute while the network comes back.

## Getting the machine ready

The machine has to be set up to wake from the network, once:

- **In its firmware (BIOS/UEFI)**: turn on wake from PCI-E or the network
  card, and turn off deep power saving (often called *ErP*).
- **Windows**: in Device Manager, the network adapter's *Power Management*
  tab: allow it to wake the computer, and only with a magic packet.
- **Linux**: enable wake-on-LAN on the network card. With NetworkManager:
  `nmcli connection modify "<connection>" 802-3-ethernet.wake-on-lan magic`.

Wake-on-LAN works from **sleep** (suspend) on almost every PC, and from
**off** on many desktops. Wired connections are the reliable ones.

## MAC addresses

Waking needs the machine's MAC address. Periscope finds it on its own
wherever it can, the first time the machine answers:

- **Windows PCs** tell it directly.
- **Linux machines** do if Avahi announces them
  (`publish-workstation=yes` in `/etc/avahi/avahi-daemon.conf`).
- **Any machine with a saved SSH host** (the machine itself, or another on
  its network such as your router) can look it up.
- On a computer, Periscope also reads its own network table.

A MAC found for one host is shared with every other host for the same
machine.

A computer with Periscope Agent tells your server its network cards, its
wired card even before its link is up. The server remembers every card a
computer has had for six months (and the address it had there, for a
month), so a computer that was briefly on Wi-Fi alone, just after waking
say, is still woken on its wired card, the one that wakes it. If none of these works, **Set Up Wake-on-LAN** in the host's menu
walks you through finding and entering it.

## Waking from away

A wake message is a broadcast, and broadcasts don't cross networks or VPNs.
So to wake a machine from elsewhere (over Tailscale, say), Periscope sends the
packet through a machine already on that network, usually your router.

Set it up once in **Account > Your Data > Wake Routers** (signed in to a
server; without one, **Settings > Wake > Wake Routers**): turn on SSH on the
router (on ASUS: Administration > System), then **Add Your Router**. After
that, every machine on its network wakes through it, and Periscope looks up
their addresses through it too, with no per-host setup. A single machine can
still override this with **Wake Through** in its own settings.

### Several routers, VLANs and other places

Add a router for each place you have machines (home, an office, a cabin):
**Add Router** again. Periscope reads from each router the networks it has
an interface on, so each machine wakes through the router on its own
network. A machine on none of them, or whose address isn't known, wakes
through the first router; **Make Default** in a router's menu changes which
one that is.

A router with a VLAN per network (a guest network, IoT, a lab) sends the
packet out the side the machine is on, so machines on every VLAN wake, not
just those on the main network.

A router's menu also has **Detect Networks**, to read them again after
changing its setup, and **Edit Networks**, to list them by hand (one per
line, like `198.51.100.0/24`).

A router can only wake machines at its own place: two sites joined by a VPN
still each need their own router, since the wake message can't cross the
VPN.

A computer with the Periscope agent has **Wake Through** on its Computer page
(the web console's computer page too, the same choice): pick one of your SSH
hosts on its network and its wakes go through that host first. When that host
is saved on this device, the app signs in to it and sends the wake from there
itself; otherwise the server does, asking for the host's sign-in.

Signed in to a Periscope server (with Sync App Settings on), the routers are
kept with your account, under **Account > Your Data** in the app and the web
console alike (the app's **Settings > Wake** links there): every device you
sign in on and the web console share the same list, and the web console wakes
through them too. **Confirm Before Waking** is each device's or browser's own,
under **Settings > Wake**.

When the server wakes a computer, a Wake Through comes first: the
computer's own, or the one on the same machine saved as a host (matched by
its MAC), as the app does. Otherwise it goes by the address the computer
wakes at (its wired one, when it has one), not every address it has: a
desktop on Wi-Fi beside the server but wired to another network wakes on the
wired one. The server and your computers with the agent broadcast on any
network they share with it, but only reaching the network it wakes on is
enough; otherwise a Wake Router for it goes next, and failing that, the
server sends to that network's broadcast address and straight to the
computer's address. Those last two often don't get through a router to a
sleeping computer, so a Wake Router or a Wake Through is the dependable way
to wake a computer on another network. (Saved hosts and Wake Routers reach
the server only with the web terminal on.)

## Shortcuts

- **Quick Settings tile** (Android): wakes a chosen host without opening the
  app. Set it up under Settings > Wake.
- **Wake** on a host's menu, and on the home screen shortcuts.
- **Home screen widget** (Android): long-press the home screen, choose
  **Widgets**, and drag **Periscope** out. It lists your hosts (favorites
  first) with a dot for whether each is up. Tap one to connect, or its bolt
  to wake it without opening the app. It checks again every half hour, when
  the app checks, or when you tap its refresh button. Resize it for more
  rows.

## Sleep, restart and shut down

**Power** in a host's menu (and in a session's menu, or an SSH terminal's
title bar, under **...** on a phone) puts the machine to sleep, restarts it
or shuts it down.

**A computer on your Periscope Server** (one that runs Periscope Agent) is
asked through its own agent, with no SSH host: **Power** in its card's menu
and on its page, in the app and the web console, for its owner and admins.
The computer must be online. An agent that runs as the service can always do
it. One that runs as the person signed in there asks the system as that
person would, and the system may say no (someone else is signed in too, or
it would ask for a password); Periscope then says so, and that installing
the agent as the service would allow it. An agent from before this says to
update it first (a service one still restarts). Each one is recorded in
Activity ("Jay put Desk to sleep"). A computer that drops off the server
before its agent answers was asked, but whether it is going isn't known (its
network may only have dropped): Periscope says "Sleep was asked; Desk went
offline before answering." and leaves your sessions to it as they are. A
computer put to sleep reads **Asleep** where it can be woken, and **Wake**
brings it back. While a computer is offline, or its agent too old, Power
falls back to a saved SSH host at the computer's own address on its network
(the one Wake uses), as below, when you have one. Never one at the server's
address: that is the server's machine.

### Restart and Reconnect

**Restart** on one of your server's computers keeps you connected. A session
to it (in the app, the browser viewer or the web console) stays open on a
**Restarting Desk** page instead of closing: a turning ring, how long it's
been, and three steps, **Shutting down**, **Starting up** and **Connecting
again**, with **Stop Waiting** to leave it. Once the computer is back, the
session connects again by itself, to the sign-in screen if nobody has signed
in yet (the agent installed as the service is there before anyone signs in).
While its agent is still starting it tries again every few seconds; if the
computer answers with a definite end (someone else is using it, it turns you
away, nobody answers in time), that end shows with its own buttons, such as
**Connect Here**, rather than the Restarting page trying on.
This is for every session that was on the computer, not only the one that
asked: a session that drops because the computer is restarting (from
another device, or from its card) shows the same page. In a session, the
Restart tile says **You stay connected.** and the panel says that Sleep and
Shut Down close open sessions first, while after a restart they come back by
themselves.

Periscope knows a new start from the old one still going down: the agent
tells the server which start of the computer it is on, so a computer that
reconnects for a moment as it shuts down isn't taken for one that's back.
It waits up to 5 minutes. After that the session says **Desk hasn't come
back after 5 minutes.** with **Reconnect**. On its card and page in the app
and the web console the same restart shows as it goes ("Restarting:
Starting up", the steps and the time on its page), then **Desk is back.**
with **Connect** (or, if the server has stopped watching and the computer
isn't online, that it hasn't come back). An agent from before this restarts the computer as before
and is waited for the same way, by it going offline and coming back.

### Restart in Safe Mode

A Windows computer with Periscope Agent installed as the service (the
default on Windows) also has **Restart in Safe Mode** in Power, in the app,
the web console and the browser viewer. Windows starts in Safe Mode with
Networking, only what it needs, which is how you fix a driver or a program
that stops it starting normally. It's once: the next restart is normal again,
and the agent clears the setting the moment it starts in Safe Mode, before
anything else, so a computer can't get stuck restarting into Safe Mode. Before
it goes, Periscope asks, and says what to expect: **sign in with your
password** (a PIN doesn't work in Safe Mode), and **Wi-Fi may not work**, so a
wired connection is safest.

You come back to it as after any restart, at Windows' sign-in screen. While
it's in Safe Mode a **Safe Mode** chip shows in the session's bar and on its
card and page, and Power offers **Restart Normally** in place of Restart; on
its page and in the session the chip opens Power, for those who may use it.
Restart in Safe Mode is recorded in Activity ("Jay restarted Desk in Safe
Mode"). It isn't offered for the agent installed for one person (Windows
doesn't start it in Safe Mode), on Linux (which has no Safe Mode) or on a
Mac. See [Troubleshooting](troubleshooting.md#restart-and-safe-mode).

**A saved host** signs in over SSH: the host itself when it's an SSH host, otherwise a
saved SSH host for the same machine (at the same address, and not one
whose key says it's another machine behind the same router). With neither, the panel offers **Add
SSH Host**. Open sessions to the machine close once it has accepted (not
before: a sign-in that fails leaves them as they were). Restart and Shut
Down ask before going ahead; Sleep doesn't, since Wake brings it back.
The panel stays open while it asks, and if the machine doesn't accept, says
why (what its system said) with **Close** and **Try Again**, in the app and
the web console alike.

Periscope tries the machine's own way (`systemctl`, `pmset`, `shutdown`
and the like) as you first, then with `sudo` if that needs no password.
When it does, Periscope tries your SSH host's saved password, then asks.
The password is used once and never saved.

To sleep a Linux machine without the password prompt, allow it once in
sudoers (`sudo visudo`), with your own username:

```
jay ALL=(root) NOPASSWD: /usr/bin/systemctl suspend
```

Routers only offer **Restart**, and NAS boxes **Restart** and **Shut
Down**. On Windows, the OpenSSH server must be on. **Sleep** asks Windows for
sleep itself, not hibernation, and keeps the wake events Wake-on-LAN relies
on; when Windows won't sleep (some laptops with Modern Standby), Periscope
says so rather than reporting it done. Some machines can wake from sleep
but not from off, so **Sleep** is the one to use with Wake-on-LAN.
