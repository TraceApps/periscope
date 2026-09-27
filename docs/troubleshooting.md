# Troubleshooting

## Sending a log

Most problems are quickest to solve from a log:

1. **Settings > About > Diagnostics**, turn on **Diagnostic Logging**.
2. Make the problem happen again.
3. Back in Diagnostics, **Share Log** (by email, message or any app),
   **Copy Log**, or **Save Log**.

The log records each step of every connection. It holds host addresses but
never passwords or keys, stays on your device until you share it, and is
cleared when Periscope closes.

## RDP

**Connecting to a KDE (krdp) machine gets stuck before the desktop
appears.** krdp can wait for something from the client before it starts
drawing, especially when the machine's screens are asleep. Periscope nudges
it automatically; if it still sticks, move a finger on the screen, or back
out and connect again.

**"Refused the sign-in" with KDE.** Set **Authentication** to **TLS Only**
in Edit Host, and check the username and password set in KDE's Remote
Desktop settings.

**Windows says the credentials didn't work.** Set **Authentication** to
**NLA / CredSSP**. For a Microsoft account, sign in with its email address
and the account password, not the PIN.

## VNC

**A Mac says it needs a username.** Enter the Mac's own username and
password in Edit Host. See [VNC and Macs](vnc.md).

**"Asks for a kind of sign-in Periscope doesn't support."** Some servers
only offer encrypted types (VeNCrypt, RealVNC's). Set a plain VNC password
on the server, or connect through SSH (Edit Host > Network).

## Wake-on-LAN

**Nothing happens when I wake it.** Check the machine's firmware and network
card settings in [Wake-on-LAN](wake.md). From outside its network, a
**Wake Through** host is needed.

**Periscope can't find the MAC address.** See the list of ways it looks, in
[Wake-on-LAN](wake.md#mac-addresses); **Set Up Wake-on-LAN** lets you enter
it.

## Files

**"This host does not offer file access."** The machine needs SSH (and its
SFTP part) turned on. See [Files](files.md#file-browser).

**On Linux, files copied on a Windows remote don't paste in my file
manager.** Pasting them straight in needs FUSE, which almost every desktop
has (the `fuse3` package). Without it, Periscope offers to **Save** the
copied files instead. **Share Clipboard** must also be on.
