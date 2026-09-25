# Wake-on-LAN

Periscope can wake a machine that's asleep, then connect once it's up.
**Wake Before Connecting** (Settings > Connections, on by default) does it
automatically when you open an asleep host that Periscope can wake.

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
- **Any machine with a saved SSH login** (the machine itself, or another on
  its network such as your router) can look it up.
- On a computer, Periscope also reads its own network table.

A MAC found for one host is shared with every other host for the same
machine. If none of these works, **Set Up Wake-on-LAN** in the host's menu
walks you through finding and entering it.

## Waking from away

A wake-up packet is a broadcast, and broadcasts don't cross networks or VPNs.
So to wake a machine from elsewhere (over Tailscale, say), Periscope sends the
packet through a machine already on that network, usually your router.

Set it up once in **Settings > Connections > Router**: turn on SSH on the
router (on ASUS: Administration > System), then **Add your router**. After
that, every machine on its network wakes through it, and Periscope looks up
their addresses through it too, with no per-host setup. A single machine can
still override this with **Wake Through** in its own settings.

## Shortcuts

- **Quick Settings tile** (Android): wakes a chosen host without opening the
  app. Set it up under Settings > Connections.
- **Wake** on a host's menu, and on the home screen shortcuts.
