# SSH Terminal

SSH hosts open a full terminal: colors, mouse support for programs like
`htop` and `vim`, 8,000 lines of scrollback, and text you can pinch to
resize (the size sticks).

While it connects, the connecting page shows each step, a hint if it's slow,
and **Cancel**. If the connection drops (not when you `exit`), it signs in
again by itself, up to three times, 2, 4 then 8 seconds apart, with the
terminal and its scrollback kept and a note counting down (**Reconnect Now**,
or **Cancel** to stop). A password you typed (not saved) is kept in memory
until the terminal closes or the app locks, so the tries don't ask for it
again; it's never saved. After the third try, or after an exit, a bar over the
terminal says so with **Reconnect**. The terminal stays on screen under it,
so what it last printed can still be read, scrolled and copied, and
Reconnect carries on in the same terminal with the scrollback above the new
shell. The web console's terminal does the same.

## Signing in with a key

Keys sign you in without a password and can't be guessed. Under
**Settings > Security > SSH Keys**:

- **Generate Key** makes a new one on this device, or **Import Key** brings
  in one you have (a passphrase is asked once, then the keychain keeps it).
- **Install on Host** adds the public key to a host's `authorized_keys` for
  you, or **Copy Public Key** to add it yourself.

Then pick the key in the host's settings. Periscope offers it first, then
your other saved keys, as `ssh` does, and only then asks for the password,
so a server that takes only keys lets you in even when the key isn't
chosen.

The first time you connect, Periscope asks **Trust This Host?** with the
server's host key fingerprint (in groups of four, to compare by eye) and
**Trust and Connect**. A changed key gets **Host Key Changed**, with the key
trusted before beside the one now; **Disconnect** is the main button and
**Trust New Key** is in red. The web console asks the same way. Trusted keys
are under **Settings > Security > Trusted Servers** (SSH Host Keys), each
with **Forget**; trusting a key in the app or the web console trusts it on
the other too.

## Verification codes

A server that asks for more at sign-in, such as a code from an authenticator
app or Duo, gets a prompt for it. Where it asks for the password that way,
the saved one is used, so only the code is left to type.

## Forwarding your keys (agent forwarding)

Turn on **Forward SSH Agent** in an SSH host's settings to lend it your
Periscope keys while you're connected, as `ssh -A` does. Programs there, such
as `git pull` from GitHub or `ssh` to the next machine, can then sign in with
your keys, but the keys themselves never leave this device. `ssh-add -l` on
the host lists them by their names in Periscope, and each time the host signs
with one, a note says which.

Only turn it on for machines you trust: while you're connected, anyone with
admin rights there can use your keys (though not copy them). It's off unless
you turn it on.

## The key bar

On a touch screen, a bar above the keyboard has Esc, Tab, sticky **Ctrl**
and **Alt**, **Snippets**, the arrows, `| / ~ - $ *`, Home, End, Page Up
and Page Down. It hides itself when a hardware keyboard is connected, and
**Settings > Touch and Input > Special Keys** turns it off.
Ctrl and Alt apply to the next key, an arrow included (Ctrl with the left
arrow goes back a word); a paste or a snippet goes as it is.

## Copy and paste

With a keyboard, **Ctrl+Shift+C** (or **Ctrl+Insert**) copies what's
selected, **Ctrl+Shift+V** (or **Shift+Insert**) pastes and **Ctrl+Shift+A**
selects everything, as in desktop terminals; on a Mac or iPad keyboard it's
**Command+C**, **Command+V** and **Command+A**. Every other key goes to the
host: Ctrl+C interrupts, Ctrl+A is the start of the line (and tmux or
screen's prefix), Ctrl+V is the shell's own. On Windows too, Ctrl+C
interrupts even with text selected, as in Linux terminals: copy with
Ctrl+Shift+C or Ctrl+Insert. The web console's terminal has the same
keys (a browser may ask before it lets a page read the clipboard).

## The terminal's toolbar

A row under the title bar has **A−** and **A+** (Smaller Text and Larger
Text), the **Color Scheme** (Periscope, Midnight, Solarized Dark, Solarized
Light, Gruvbox, Nord or Paper), **Copy Selection**, **Paste** and
**Clear**. The title bar has Find, Snippets, Browse Files and
[Power](wake.md#sleep-restart-and-shut-down) (under **More** on a phone).
**Settings > Terminal** keeps the snippets, the color scheme and the text
size for every terminal.

## Finding text

The search button (in the **More** menu on a phone), or **Ctrl+Shift+F** with a
keyboard, opens a find bar over the terminal. It searches everything the
terminal still holds, scrollback included, and starts at the newest match.
**Enter** or the up arrow goes to older matches, **Shift+Enter** or the down
arrow to newer ones, and **Esc** closes it. It counts the matches ("3 of 12",
or No Matches), and **Match Case** (the Aa button) finds only the same
capitals. Output that arrives while it's open is searched too.

## Snippets

Save commands you type often under **Settings > Terminal > Snippets**, then
send one from the terminal's **Snippets** button (or the key bar's).
**Run It** presses Enter after the command; off, it's left at the prompt to
finish. Deleting a snippet says so
("Logs deleted.", for a snippet named Logs) with **Undo** for a few seconds, in the app and the web
console.

## Files

The folder button in the terminal opens the [file browser](files.md) at the
folder you're in.

## Port forwards

To reach a port on a computer with Periscope Agent, no SSH is needed: use
**More > Port Forwarding** in its session (see
[Port Forwarding](agent.md#port-forwarding)).

From an SSH host's menu, **Port Forwards** sets up tunnels. Each is started
from that list and keeps running while Periscope is open, whatever screen
it's on (on Android a notification names what's open, with **Disconnect
All**), all of a host's over one SSH connection. They listen on this device
only (127.0.0.1), never the network around it; **Copy Address** copies where
one listens. The host's card counts the forwards running.

| Kind | Like | What it does |
| --- | --- | --- |
| Local | `ssh -L` | A port on this device reaches something from the server's side |
| Remote | `ssh -R` | A port on the server reaches something on this side |
| SOCKS | `ssh -D` | A proxy on this device that goes out through the server |

**Target Host** is a name or address only: no `http://`, path or spaces, and
the port goes in **Target Port** (an IPv6 address in brackets when it has
one); the form says so before saving. An exact copy of another forward is
refused, and a port below 1024 on this device says first that it needs
administrator rights (on Linux and Android). Editing a forward that's running
keeps it running, started again with the changes.

## Connecting through another SSH host

Any host can connect **through an SSH host** (Edit Host > Network >
Connect Through), for servers that only listen on localhost or sit behind a
bastion, as OpenSSH's `ProxyJump` does. SSH terminals, the file browser, and
RDP and VNC desktops all go that way. The SSH host can have its own Connect
Through, for a chain of them. Connect Through, port forwards and agent
forwarding are the app's: the web console's terminal and desktops connect
from the server straight to the host's address, and ask for the password or
key each time.
