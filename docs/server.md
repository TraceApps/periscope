# Periscope Server

Periscope Server is your own remote access hub: one Docker container on a
machine you own. It keeps the list of computers and the people who may
reach them, hands out install links, and brokers every connection, relaying
it only when the device and the computer can't reach each other directly.
Its web page is also a full [browser viewer](browser.md).

Connections from the app are encrypted end to end between the device and
the computer, and relayed ones pass through the server still encrypted, so
it never sees them. A few browser paths do go through it:
[what the server can and can't see](security.md#what-the-server-can-and-cant-see).

## Running it

You need a machine that's always on (a mini PC or a NAS is plenty), a way
to reach it over HTTPS from outside (a Cloudflare Tunnel, or any reverse
proxy with a certificate), and one UDP port forwarded on your router for
the relay.

The image is published to two registries with the same tags:
`ghcr.io/traceapps/periscope-server` (primary) and `traceapps/periscope-server`
on [Docker Hub](https://hub.docker.com/r/traceapps/periscope-server) (mirror).
Use whichever suits your setup.

The short version, with a `compose.yml` and a `.env` beside it:

```yaml
services:
  periscope:
    image: ghcr.io/traceapps/periscope-server:dev
    container_name: periscope
    restart: unless-stopped
    ports:
      - "28740:28740"      # web page, the app, the agents (HTTPS via your proxy)
      - "28740:28740/udp"  # the relay
    environment:
      PUID: 1000
      PGID: 1000
      PERISCOPE_PUBLIC_URL: ${PERISCOPE_PUBLIC_URL}
      PERISCOPE_RELAY_ADDRESS: ${PERISCOPE_RELAY_ADDRESS}
    volumes:
      - periscope-data:/data
volumes:
  periscope-data:
```

This passes the container only the two settings it needs. For anything from
the table below (single sign-on, email, backups), list it under
`environment:` the same way, or add `env_file: .env` to the service; a
variable that's only in `.env` doesn't reach the server otherwise. The full
[`compose.yml`](https://github.com/TraceApps/periscope/blob/dev/rust/crates/periscope-server/compose.yml)
lists the usual ones, and
[`.env.example`](https://github.com/TraceApps/periscope/blob/dev/rust/crates/periscope-server/.env.example)
is the `.env` to start from.

```sh
PERISCOPE_PUBLIC_URL=https://periscope.example.com
PERISCOPE_RELAY_ADDRESS=yourname.example.net:28740
```

- `PERISCOPE_PUBLIC_URL` is the address people open.
- `PERISCOPE_RELAY_ADDRESS` is how the relay is reached from outside: your
  home's address (a dynamic DNS name is best) and the forwarded UDP port. Set
  it to `off` until you forward one; connections then work wherever the two
  ends can reach each other directly.
- `PUID` and `PGID` are who owns the data folder and who the server runs as.

The step-by-step guide, with the tunnel, the router and every setting, is
[Running Periscope Server](https://github.com/TraceApps/periscope/blob/dev/rust/crates/periscope-server/DEPLOY.md).

### Behind a reverse proxy

A Cloudflare Tunnel needs nothing more. Behind your own reverse proxy, two
things matter: WebSockets must be passed on (the agents, the web terminal and
the app's way through the server all use them; without the `Upgrade` headers
your computers never come online), and long-lived connections must not be
cut after a minute. The relay is UDP and never goes through the proxy.

Caddy passes WebSockets on by itself:

```caddy
periscope.example.com {
    reverse_proxy 127.0.0.1:28740
}
```

nginx needs the headers spelled out:

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 443 ssl;
    server_name periscope.example.com;
    # ssl_certificate and ssl_certificate_key as for your other sites

    location / {
        proxy_pass http://127.0.0.1:28740;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        # Sessions and terminals stay open for hours.
        proxy_read_timeout 1d;
        proxy_send_timeout 1d;
        # Uploads and backups to restore: the server sets its own limits.
        client_max_body_size 0;
        proxy_request_buffering off;
    }
}
```

With a proxy in front of a tunnel, or nothing in front at all, set
`PERISCOPE_TRUSTED_PROXIES` (see the [table](#settings-from-the-environment)).

### Checking it's running

The image checks itself: `docker ps` shows the container as healthy once
the server answers (it's given two minutes to start, for a database
upgrade or a restore). The check is `periscope-server health`, which asks
the server on the same machine and exits 0 if it answers, 1 if not; it's
built into the image, so nothing needs adding to `compose.yml`.

### No login page in front of it

Don't put a login page in front of Periscope Server: Cloudflare Access,
Authelia or Authentik as forward auth, or basic auth at your reverse proxy.
Most of what reaches the server can't get past that page:

- the agents on your computers, which connect to `/api/agent`;
- the Periscope app, which signs in to the server itself and sends its own
  sign-in with every request;
- people you send a link to, who have no account with your proxy: Help
  Someone (`/help`), share links (`/share/`), invites and password resets
  (`/invite/`, `/reset/`), and install links (`/join/`, which download the
  agent from `/downloads/`).

Each of those gets the proxy's sign-in page instead of Periscope. Leaving
their paths open means leaving `/api/` open, which is nearly the whole
server, so the proxy's login would add nothing.

Periscope guards its own door: its sign-in, two-step verification, and
wrong tries held back (see [Security](#security)). To sign in with the
account you already have in Authelia, Authentik or Keycloak, add it under
[Single sign-on](#single-sign-on) instead.

## Settings from the environment

Everything here is optional except the first two, and works from a `.env`
beside the compose file, as long as the compose file passes it on (see
above; `rust/crates/periscope-server/.env.example` has the usual ones, and the table below has every one). Anything set in the environment wins over the web page's
Server settings, which then show it locked; take the variable away and the
setting is yours to change again.

| Variable | What it does |
|---|---|
| `PERISCOPE_PUBLIC_URL` | The address people open. |
| `PERISCOPE_RELAY_ADDRESS` | The relay's address and UDP port from outside, or `off` (behind a Cloudflare Tunnel, which carries no UDP). Off or not, the relay is still offered on the server's own networks (its home network, a Tailscale one), so connections inside them always have it. |
| `PERISCOPE_PORT` | The port for the web page, the API and the agents (default 28740), and the relay's on UDP. |
| `PERISCOPE_DATA` | The data folder (`/data` in the image; run on its own, `data` in the folder the server is started from). |
| `PERISCOPE_AGENTS` | The folder of agent builds that install links hand out (default `/opt/periscope/agents`, where the image has them). |
| `PERISCOPE_RELAY_PORT` | The relay's UDP port, when it isn't the same number as `PERISCOPE_PORT`. Forward this one on your router. |
| `PERISCOPE_STUN` | The public address services both ends ask, for connecting straight across the internet: comma-separated `host:port`, or `off` for none (default Cloudflare's `stun.cloudflare.com:3478` and Google's `stun.l.google.com:19302`). |
| `PERISCOPE_SMTP_HOST` `_PORT` `_SECURE` `_USER` `_PASS` `_FROM` | The mail server, for [email](#email). `_PASS_FILE` reads the password from a file (a Docker secret). `_SECURE` is on for port 465. The others count only with `PERISCOPE_SMTP_HOST` set; alone they're ignored and Server's Email stays as saved. |
| `PERISCOPE_OIDC_ISSUER` `_CLIENT_ID` `_CLIENT_SECRET` | A [single sign-on](#single-sign-on) provider (all three make it). `_CLIENT_SECRET_FILE` reads the secret from a file. |
| `PERISCOPE_OIDC_NAME` | What its button says (default Single Sign-On). |
| `PERISCOPE_OIDC_SCOPES` | Default `openid profile email`. |
| `PERISCOPE_OIDC_LINK_BY_EMAIL` | On by default: a verified email that's one person's signs them in. |
| `PERISCOPE_OIDC_AUTO_REGISTER` | Off by default: add anyone the provider lets in, as a member (an admin when the admin claim below matches). Never makes the first account: finish setup first. |
| `PERISCOPE_OIDC_ADMIN_CLAIM`, `_ADMIN_VALUE` | Make people admins when the claim has the value. Promotes only. |
| `PERISCOPE_ALERT_WEBHOOK` | Where [alerts](#alerts) go (a webhook address). `_ALERT_FORMAT` is `ntfy`, `gotify`, `apprise`, `discord`, `slack` or `generic` (JSON); `_ALERT_TOPIC` is ntfy's topic or Apprise's tag, `_ALERT_TOKEN` (or `_TOKEN_FILE`) Gotify's application token or ntfy's access token; `_ALERT_EMAIL` on also emails the admins; `_ALERT_GRACE_MINUTES` (1 to 1440, default 5). The others count only with `PERISCOPE_ALERT_WEBHOOK` set, so email alone can't come from the environment: set it in Server. |
| `PERISCOPE_BACKUP_SCHEDULE`, `_BACKUP_TIME`, `_BACKUP_RETENTION` | [Server backups](#backups-and-updates): `off`, `daily`, `weekly` or `monthly`; the time of day as `HH:MM` in the server's time zone (default 03:00); how many to keep, 1 to 99 (default 7). Any of them set locks Server > Server Backups. |
| `PERISCOPE_BACKUP_PATH` | The folder backups are kept in (default `backups` inside the data folder). Point it at another disk or share. |
| `TZ` | The server's time zone, such as `Europe/Berlin`: scheduled backups run at their time there (default: the system's; UTC in the container). A name the server doesn't know leaves it on UTC, and its log says so. |
| `PERISCOPE_SYNC_MAX_MB` | The most one [synced backup](#syncing-connections) of a person's connections may weigh (default 8; 0 turns syncing off). |
| `PERISCOPE_WEB_TERMINAL` | `on` or `off`: [the web terminal](#hosts-and-the-web-terminal) (default off; set, it locks the Server switch). |
| `PERISCOPE_PASSWORD_LOGIN` | `off` stops passwords signing in, but only once an admin has signed in by the provider, so it can't lock everyone out. `on` brings them back, if the provider is down. |
| `PERISCOPE_TRUSTED_PROXIES` | How many reverse proxies stand in front of the server, for telling who a request really came from (sign-in limits and the addresses in Activity go by it). Unset, the nearest proxy's word is taken, which suits one proxy or a tunnel; `2` for a tunnel in front of a proxy; `0` when nothing is in front, so a forwarded address is never believed. |

Two more are for testing only, never for a server people use:
`PERISCOPE_RELAY_ONLY=1` relays every connection, even ones that could go
direct, and `PERISCOPE_RELAY_TEST_KBPS=kbit/s` (or `kbit/s,ms` with a delay
added) slows what agents send through the relay to that, as over a slow
network.

A provider set this way is written to the database on each start, shown
read-only in Server (Set by the environment), and keeps the people linked
to it. Without the variables it's an ordinary provider you can change.

## Setting it up

On its first start, the server writes a link to set it up. Under Docker:

```sh
docker logs periscope
```

```
First run: open one of these in a browser to set up Periscope:
  http://<the machine running Docker>:28740/setup#K7Q2M-X9PDA-3RT8C
  http://localhost:28740/setup#K7Q2M-X9PDA-3RT8C
```

Put in the address of the machine running Docker (or use `localhost` on
that machine). With `PERISCOPE_PUBLIC_URL` set, its link comes first, with a
QR code to scan from a phone. Run outside a container, the server lists a
link for each of its own addresses instead, with a QR code of the first.
Open one and make your admin account: your name, a username and a
password. The setup code is part of the link (after `#`, so it never reaches
a proxy or an access log) and is filled in for you; on any other address,
enter the code from the log.
The code works only until an admin exists, so nobody who finds the server
first can take it. Give the server a name in **Server > General > Server
Name**; it's shown on the sign-in page, in invites and on install pages, in
the app, in alerts and emails, and as the account's name in an
authenticator app.

### Getting around

The web console and the app are laid out the same way. The sidebar has
**Computers**, **Sessions** and **Files**, and for admins **Activity**,
**People**, **Deploy** and **Server** (the server's own settings). Your name
at the foot of the sidebar opens **Account** (you on this server),
**Settings** (how it looks here, About and Support), **Keyboard Shortcuts** and **Sign Out**;
the gear beside your name opens Settings in one click (or **Ctrl+,**), and
**?** lists the keyboard shortcuts.
On a phone, the first three are tabs along the bottom, and a fourth,
**You**, lists the rest. On a wide window the sidebar starts open, with
names beside its icons, and a page opened from another (a computer, a
person) keeps it, with the way back above the page's title. **Ctrl+B** opens
the sidebar out or slims it to icons.

### Server Overview

**Server** (admins) is a row of tabs on a wide window, in the app and the
web console alike, and opens on **Overview**; on a phone (or a narrow
window) it's a list of its sections, each a page further in with a way back
to Server, and Overview's row says how many things need you. On a wide
window each setting is edited in its card, with **Save**; on a phone a row
opens it (Server Name, Email and Alerts). **Overview** shows the server's version, how many
people and how many computers are online (and how many are in use), and a line for each thing worth
checking, what needs you first, each opening where it's fixed:

- **Server Backups:** the schedule and when the last one was made. No
  schedule, a backup that was due and wasn't made, or one that failed
  needs you.
- **Agents:** whether every computer's agent is up to date (Deploy updates
  the out-of-date ones), or can't be checked (no download for its system on the
  server, or an agent that hasn't said which build it runs).
- **Two-Step for Admins:** any admin who signs in with a password and has
  no second step needs you.
- **Offline Alerts:** a computer watched while alerts go nowhere needs you.
- **Email**, **Public Address** and **Relay:** whether each is set up; the
  relay says when a connection last went through it since the server
  started, from what it passed on (nothing is sent outside to test it).
- **Password Policy**, **Agent Downloads** (none at all needs you) and
  **Disk Space**, for whichever of the data folder and the backups folder
  has less room (under 1 GB or 5% free needs you).

The other tabs, in order, and what each holds:

| Tab | What it holds |
|---|---|
| **General** | **Server Name** |
| **Sign-In** | **Passwords** (the [password policy](#people)) and [**Single Sign-On**](#single-sign-on) with the **Password Sign-In** switch |
| **Notifications** | [**Email**](#email) and [**Alerts**](#alerts) |
| **Features** | One card of switches: [**Web Terminal and Remote Desktops**](#hosts-and-the-web-terminal), [**Computer Pictures**](#computer-pictures), [**Block Keyboard and Mouse**](#sessions), [**Privacy Mode**](#sessions), [**Run Command**](#run-command) and [**Record Sessions**](#recordings) |
| **Connection** | **Address** and **Relay** (see [Connections](#connections-direct-or-relayed)) |
| **Server Backups** | [Backups](#backups-and-updates): the schedule, the list, Back Up Now, Restore from File and Copies Elsewhere |
| **Diagnostics** | **Where It Keeps Its Files** (the data folder, with its size, and the agent builds folder) and the [**Server Log**](#server-log) |

## People

**People** (admins) lists everyone, with their role, their computers and
when they were last active. Each person has a page, the same in the app and
the web console: their role, two-step verification, when they were last
active and joined, their own computers, what they did lately, and buttons
for what can be done for them (**Make Admin** or **Make Member**, **Make Reset
Link**, **Turn Off Two-Step**), with **Remove** apart at the end. Making
someone an admin asks first; making an admin a member applies at once, with
Undo.

- **Invite Person** makes a link, good for 7 days, for someone to choose
  their own username and password. Pick **Admin** or **Member**.
- **Members** see and connect to their own computers and the ones shared
  with them. **Admins** also manage people, deploy keys, updates, activity
  and settings. The last admin can't step down, so there's always one.
- **Make Reset Link** makes a link, good for 24 hours, for someone who has
  forgotten theirs; using it signs them out everywhere else.
- **Remove** signs someone out for good. Their computers move to you. Their
  deploy keys are revoked (an install script made with one stops working:
  make a new key for it), and the invites, reset links and Add Computer
  links they made stop working, so nothing they saw can be used to come
  back, take someone's account or add computers. Their share links stop
  working too, and whoever is connected through one is disconnected. The
  question before it says how many of each.

**Password Policy** (Server > Sign-In > Passwords): **Standard** needs at least 10 characters;
**Strong** also turns down passwords that are easy to guess (common words,
patterns, the person's own name). A meter shows how strong a password is as
it's typed, in the web console and in the app (setting up, accepting an
invite, a reset link, Change Password); the app's asks the server, so it
judges exactly as the policy does.

### Appearance

**Settings > Appearance** (in the menu under your name, or under **You** on
a phone) sets how the web page looks in your browser, as the app's
Appearance settings do: **System**, **Light** or **Dark** (each shown as a
small picture of the page in it), an
accent color (Brass, the Trace apps' twelve and Graphite, or any color,
picked by hue, saturation and brightness or typed as hex or RGB, as in the app), **Pure Black**
for the dark theme on OLED screens (it applies while the theme is dark), **Text Size**, **Tight Spacing**, and
**Reduce Motion**. Each browser keeps its own.

On a wide window, Settings lists its sections on the left (Appearance, Wake,
Remote Desktop, Terminal, Trusted Servers, Support, About) with a search over
them, and shows the one chosen beside it, as the app's Settings do; on a phone
they're one list, the search on top. **Settings > Wake** has **Confirm Before
Waking** (kept in step with the app's, like the look: see
[The look follows you](#hosts-and-the-web-terminal)), and a way to your Wake
Routers under Account.

### Support and About

**Settings > Support** has Ko-fi and GitHub Sponsors, as the app's does.
Supporting is optional and never unlocks anything. **Settings > About**, last
as in the app, shows the server's version (the web console is part of the
server, so it's the console's too) and **Open Source Licenses**: every package
the server ships, the agent's and the web page's included, with the license
each comes under, searchable by name.

### On your home screen

The web console can be installed as an app, from your browser's menu
(**Install Periscope** or **Add to Home Screen**; on an iPhone or iPad,
**Share > Add to Home Screen**). It then opens in a window of its own with
Periscope's icon, and on a phone or tablet a computer's session opens in that same
window, with **Back to Computers** when it ends. It still needs the server:
when the server can't be reached it says so, with **Try Again**. Browsers
offer this only over HTTPS (or localhost).

### Your photo

Account (in the app and the web console) reads top to bottom: who you are
(your photo, your name with **Admin** or **Member** beside it, and your
username on the server), **Sign-In** (email and the providers you sign in
with, password, two-step verification), **Signed-In Devices**, and **Your
Data** (synced connections and Wake Routers). On a phone your name, email and
password are rows that open their form; on a wider window the forms sit in
their cards with **Save**. The app adds the server's own links (Server
Addresses, Help Someone, Open Web Console) and **Sign Out** at the end.

**Account > Photo** (in the app and the web console): **Change Photo** picks an
image, cut to a square on your device (only its pixels go, not where a phone
took it), and the server keeps it; it shows beside your name at the foot of
the sidebar, on People, a person's page and the Share list. **Remove Photo**
puts your initial back.

**Account > Email** (in the app and the web console) asks for your password
before it changes the address: a forgotten password is reset through that
address, so a sign-in left open somewhere can't move it on its own. An
account a provider made, with no password to ask for, changes it within 10
minutes of signing in (or after **Sign In Again with** the provider, under
Password); later than that the server says to sign in again first. An app
from before this doesn't ask, and is told the password is needed: update
it, or change the address in the web console.

### A password for an account a provider made

An account a sign-in provider made has no password, so it can only sign in
through that provider. **Account > Password** (in the app and the web
console) offers **Set a Password**, so it can sign in without the provider too (or
when the provider is down). With no current password to ask for, it needs a
fresh sign-in instead: within 10 minutes of signing in with the provider, or
after **Sign In Again with** the provider there, which has to be the
provider account that signs in to it. Sign In Again asks the provider for a
real sign-in (not one it remembers), and only counts in the browser or app
that started it: a start link sent to someone else makes nothing fresh.
Setting it signs every other device out and is recorded in Activity. While
**Password Sign-In** is off, no password can be set (it couldn't be signed
in with): Account says so instead.

### Two-step verification

Anyone with a password can turn it on for their own account in **Account > Two-Step
Verification > Turn On**: scan the QR code with an authenticator app (or
type its key; on a phone, **Open in Authenticator App** hands it over), and
enter the code it shows. Signing in, on the web and in
the app, then asks for the current code after the password; it goes as
soon as the sixth digit is in (spaces, as some apps show it, are fine).

You get **ten recovery codes**, each good once, for when your phone isn't
at hand. **Download** saves them as a file (the web and the app alike); keep
them apart from your phone. **New Recovery Codes** makes a fresh set (the
old ones stop working); **Turn Off** asks for your password, and says when
it's off. It's asked for at password sign-in, so an account with no password
can't turn it on (its provider asks for its own second step); one that had it
on from before can turn it off without a password.

An admin can turn it off for someone who's locked out (their phone lost,
with their recovery codes): **Turn Off Two-Step** on their page in
**People**. The People list shows who has it on.

### Signed-in devices

**Account > Signed-In Devices** (in the app and the web console) lists
everywhere your account is signed in: the browser or the Periscope app and
its system ("Firefox on Linux", "Periscope on Android"), when it signed in,
and when and from which address it was last used. The one you're looking
from is marked **This Device** and comes first, then the four used most
recently, with **Show All** for the rest; a list that can't load says why there, with
**Try Again**, and the rest of Account still opens. **End** signs one out,
and **End All Others** (under the list) every one but this: each is signed out the next time it asks the
server for anything, and both are recorded in Activity. What it has open
ends at once, saying "You were signed out, so the session ended.": a web
terminal, a remote desktop in the browser, and a session to a computer
made from that sign-in. The same happens to every other sign-in when you
change your password or use a reset link, and to all of a person's when
they're removed, or to this one when you sign out.
A sign-in made before the server kept these shows as "Unknown device"
until it's next used; changing your password still signs every other one
out.

### Email

Email is optional. With an SMTP server set up (Server > Notifications > **Email**: server,
port, TLS, username, password and a From address), people can reset a
forgotten password themselves (**Forgot Password?** on the sign-in page
sends a link to the address on their account), an admin's reset link also
goes to the person's inbox, and an invite can be emailed as it's made.
Without one, all of these are links an admin hands over, as before, and
**Forgot Password?** on the sign-in page (web and app) says so: ask an admin
for a reset link (they make one from your page in People), or, for the only
admin, see [Locked out](#locked-out).

Everyone adds their address under Account (Email); a change is recorded in Activity. **Send Test** tries the
form as it's typed, without saving it, so you can try a server before you
commit to it. The password is never sent back out of the server: the form
shows it hidden, with a **Change** button. It only ever goes to the server
it was saved for, as it was saved: change the server, port, TLS or username
and the form asks for the password again (for Send Test as well as Save),
so nobody can have a saved password sent to a server of their own, or in
the clear.

Asking for a reset link says the same thing whether or not there's an
account with that name or address (and sends nothing if there isn't), so it
tells nobody who has an account. The link works once, for an hour, and
signs the person out everywhere else when it's used. Someone who signs in
only by a provider has no password to reset and gets nothing. A reset link
an admin makes from someone's page in People works for 24 hours instead,
and when it's emailed, the email names the admin who sent it.

A mailed link always points at this server's own address:
`PERISCOPE_PUBLIC_URL` when it's set, otherwise the address an admin set
email up from (or, before that, first opened Server at). A Forgot Password
email never follows the address its request named, so nobody can have
someone's reset link mailed with their own site in it; with neither address
known yet, none is sent, and the server's log says why. With two-step
verification on, a reset link sets the new password and then sends you to
sign in with it and your code; it doesn't sign you in by itself. While
password sign-in is turned off, no reset links are made, mailed or accepted.

To set it from the environment instead (see [the table above](#settings-from-the-environment)),
use `PERISCOPE_SMTP_HOST`, `_PORT`, `_SECURE` (on for port 465), `_USER`,
`_PASS` (or `_PASS_FILE`, for a Docker secret) and `_FROM`. Server then
shows them locked. A local relay such as Mailpit works with no TLS and no
login, for trying it out.

### Locked out

When nobody who can make a reset link can sign in (the only admin forgot
their password, or lost their phone and their recovery codes), whoever runs
the server makes one on the server's own machine:

```sh
periscope-server reset-password <username>
# In Docker, as the user the server runs as (PUID):
docker exec -u 1000 periscope periscope-server reset-password <username>
```

It uses the same data folder as the server (`PERISCOPE_DATA`), prints a
one-time reset link good for 24 hours (with the server's address in front
when it knows it: `PERISCOPE_PUBLIC_URL`, or the address email was set up
from, or the one an admin first opened Server at), and records it in Activity as made on the server itself.
Add `--two-step-off` to turn off two-step verification for that account as
well. The server can keep running meanwhile. A username nobody has lists the
admins' usernames instead. Run from somewhere with no Periscope database
(the wrong folder, or `PERISCOPE_DATA` not set as the server has it), it
says where it looked and makes nothing. With password sign-in turned off,
a reset link is refused when it's opened: the command says so, and
`--passwords-on` turns password sign-in back on (recorded in Activity);
when `PERISCOPE_PASSWORD_LOGIN=off` turns it off, that has to be removed
and the server restarted.

### Single sign-on

Server > Sign-In > **Single Sign-On** lets people sign in with an account they
already have: Authentik, Authelia, Keycloak, Pocket ID, Google, or any
provider that speaks OpenID Connect. Register Periscope with the provider
first (the dialog shows the redirect address to give it, which is your
server's address + `/auth/oidc/callback`), then **Add Provider** with its
issuer address, client ID and client secret. Use the issuer address exactly
as the provider shows it; with or without a trailing slash both work
(Authentik's and Auth0's end in one). The server asks the provider for the
rest when you save, so a wrong address is refused with a message. Choosing
the **Provider** (app and web console alike) shows an example of its issuer
address. In the list, each provider says how it links people (by verified
email, or by hand only), whether it adds new people or makes admins by a
claim, and **Off** when it's turned off. Removing one keeps the accounts that
signed in with it. Details
some providers only give from their userinfo endpoint (Authelia 4.39 and
later keeps email, name and groups there) are read from it.
Each provider gets a **Sign in with ...** button on the sign-in page (with
its logo when the name or issuer says Authentik, Authelia, Keycloak, Pocket ID,
Auth0 or Google; the logos are bundled, nothing is fetched), and
the apps use the same buttons: the provider's page opens in the device's
browser (so a password manager or passkey is there), and the server hands the
app a one-time code that only the app that started the sign-in can turn into
a session. Android is brought back by a `periscope://` link; Linux and
Windows listen for a moment on the computer's own loopback address, which is
the only other place the server will send one.
The apps also show **Forgot Password?**; without email it says who to ask.

How someone is found when they come back from the provider, in order:

1. **Linked before:** they added it from Account, or came in by it already.
2. **By email:** with **Link People by Verified Email** on (it is by default), the
   provider says their address is verified and exactly one person here has
   that address, proven theirs by a provider (the provider that made their
   account, or one they added from Account). An address someone only typed
   under Account is never linked to this way, or anyone could type another
   person's address and be handed their sign-in: someone with a password
   adds the provider from Account > Sign-In Methods instead. Authentik
   (2025.10 and later) says every address is unverified unless its email
   mapping is changed, so with it people add the provider from Account too. An address someone
   here already has is never given a second account: that sign-in is refused
   and says so.
3. **Added as new:** with **Add New People** on (off by default), anyone
   the provider lets in gets an account with no password (and their
   address, if the provider says it's verified): a member, or an admin when
   the provider's admin claim (under **More**, below) says so.

Nobody else gets in, and the page says why.

Adding a provider from **Account > Sign-In Methods** (in the app or the web
console) asks before anything is added: after signing in at the provider,
"Add the Example ID account alice@example.com to the Periscope account Bob
(bob)?" with **Cancel** and **Add Account**. Only the person it's being added
to can answer, in their own sign-in (the app with a secret only it holds), so
a start link sent to someone else can't put their provider account on the
sender's.

Under **More**, a provider can
make people admins by a claim (`groups` contains `periscope-admins`, say).
It only ever promotes: the provider changing its mind can't lock the last
admin out. Someone made an admin by the claim, and someone the provider
added, are in Activity naming the provider.

Two-step verification here is for passwords; with a provider, it's the
provider's to ask for. Once an admin has signed in by a provider, turning
**Password Sign-In** off makes the provider the only way in; it stays off only
while an admin can still sign in by an enabled provider, so turning that
provider off brings passwords back. If the provider is ever the thing that's
broken, start the server with `PERISCOPE_PASSWORD_LOGIN=on` to bring
passwords back. That helps only someone with a password: an account the
provider created has none until it sets one under Account > Password, so keep
at least one admin who has one. (From
the environment, `PERISCOPE_PASSWORD_LOGIN=off` waits until an admin has
signed in by the provider, so it can't lock everyone out.) A provider can also come from the
environment: see [the table above](#settings-from-the-environment). Client secrets are kept in the
server's database (as the computers' secrets are) and never sent back out.

## Adding computers

On a new server, the first page is **Add This Computer**: the command for
the computer the page is open on, ready to copy, and a line that waits for
it to check in, then says so with **Connect**. It uses the Home group and
connects right away; both can be changed on the computer's page later.
**Another Computer** and **Many Computers** are under it.

The app shows the same page to an admin signed in to a server with no
computers yet. **A Machine Without the Agent**, under them, adds a saved host
instead (in the web console while [the web terminal](#hosts-and-the-web-terminal)
is on).

After that, **Computers > Add > Add Computer** makes an install link:

- **This Computer** or **Another Computer**: a one-line command to run on
  it. The link works once, for 24 hours. Once the computer joins, the
  dialog says so with **Connect**, and the install link's page, if it's open
  on that computer, says it's in.
- **Many Computers** (admins): a **deploy key** that adds any number of
  computers, with a name, a group, how long it lasts and how many uses.
  Turn it off in **Deploy** when you're done.
- **Connect Right Away** is for your own computers: no one needs to be
  there. **Ask Every Time** is for someone else's: whoever's at it lets each
  connection in, after checking a code.
- **A computer that's here already** and runs an install command again (the
  agent reinstalled, or moved to the service for the whole computer) stays
  the one computer in your list, with the link's group and access: its agent
  proves it's the same computer with the key it has kept since it first
  joined. A link or deploy key alone never takes a listed computer's place,
  whoever holds it. An agent from before it could prove that is told the
  computer is on the server already: update the agent (**Deploy > Update**)
  and run the command again, or remove the computer from **Computers** and
  add it as new.

### The Computers list

**Computers** is everything you can reach, in one list, as in the app:
computers with the agent and, with [the web terminal](#hosts-and-the-web-terminal)
on, saved hosts, side by side in your groups (a computer's group and a saved
host's of the same name are one), help sessions first and what others
shared with you last (an admin sees everyone else's computers too, each
person's under their name). Each shows its last picture (dimmed while it's
asleep, its system's mark while it's off), its status (**Online**, **In Use**
by someone, **Asleep** when it can be woken, **Offline** when it can't), its
kind (Agent, RDP, VNC, SSH or SFTP), its address or system, whose it is ("Shared
by Alex", "Help session for Alex", "Shared with 2 people", "Shared with
everyone") and its tags, which wrap onto more lines rather than being cut
off; click a tag to show only what has it. Click it to connect; asleep, it's woken first (if you manage it); off, its page
opens. Its menu has the rest, in the same order in the app and the web
console: **Connect**, **Files**, **Wake** and **Power** first, then
**Computer Page**, **Move to Group**, **Share**, **Update Agent** (admins),
**Select** and **Remove** for a computer (Connect only while it's on, Update
Agent not while an update is under way, and Remove asks with the computer's
name, as its page does). A saved host of your own has **Set Up Wake-on-LAN**
in place of Wake until it has a MAC address, then **Add to Favorites**,
**Move to Group** and **Select**, then **Edit**, **Duplicate** and
**Share**, and **Delete** last.

Narrow the list with the search box, **Status** (All, Online, In Use,
Asleep, Offline), **Kind** (only the kinds you have, each with its icon,
when there are two or more) and **Tags** (with eight tags or fewer, each is
a chip under the filters; more go in a **Tags** menu); order it with **Sort**
(Recently Used, Name, Online First, Order Added; favorites first, then the
same order in the app and the web console) and pick a **View**: **Grid** (the
pictures), **List** (rows, as on a phone) or **Compact** (one line each,
with its status in words and **Connect** or **Wake** at the end;
**Automatic** is Grid where there's room and List on a phone), with
**Screen Previews** and **Show Groups** to turn on or off. On a phone,
Status and Tags are menus and Sort and View share one. **Clear Filters**
shows whenever a filter is on, and **Recheck All Hosts** sits at the end of the
filters (under **More** on a phone, with **Export Hosts**). A computer's box to select it shows
once you're selecting (or when you point at a card). **Wake**, at the top,
shows when something can be woken or one of your saved hosts has no MAC
address yet, and opens **Wake-on-LAN**: what you can wake, each with **Wake**, and saved
hosts that still need a MAC address, with **Add MAC** (see
[Wake-on-LAN](wake.md)). A search that finds nothing says what to try, with
**Clear Filters**. A group's
**…** renames it, for your computers and saved hosts in it alike, and ungroups or
shares its saved hosts. **Add** offers **Add Computer**, **Add Host** and
**Import Hosts**; **Help Someone** is beside it. The summary counts
everything: "11 computers, 5 online, 2 asleep".

A computer's name opens **its page**, the same in the app and the web
console, with the way back to Computers above its name. On a wide window
it's two columns, its settings on the left and About This Computer and the
agent on the right; on a phone, top to bottom (a help session shows no
Settings):

- **Its name and how it's doing** ("Asleep, last seen 16 min ago"; a
  computer that hasn't answered for 45 seconds is offline; the dot pulses
  while it's being woken), with a pencil to rename it for its owner and
  admins, then the ways in: **Connect** (**Wake and Connect** when it's
  asleep), **Files** (while it's online and set to Connect Right Away),
  [**Leave a Note**](agent.md#leave-a-note) and **Share**.
- **Notes Left**, once a note has been left there (see
  [Leave a Note](agent.md#leave-a-note)).
- **About This Computer**, in groups (Software, Hardware, Storage, Network,
  Streaming): the system and its build, desktop, computer name, who's signed
  in, how long it's been on and a laptop's battery; its maker and model,
  processor, graphics, memory and disks (and how full they are); its
  networks, wired or Wi-Fi, with their addresses and MAC addresses, and
  where it connects from; the video encoder it streams with.
- **Periscope Agent**: its build (**Update Agent** for admins when it's
  behind, with how the update is going), what it can do (Files, Game
  Controllers, Virtual Display), how it runs (**Runs As: Service**, from
  startup and at the sign-in and lock screens, or **This Person**, limited,
  with **Upgrade to Full Access** for admins on Windows: someone at the
  computer approves it in Windows' prompt, and the page waits for it; on
  Linux the page gives the command to run there), **Power** and
  [**Run Command**](#run-command). On Windows,
  **Controller Support** and **Virtual Display** say whether their driver is
  installed, with **Install** or **Update** for admins while it's online
  (see [Drivers on Windows](agent.md#drivers-on-windows)).
- **Settings**, one list: its group, tags, **Connecting** (Connect Right Away
  or Ask Every Time), Offline Alerts, Connection Notices,
  [Lock on Disconnect](agent.md#lock-on-disconnect) (off unless turned on),
  Wake Through (**Automatic**, or a router or SSH host on its network, said
  under it; for its owner and admins, once it has reported a MAC address),
  Detailed Logging (**Off**, **For an Hour** or **Keep On**), its logs and
  notes. A tag is typed in place (Enter adds it); notes are edited in place
  on a wide window, and from a row on a phone. Then its **Share Link**.
- **Access** (its owner, who it's shared with) and, for its owner and admins,
  its **Recent Commands** (see [Run Command](#run-command)) and its
  **History** (connections, updates, changes; the latest eight, with
  **Show All**), with [**Recordings**](#recordings) beside its heading and
  [**Export Activity**](#export-activity) under it. Its notes and who it's
  shared with show only to those who manage it.
- **Remove This Computer** at the end, apart (or **End This Help Session**).

The page keeps itself current while it's in sight (every 5 seconds, every
second while an update or a driver install runs); if a refresh fails, it
says so above what it last showed, with **Try Again**. **Power** (for
whoever manages the computer) puts it to sleep, restarts it or shuts it
down through its agent, as its card's menu does: see
[Sleep, restart and shut down](wake.md#sleep-restart-and-shut-down). While it
restarts, the page shows the steps and the time, then **Desk is back.** with
**Connect** (its card says "Restarting: Starting up" meanwhile, and the
computers list says when it's back). A computer in Windows' Safe Mode has a
**Safe Mode** chip by its status; see
[Restart in Safe Mode](wake.md#restart-in-safe-mode).

### Run Command

**Run Command** runs a command on one computer or several at once and shows
what each printed, without opening a session. It's on a computer's page
(under **Periscope Agent**, after **Power**) and in the bar that comes up
when you select computers on the Computers page, in the app and the web
console alike. Only a computer's owner and admins have it: never someone it's
shared with, a share link, or a computer that's only here for a help session.

Type the command (one line or several; **Ctrl+Enter**, or Cmd+Enter on a
Mac, runs it), then pick:

- **Run As:** **The Agent's Account** (SYSTEM on Windows and root on Linux
  when the agent is installed as the service; otherwise the account the
  agent runs as) or **The Signed-In User** (whoever is signed in at the
  computer; where nobody is, that computer says **Nobody Signed In** and
  nothing is run). It starts in that account's home folder.
- **Time Limit:** 30 s, 1 min (the default), 5 min or 10 min.

Windows runs it in PowerShell, Linux in `sh -c`; nothing can be
typed into it while it runs (its input is closed), so a command that waits
for an answer waits until its time limit. On more than one computer (up to
100 at once) you're asked first ("Run This on 5 Computers?").

The results show one row per computer as it goes, with a summary ("3 done,
1 failed, 1 offline"): **Running**, **Done**, **Failed (Exit 3)**,
**Timed Out**, **Stopped**, **Offline** (it isn't run, and isn't kept for
later), **Not Allowed** (turned off at that computer), **Nobody Signed In**,
**Update the Agent** (an older agent), **Connection Lost**
and **Couldn't Start**. A row opens to what it printed (what it prints and
its errors together, in order), with **Copy**; each computer's output is
kept to its first 256 KB ("Output cut at 256 KB."). **Stop** ends it
everywhere it's still running, with everything it started; the time limit
does the same. A computer whose agent has dropped can't be reached to stop
it, so Stop marks it **Connection Lost** at once. **Run Again** opens the same command for the same computers.

Each computer's page lists its **Recent Commands** (the last five); one
opens its results again, still live if it's running. The server keeps the
last 50 runs, for up to 7 days, and never drops one that's still running. Activity records every run before it's sent
("Sam ran a command on Desk: uname -a"), with its first line and how it
ended ("(failed, exit 3)"); the whole command is in its details.

Nothing shows at the computer while a command runs; the agent's log says
who ran what. An admin can turn it off for the whole server in **Server >
Features > Run Command** (it's on unless turned off); each computer can
turn it off for itself in its agent's settings (**Allow Run Command**, see
[the tray icon and settings](agent.md#the-tray-icon-and-settings)). See
[Security](#security) for the rest.

### Agent builds

The server hands out and updates agents from the files in its agents
folder (`/opt/periscope/agents` in the image, or `PERISCOPE_AGENTS`):
`periscope-agent-linux-x86_64`, `periscope-agent-linux-aarch64` and
`periscope-agent-windows-x64.exe`. Deploy lists each with its build, and
matches every computer to its own: a Windows computer is never offered a
Linux build. The published image carries all three (the image itself runs on x86_64
machines only; the aarch64 agent in it is for ARM computers you add). An
image you build yourself with `tool/build_server_image.sh` has the Linux
build for the machine it was made on and the Windows one, and the other
Linux one if it's already in `build/`. A build missing from the folder just
means that kind of computer can't be added or updated from this server.

The Windows build is also **Periscope Help**, the one-session download the
help page offers for control: the server hands it out with that help
link appended, and it runs only for that link.

The same folder holds the Periscope app for Android, as
`periscope-android.apk`, for a phone being helped: the help page's **Get
Periscope** downloads it from your server, so the person needs no account
anywhere. Deploy lists it as **Android App**. The image includes the newest
APK built beside it (or the newest release's; `SKIP_ANDROID=1` leaves it
out, and `APK=` names one). Without it, Get Periscope links to the
releases instead.

### Finding and acting on many computers

Give a computer **tags** on its page (office, laptop, kiosk) and they show
as chips above the Computers list (a **Tags** menu once there are more than
eight): tap one to narrow the list to it. A tag is lower-case letters
(with their marks), digits, dashes and dots (up to 40 characters, 20 tags
each, and more are refused with why rather than dropped), for computers and
saved hosts alike. **Add Tag** and **Remove Tag** on a selection say
what they did: how many it changed, and when the rest had the tag already
or never had it. The
search box takes more than words:

| Type | Finds |
|---|---|
| `tag:office` | tagged office (`tag:a,b` for either) |
| `group:"Home Lab"` | in that group |
| `os:windows` | running that system |
| `owner:alex` | that person's |
| `status:offline` | `online`, `asleep`, `offline` (off and nothing can wake it), `in-use`, `shared`, `mine` or `help` |
| `agent:old` | an out-of-date agent (also `agent:outdated`; `current`, or part of a version) |

Put `-` before a term to turn it around (`-tag:office`). Terms combine, so
`tag:office os:windows status:offline` is the offline Windows computers in
the office.

Tick the computers you manage (the box in a card's corner; **Select All** in
the bar takes every one shown) and a bar comes up with what you can do to all of them at once: **Wake**,
**Move** to a group, **Add Tag**, **Remove Tag**, **Update Agent**
(admins), [**Run Command**](#run-command) (for the ones it can run on) and
**Remove**. Each computer is tried on its own, and the answer
lists every one with what happened ("Wake sent over its network", "It's
offline, so it can't be told"), so nothing half-fails without a word. After
a bulk **Wake**, the cards it went for say Waking until they're online, and
one notice says how it ended: all awake, or which haven't answered, with
**Wake Again**.

When a computer is off, its page offers **Wake and Connect** (for one that reported a
network address and was left set to wake from the network) to its owner and
admins; someone it's shared with sees who can wake it instead. A wake that
couldn't be sent says why, with **Try Again**, and a computer that came
online by itself just then counts as awake. The server asks
an online computer on the same network to send the wake, since the
server itself usually can't reach that network; it also sends one straight
out when it's on the network itself. So one always-on computer per site is
enough to wake the rest.

**Why a web wake can fail while the app's works:** the app sends the wake from
your phone, which is on the computer's network. From the web, the *server* has to
be: either an online computer with the agent on the same network passes the wake on
(any one will do, so leave one on), or the server itself sends it, which only
reaches the network the server is really on. A server in Docker's usual networking
sits on a network of its own, so it can't. When nothing could send it, the web says
exactly why: where the computer is, where the server is, and which of your agent
computers are online and on which networks.

**Waking a saved host** works as in the app: each saved host shows whether it
answers the server (a dot: online, asleep when it has a MAC address, offline).
Wake sends the wake, resends it every 15 seconds for up to two minutes, and says
when it's up (with Connect); close the dialog early and the list keeps checking
for a minute and a half. Opening a host that is asleep, or a session that couldn't reach
one or lost it (the host stopped answering, not refused), offers **Wake and Connect**, as the app does: it wakes the host, resends every 15 seconds, and
connects by itself once its SSH, RDP or VNC port answers (up to two minutes, then
Keep Trying or Connect Anyway).

**Wake Through** (a saved host's Edit form, with a MAC address): pick one of your SSH
hosts, a router say, and it sends the wake from inside the computer's network,
exactly as the app does with the same setting (it is mirrored, so it is the same
choice on both). Pressing Wake asks for that host's sign-in (a password, or a key),
never saved and reused only in that tab, and confirms its host key the first time.
The server lists the host's interfaces, picks those on the computer's network (all
the LAN sides when it can't tell) and runs whichever tool the host has
(`ether-wake`, `wakeonlan`, `wol` or Python), then says which one worked. It is in
Activity with the interfaces it used.

**Wake Through for agent computers** (a row in a computer's page's Settings, for one that
reported a MAC address; the app's Computer page has the same picker): pick one of your
own SSH hosts, a router say, and every wake of that computer goes through it first,
the same way as a saved host's. The choice is yours alone: someone else who can wake the
computer keeps their own, and it goes when the computer is removed. Automatic (none
picked) is the usual order below. Bulk Wake skips a computer with one, as its sign-in is
typed for one computer at a time.

**Response Time, Ping and Check From the Network** (a computer's page, under
About This Computer > Network, in the app and the web console): an online computer shows how long it takes to
answer the server, with a line of the last hour (a lost ping marked in red), and **Ping**
sends ten through its connection and gives each one's time, the lowest, average and
highest, and how many were lost. An offline or asleep one has **Check From the
Network** instead, for whoever may wake it: something on its network pings its address
(its Wake Through, then one of your own computers there whose agent is up to date,
never someone else's, then your Wake Router for its network). An answer means it's on but its agent isn't
connected; none means it's asleep, off, or not at that address. A router's sign-in is
asked for as a wake asks it, and never saved on the server (the server would have to
keep the key to read it back, so anyone with the server or a backup of it would have
your router's password). The app uses a router as it's saved on the device instead.

**Wake Routers** (Account > Your Data > Wake Routers, in the app too, and the
same list, kept with your account so the two follow each other): your routers, or any
SSH hosts on the networks your machines are on, each with the networks it serves, the
first the default. When neither an agent computer on a machine's network nor the
server itself could send its wake, the server sends it through the router serving the
machine's network, for saved hosts and agent computers alike, so a server in Docker
can wake a computer with no agent computer awake beside it. The router is picked as
the app picks it: the one whose networks hold the machine's address (VLANs included);
none for an address no router serves, unless a router's networks haven't been read
yet, when the first one is used, as it is for an address that can't be told; and a
Tailscale address is never sent through a router. A host's own Wake Through still
comes first. Wake asks for the router's sign-in (not saved), and each wake through it
keeps the networks it lists as the ones it serves. **Add Router** picks one of your
SSH hosts, or a new one (filled in with a guess at its address, port 22 and `admin`);
**Detect Networks** signs in and reads them; **Edit Networks** sets them by hand
(empty reads them again); **Make Default** puts one first.

While it waits, the waking dialog says what a wake went out through ("Sent through
Garage Pi and Studio PC.", or the router's name), in the web console and the app alike.

**When a wake doesn't arrive**, the waking dialog's **Details** (web and app alike)
shows what that wake did: the MAC address and the address it went to, the route and
why it was chosen (a matched network, the default router, an agent computer on its
network, or straight to its address), a router's interfaces and the ones it sent on,
the exact command run there with its exit status and errors, what the server answered
each send, each resend, and how it ended. The server writes the same as `wake:` lines
in its log (see [Server Log](#server-log)), and the app's own part goes to its
diagnostics log as `WAKE` lines. A computer's agent reports its Hyper-V, WSL,
VirtualBox and VMware adapters as **Virtual**, so a wake never goes to their MAC
address (a Hyper-V external switch that carries the computer's own network still
counts as wired).

Whoever manages a computer also has two rows for diagnosing it in its
page's Settings: turn on **Detailed Logging** **For an Hour** (it turns
itself off after) or **Keep On** (until you turn it off, through the agent's
restarts and updates), and **Logs** > **Get Logs** lists its agent's logs,
one for each session and one for the time between them (256 KB at most
each), from anywhere, each to filter, copy or download. Both are noted in
Activity, since logs name people and addresses.

From its card's menu or its page:

- **Connect** opens it in the browser.
- **Share** lets other people on the server see and connect to it, and
  you choose what each may do: **Control** (pointer, keyboard and game
  controllers), **Files** and **Clipboard**. Turn all three off for a
  person who should only look. It's held to at the computer by its agent,
  whatever that person's browser or app says, and anyone given less than
  everything is named in Activity. Taking someone off, or giving them less,
  ends a session they have open there (they can connect again with what
  they have now); so does removing the person, for their own sessions and
  for anyone connected through a link they made. Someone who may only look
  can't add a virtual display, and the question at the computer says they
  want to watch, not control.
- **Remove** takes it off the list. **Also uninstall Periscope Agent from
  it** (on by default) uninstalls the agent too: at once if it's online, or
  when it's next on.

## Alerts

Server > Notifications > **Alerts** sends a message when a computer you watch has been
offline for a while, and another when it's back: to **ntfy, Gotify or
Apprise** (the server's address, plus a topic or token as each asks), Discord,
Slack, or any service that takes a JSON POST (picked from **Format**) and/or **by email to
the admins**. A computer is watched when you turn on **Offline Alerts** on
its page (off by default, so laptops that sleep at night stay quiet). It's
reported once it's been offline for the wait you set (5 minutes by default,
so a restart or a network blip isn't one), with the time counted from when
it was last heard from. Computers that go offline (or come back) together are
one message ("5 computers went offline: Desk, Lab, Kiosk and 2 more"), not one
each. What has been said is remembered across a restart of the server: a
computer already reported isn't reported again, and its "back online" still
comes; just after a start, no new offline alert goes out until the agents have
had time to reconnect. Alerts also go out, once each way, when **backups**
fail or a scheduled one is overdue, and when the **server's disk** runs low
(the same judgment as Overview). **Send Test** tries what's set, the email
too, and says what went wrong with either; it waits until a webhook or email
is set. The webhook address is a secret:
it's shown only as its last few characters, and sent nowhere, not even in an
error or the log. Each alert is noted in Activity.

## Sessions

**Sessions**, in the web console and the app alike, shows what's open now.
**Yours** first: in the app, the sessions open on that device, to switch to
or disconnect; in the web console, the computers open in that browser's
other tabs, with **Disconnect**. Then, for an admin, **Everyone** connected to
a computer on the server, and for anyone else, who is **On Your Computers**,
each with how long they've been on. With several people on one computer
(see [Together](browser.md#together)), each is a row of their own, and
whoever's in control says **in control**; your own session there stays
under Yours, and the others on it are listed. **End Session** lets that
viewer go, the others staying on (an older agent lets
everyone on it go). The page, or the app, says it was ended from the server
and doesn't connect again by itself. It isn't a ban: they can connect again.
On a help session, End Session on a phone being helped ends the whole help
session; on a computer or a browser being helped, it lets go of that
helper.
To stop someone for good, share the computer with fewer people or remove
their account. Ending a session is recorded in Activity. Taking someone's
access to a computer away, or turning off the share link they came in
through, ends their session alone, too.

**In Use**, on Computers and a computer's page, offers **Join** for a
computer someone is on (with who's on it), and **Take Over** to its owner
and admins, who come in with control; nobody is disconnected. Inside a
session, whoever's in control, the computer's owner and admins can give
control and remove people; see [Together](browser.md#together).

A computer's owner and admins can **Block Keyboard and Mouse** from a
session's menu, so only their input works at the computer while they help
(on Windows and Linux with the agent installed as the service; on Linux, on
X11).
Someone it's shared with can't, nor can anyone on a computer someone is being
helped on. Ctrl+Alt+Del at the computer always gives them back. **Server >
Features > Block Keyboard and Mouse** turns it off for everyone; it's on to
start. See [Periscope Agent](agent.md#connecting-from-the-app).

The same people can turn on **Privacy Mode** from a session's menu: the
computer's screens show a page saying who's working on it while they see
the desktop, its keyboard, mouse and sound are held, and it locks when they
leave (on Windows 10 version 2004 and later, with the agent installed as the
service). **Server > Features > Privacy Mode** turns it off for everyone;
it's on to start. With [Record Sessions](#recordings) on, a session in
Privacy Mode is recorded like any other, with everything the viewer saw.
See [Privacy Mode](agent.md#privacy-mode).

## Recordings

**Server > Features > Record Sessions** (off to start) has every session on
a joined computer recorded and kept on the server. Each computer's agent
records what it sends, the very pictures (H.264 or H.265, as the session
was) and the computer's sound while anyone has Play Sound on, without
encoding anything twice, so a recorded session looks and moves as any
other. It keeps the recording on the computer's own disk while the session
goes on and sends it to the server once everyone has left (a little after,
so a reconnect stays in the same recording), in pieces that pick up where
they stopped if the server or the network goes away; it waits while
someone is connected, so it never takes from a session. A session several
people are in ([Together](browser.md#together)) is one recording, with
everyone who was in it. Every way of connecting is recorded: the app, the
browser viewer, the web console, straight to the agent or through the
server's relay.

Everyone is told. The person at the computer gets a notification
("Session Recorded"), and the agent's tray says "the session is recorded";
in the app, the browser viewer and the web console, a **Recorded** badge
sits at the top left of the session, and a notice says "This session is
recorded, and the recording is kept on the Periscope Server." the first
time. **Help sessions aren't recorded**: the computer is someone else's,
lent for a moment, and the [Session Report](#session-reports) is that
session's record. **Record Session** in a session's menu still saves a
recording to your own device, as before, whether or not the server records
too.

**Privacy Mode is recorded.** The agent records what the viewers see, and
with [Privacy Mode](#sessions) on they see the real desktop while the
person at the computer sees the calm page. So a recording of a session in
Privacy Mode holds everything that was done in it, though nobody at the
computer could see it at the time. That's on purpose: the recording is the
record of what was done, which matters most when nobody could watch.

**Recordings** (at the top of Activity, after Session Reports, beside a
computer's History, and in Server > Features, in the web console and the
app alike) lists them, newest first: the computer, who was in it, when, how
long and how big, with **Computer** and **Person** to narrow it down. Open
one for **Download** and, for an admin, **Delete** (at the top, after a
confirm; Activity keeps that it was), **Play**, then what it is. The web
console plays it in the page, signed in as you; a browser that can't play
H.265 (most, other than Safari and Chrome or Edge with hardware that
decodes it) says so and offers Download. The app opens it in the device's
own video player, by a link that works while the player keeps playing (it
stops 10 minutes after the player last asked for any of it, after 6 hours
in any case, and at once if you sign out, are removed, or may no longer
see the recording). A file downloaded is an ordinary MP4 file named for the
computer and the time, which VLC, mpv and other players play. One that's
gone (deleted, or older than they're kept) says "Recording Not Found".

**Who was in it** is the names the computer gives the people who
connected. Those the server itself let in (through the app, the web console
or the browser viewer signed in to this server) are confirmed by the
server's own Activity; anyone else (straight to the computer on its
network, by its password or a share link) is only the computer's word and
shows as "Pat (unconfirmed)".

**Who sees them:** admins see every recording; a computer's owner sees the
recordings of that computer made while it was theirs (one recorded before
a [take-over](#people) is no one's but the admins'). Nobody else does, not
even someone it's shared with or who was in the session. Only admins
delete. Activity records each recording kept ("A recording of Desk was
kept: 13 min, 140 MB, with Sam Rivera"), played (also when the video is
opened straight from its address), downloaded (once, however many pieces a
download manager asks for) and deleted, each removed by the limits below
("2 recordings of Desk and Lab removed to keep recordings within 10 GB"),
and turning Record Sessions on or off; a kept one has **Play Recording**.

**How long they're kept:** **Keep For** (30 days to start) and **Most
Space** (10 GB to start), under Record Sessions. A recording goes once it's
older than Keep For, and once they take more than Most Space, the oldest go
first, checked as each one arrives and every day. Space held for
recordings still arriving counts too. No one computer may take more than
half of Most Space: past that, its own oldest go first, so one computer
can't push the others' recordings out; a single recording bigger than half
is refused, and a computer's next one waits while its others still
arriving would take it past half. A recording that never finishes arriving
goes after a week. The page says how much
they take and where: the `recordings` folder in the server's data folder
(`/data/recordings` in Docker, so in the `periscope-data` volume; plan
space for it). A recording takes what the session sent: about 1 GB an
hour for a busy 720p screen (more at higher resolutions and for video),
far less for a still desktop. While it's still arriving a
recording says how far along it is.

**When something goes wrong** the recording says so: "Cut short: the
computer restarted or its agent stopped." (what was written before is kept),
"Cut short: the computer's disk was full.", or nothing at all could be kept.
The agent keeps at most 20 GB of recordings waiting to be sent, and less
on a disk running out of room (it always leaves 1 GB free); beyond that it
drops the oldest, and tells the server, which lists each one as "Removed
unsent". With Record Sessions turned off, the server takes no new
recordings, only those made before it was turned off (within a week, for a
computer that was offline). A computer that has left the server, or that
the server no longer knows, records nothing. A computer with an older agent
can't record: admins are told "Update the agent on Desk to record its
sessions." when connecting, its sessions go on unrecorded, and Activity says
so once an hour per computer. Remote desktops (RDP, VNC) and SSH sessions
through the server aren't recorded by the server.

## Help Someone

**Help Someone** (beside Add on Computers, in the web console and the app
alike) gives you a nine-digit code for a one-off support session, good for
an hour. Read it out: the person opens your server's
**/help** page, types it, and follows what it shows (one command to run on
Linux). Or send them the link instead (**Share** sends it from a phone, in
the app and the browser alike). On a phone they can also point the camera
at the QR code under the code: it opens the same link, with nothing to
type (handy when you're there with them, or on a video call). You see when they've opened the
page, and when their computer is ready. The dialog says until when the code
works; once it has run out it says so, with **Get a New Code**, and
**Cancel Code** takes a code back at once (it stops working, and its page
says so). Nothing is installed, and a code
on their screen lets them check it's you. Disconnecting doesn't end it:
their computer (or phone) waits, so you can connect again without a new
code. When they close it (or stop sharing), the session ends; its entry
stays on Computers for up to 10 minutes, so a moment's network trouble
doesn't end it, then leaves the list, and Activity says the help session
ended. While you help a computer, the person there sees each file you send
or download in its window and can stop them by typing `/stop`. Each code
works once, and tries are limited (from any one connection, and across
the whole server), so a code can't be guessed in its hour; if someone tries
too many, codes pause for a few minutes, and the link still works.

**More than one helper, on a Windows or Linux computer:** a computer being
helped through the agent (Periscope Help or the Linux command) takes up to
6 people, as any computer does (see [Together](browser.md#together)).

- **Invite a Helper**, at the foot of the people sheet and in **More** (so
  it's there before anyone else is on), copies a one-time link for a
  colleague on this server: "Link copied. It works once, for 15 minutes,
  and the person you're helping is asked to allow it." Opened by someone
  signed in to the server, it joins them to the help session watching,
  once the person being helped allows them, as they allowed the first
  helper. Only a helper in the session (or an admin) can make one, and a
  helper who came in through an invite can't invite another ("Only a
  helper in this session can invite another."). Opened by someone not
  signed in yet, it asks them to sign in (with a password or single
  sign-on) and then carries on to the help session. The link works for one
  person, the first to connect with it, even if two open it at once: after
  that, only they can use it again, to reconnect, for as long as the help
  session lasts. A link that's used or has run out says "This Invite
  Doesn't Work" with "That invite has been used or has run out. Ask for a
  new one."
- **Opening an invite you were sent:** click it, or paste it into
  **Help Someone > I Have a Helper Invite** (under Help Someone's intro, in
  the web console and the Periscope app). The invite is checked first
  ("Checking the invite…"), then the help session opens and the person
  being helped is asked to allow you. The Periscope app opens it the same
  way, signed in to that server; signed out, paste it into **Sign In >
  I Have an Invite or Reset Link**, which signs you in to its server
  ("Sign in to remote.example.com to open the helper invite.") and then
  opens it. In the app, an invite for another server than the one you're
  signed in to says so; the web console opens it at that server instead.
- **Hand Over:** the helper in control can hand over to another helper on
  the session (their row in the people sheet, asked first: "Hand Over to
  Sam?"). Sam gets control, and the one who handed over leaves: "You handed
  Desk over. Your session ended." The person being helped stays connected,
  and their help window says "Sam is helping you now."
- Activity records "Alex invited a helper to Desk", "Sam joined Desk from a
  helper invite" and "Alex handed Desk over to Sam".

A phone being helped (the Android app) and a browser sharing its screen
(Share My Screen) have one helper at a time: a second helper is told so in
In Use ("Alex is helping on Desk. A phone or browser being helped has one
helper at a time, so connecting here ends their session."), with
**Cancel** or **Connect Anyway**, and Invite a Helper isn't offered there.
Connect Anyway asks the person being helped about the new helper (the
first keeps watching until they allow it), then the first helper's session
ends.

**On any computer, in the browser:** the /help page on a Windows PC, a
Mac, a Chromebook or a Linux computer offers **Share My Screen** (Chrome,
Edge, Firefox or Safari, nothing installed). The person picks their whole
screen or one window, and the page waits for you. When you connect, they're
asked first, with the same check code on both screens. You see what they
share in your usual session, in the app or the browser, as a help session
you can only watch: a click or tap on the picture **points** (a ring shows
on their page where you clicked), and chat works both ways, as a session's
chat does (names and times, links, Sent and Seen, typing dots; see
[Chat](browser.md#chat)). **Draw** works too (see [Drawing on the
screen](input.md#drawing-on-the-screen)): your strokes show over the
picture of what they share on their page, with "(your name) is drawing"
while you draw, and the first time a note tells them it shows on that page
only, not over their other windows (a browser can't draw there). A message they write before you're in waits, said
as "Waiting for someone to join", and goes when you connect. While the page
isn't in front, a message chimes and, once they've allowed it (the browser
asks the first time they send one), is a notification too. **Pop Out**
(Chrome and Edge) puts the page in a small window over their other apps, so
they see your pointing, your messages and the question while they work.
**Stop Sharing**, or the browser's own stop button, ends the help session
at once (no ten-minute wait). A reload while it's waiting carries on as the
same session. The page needs your server's `https://` address: browsers
share a screen only from a secure page. Phones can't share a screen from a
browser; they use the app.

**Control, on Windows and Linux:** under the steps, **Let (your name)
Control This Computer** offers the way to hand you control. On Windows
it's **Periscope Help**, a download from your server with the help link
built in: they open it, and nothing is installed. It asks before you
connect, with the code, and ends when they close its window (they can
delete the file then). On Linux it's the one command: it downloads the
agent into a temporary folder and runs it in the terminal for this session
only, as the person who ran it, with nothing installed; closing the
terminal or pressing Ctrl+C ends it, and what it downloaded is removed then.
A Chromebook isn't
offered either (the agent doesn't run on ChromeOS): it shares its screen,
as a Mac does. The same button is
on the page while you watch, so they can hand over without a new code:
once Periscope Help (or the command) is running, your session offers
**Connect**, in the app and the browser alike, to their computer's own
entry, where you have control. They can then stop sharing in the browser.
Periscope Help needs the Windows build in the server's agents folder (see
[Agent builds](#agent-builds)). It isn't code-signed, so Windows warns
about it the first time (and the browser may call it not commonly
downloaded): they keep it, then choose **More info**, then **Run anyway**
(see [Troubleshooting](troubleshooting.md#in-a-browser)).

**Keeping Periscope Agent:** when a help session shared from the browser
ends, on Windows or Linux, the page asks the person whether to **Keep
Periscope Agent**, so you can help again without a new code, and says
that nothing is installed on their computer now. Nothing is
installed unless they choose it: **Keep Periscope Agent** opens your
server's install page for that computer (as an install link would), set to
**Ask Every Time**, so they're asked before anyone connects; with **No
Thanks** nothing is installed, and the install link it would have used
runs out within the hour. (Not on a Chromebook, which the agent doesn't
run on.) The computer then shows on your Computers list like
any other, and they can uninstall it whenever they like.

### Session Reports

Every help session leaves a **Session Report** when it ends: what happened,
in time order, for the helpers who were in it (who made the link, or were
let in by the person at the computer) and for admins. Open them
from **Session Reports** (under Help Someone's intro, "Earlier help
sessions?", and at the top of Activity for an admin), or with **View
Report** on a help session's entries in Activity (shown where there's a
report you can open, so not on help sessions from before reports or ones
you weren't in). The web console and the
app show the same report.

- **Summary:** the computer (its name and system, from About), who asked
  for help, when it started and ended, how long it took, and how it ended:
  "The person being helped ended it", "Sam ended it" (End Help Session) or
  "The connection was lost".
- **People:** every helper who joined (the first one, anyone who came from
  Invite a Helper, marked **Invited**), from when to when.
- **Timeline:** each question at the computer and the answer ("Sam was
  allowed in", "Kim wasn't allowed in", with when it was asked), the chat
  from both sides with names and times (a picture shows as "(picture)"),
  Draw (once per helper), each file sent to or fetched from the computer
  with its size (and whether it was stopped, canceled or didn't finish),
  how many times the clipboard was used each way (never what was in it),
  and what Activity records for that computer during the session: control
  given and handed over, Run Command, notes, Restart or Power, Privacy Mode
  and Block Keyboard and Mouse turned on and off.
- **Technical Log:** the agent's log for that session, folded away, with
  **Copy** and **Download**.

**Export** saves the report as a text file, a CSV file (one row per moment:
Time, Who, What Happened, Details) or JSON; in the web console **Print**
prints it (the page is laid out for paper). A report is kept 90 days, then
deleted ("Kept until" at its foot). Someone who wasn't a helper in that
session sees no report for it, unless they're an admin: asking to connect
and being turned away at the computer isn't being in it. When a person is
removed, their reports stay for admins only.

**Where it comes from:** the server knows who connected, who was invited
and how it ended. The chat, files, Draw, the clipboard counts and the log
only pass between the helper and the computer, so the computer's agent
sends them when the session ends (Periscope Help and the Linux command:
the chat is kept to 1 MB, the log to its last 256 KB). The person being
helped is told: "A report of this session, with the chat, goes to the
helper's server." (in the question before each helper connects, and on the
/help page); a phone being helped (the app's Get Help) and a browser
sharing its screen are told "A report of this session goes to the helper's
server." The computer sends its part once, as it ends (Periscope Help on
Windows ends the session first, then sends it within 3 seconds, before
Windows closes its window); its times are put on the server's clock, so a
computer whose clock is off still reads in order. If the agent never sends its part
(it crashed, or was killed), the report says so and has what the server
saw. An older agent sends nothing: "The
computer's agent is older, so its chat and log aren't in this report." A
phone being helped (the Android app) and a browser sharing its screen keep
their chat and files to themselves, so their reports have what the server
saw, said at the top.

### On an Android phone

The person gets help through the Periscope app:
**Get Help** (on You, and in Settings) takes the code and your server's
address, or the /help page opened on the phone has **Open in Periscope**
(and **Get Periscope** to install it, downloaded from your server when it
has the app, otherwise from the releases: see [Agent builds](#agent-builds)). They tap **Start**, and
when you connect they're asked first, with the same check code on both
screens; then Android asks to share the screen, and shows that it's being
shared (with **Stop** in the notification) for as long as it is. The
whole screen is shared, not one app, and it stays on while it is. You see
the phone in your session with **Back**, **Home** and **Recent Apps** on
the toolbar (in More on a narrow screen), and **Notifications** and
**Quick Settings** in More.

To let you tap, swipe and type, they turn on **Periscope Get Help** in
Android's Accessibility settings (the app opens them). If Android says the
setting is restricted, they first open Periscope in Settings > Apps, tap
the menu and choose **Allow restricted settings**. Android 16 won't let it
be turned on during a phone call (the app says so): they hang up, turn it
on, and call back. Installing the app is best done before the call too.
Without it you can only watch, and your session says so; then a click or
tap on the picture **points**: a ring shows on their screen for a moment,
where to tap, and nothing is pressed. Pointing needs control on, or
**Display Over Other Apps** allowed (the app offers it).

**Draw** works on a phone too (see [Drawing on the
screen](input.md#drawing-on-the-screen)): your strokes show over whatever
app is open, with "(your name) is drawing" at the top for a moment, and
nothing under them is pressed. Like pointing, it needs control on or
**Display Over Other Apps** allowed (Android asks once), and the strokes
are gone when the session ends.

The chat on the phone is the same as a session's: names and times, links,
messages of several lines. What they write before you're in, or while
you're gone after a drop, waits ("Waiting for someone to join", or "Waiting
for" you), and goes when you're in. Both sides say Sent, then Seen once
it's on the other's screen, and show three dots while the other types.

Back on the phone (theirs or yours) puts Periscope behind and the session
carries on; **Cancel** or **Stop Sharing** ends it. If your connection
drops, coming back within 30 seconds of the drop lets you straight back in
as you were, without asking them again (the same tab or app session; a new
connection beside one that still works, after a network change, takes its
place quietly); later, they're asked again. Someone else connecting (or
your other tab) is asked first whether to take over, and you go on
watching until they're let in.

On the way in, Periscope asks to post notifications (Android 13 and
later): from **Start** to the end, a notification says Get Help is on, with
**Stop**, and while they're in another app (as they mostly are while being
helped) your messages arrive as notifications they can answer there, and if
you come back after a drop and are asked about again, a notification says
so (tapping opens Periscope, where Allow and Deny are). With notifications
turned off, the app says that Stop is only in Periscope.

When either of you ends it (Periscope swiped away from Recent Apps on the
phone ends it too, and tells you), the phone forgets the server and leaves the
list at once, and what they shared is gone from Periscope; the files you
sent stay in their Downloads. Control (Accessibility) turns itself off, and
Periscope forgets anything typed into a password field. Android won't let
an app take back **All Files Access** or **Display Over Other Apps** by
itself, so the ended page lists whichever is still allowed, each with
**Turn Off**, which opens its setting.

**Files and sound with a phone:** **Send Files** puts files on the phone
(dropped on the picture too); they're saved in its Downloads, and the
person can open each from Periscope. They choose what else you can
reach, and can change it at any time:

- **Only Files I Share** (the default): the files they pick with **Share
  Files With** show in **Browse Files**, in Shared. Nothing else.
- **This Phone, to Look At**: you browse and download anything in the
  phone's storage, but can't change anything. What you send still lands in
  Download, beside what's there and never over it, and only what you sent
  is yours to rename or delete.
- **This Phone, to Change Too**: you can also rename and delete files, and
  put them anywhere.

The phone's storage needs Android's **All files access** for Periscope
(the storage permission on Android 10 and earlier), which the app asks
for when they choose it. Other apps' private folders stay out of reach.
The phone lists every file you send or download as it happens, with how far
it's come and **Stop**: a file stopped on its way to the phone isn't kept,
and you see it as **Stopped** ("They stopped this transfer."). **Share Sound** (off
until they turn it on, Android 10 and later) lets you hear what the phone
plays, never its microphone or a call. A phone's clipboard isn't shared.

## Hosts and the web terminal

The terminal has the app's conveniences: **Find in Terminal** (Ctrl+Shift+F,
with Match Case and Older and Newer) in the scrollback, **Snippets** to type a
saved command, **A− and A+**
for the text size, the same seven **color schemes** as the app (Periscope, Midnight,
Solarized Dark and Light, Gruvbox, Nord, Paper), **Copy**, **Paste**, **Clear** and
**Full Screen**, and on a touch screen a key row: Snippets, Esc, Tab, sticky **Ctrl** and
**Alt**, the arrows, the characters phone keyboards bury, Home, End and
paging, then Copy and Paste. On a phone the terminal has the whole page: one bar with
back, the sessions and **+**; text size, color scheme and Clear behind **Aa**;
and the terminal sized to the room above the keyboard. Two fingers pinch the
text size, as in the app. The text size and scheme are remembered per browser,
as the app keeps them per device, and **Settings > Terminal** has them before a
session too, with **Snippets** to add, edit and delete them. **Settings > Remote
Desktop > Special Keys** (on a touch screen) turns the key row off, with Copy and
Paste back on the bar, and starts a remote desktop without its keys too. In a
host's files, each row's **...** has Rename and Delete.

**What it runs, and its MAC:** once signed in, the server asks the machine over the
same connection what it runs and, on Linux, the MAC address of its network card,
the same way the app asks over its own. What it finds goes on your saved hosts at
that address: the system (its logo and name on the cards, and the right Power
choices, at once), and the MAC for **Wake** where none is set. A host shared with
you is asked too, for its Power in that session, but nothing is saved to it.

**Sessions as tabs:** the **+** above the terminal opens another session, to the same
host or any other saved SSH host, each in its own tab with its own connection and a
dot for how it's doing. What you typed to sign in to a host stays in this page's
memory (and is gone when you leave it), so another session to that host opens
without asking again. The tabs can be [moved and
grouped](hosts.md#moving-and-grouping-tabs), as the app's. Remote desktops open in
your browser's own tabs, which your browser moves and groups.

**Files:** the **Browse Files** button browses the host over SFTP, through the same
connection, starting in the folder the shell is in (as the app's: from the shell's
own report where it sends one, otherwise asked of a Linux machine): open folders,
download, upload (up to 1 GB), make folders, rename and
delete (a folder with all in it). It needs the host to offer SFTP (most do). Each
action is in [Activity](#activity) as the same entries a computer's files make.

**Power:** the **Power** button sleeps, restarts or shuts the machine down over the
same connection, as the app's power menu does: the commands for the machine's system
(Windows included), each tried as the user and then with `sudo`, and the account's
password asked for if `sudo` wants it (the one you signed in with is tried first).
Routers only restart, NAS boxes restart or shut down, and network gear with no shell
has none. It's in Activity too.

Off by default. An admin turns it on under Server > Features > **Web Terminal and Remote Desktops**
(or `PERISCOPE_WEB_TERMINAL=on`); everyone can then add saved hosts (**Add > Add Host**) and
they appear in Computers beside the computers. Each person saves machines there (SSH, SFTP, RDP or VNC, as four tiles; name, address, port, username) and opens an **SSH
terminal** to one in the browser (an SFTP host opens at its files). The server makes the SSH connection, so it
reaches whatever the server can: turn it on only if everyone who signs in may
do that. The password or private key is typed each time (a password manager can
fill it, and **Choose Key File** reads a key from a file) and goes to the
server only to sign in; nothing is kept. A host that asks its own questions
at sign-in (a verification code, say) shows them on the page to answer. When a host turns a sign-in down, the page
says what it takes (a key only, or a password too), and a host that wants a
key and then a password (`AuthenticationMethods publickey,password`) asks for
the password after the key. Each person can have up to 20 web terminals and
file sessions open at once; the next says "You have 20 terminals and file
sessions open. Close one to open another." An idle terminal stays open
behind a reverse proxy: the server pings the page every 25 seconds, so a
proxy that cuts quiet connections after a minute leaves it alone. **Delete** (also **Delete Host** at the bottom of its editor) removes a saved host (from the app too) after asking, and says what goes with it: its trusted key, notes and tags, that anyone it's shared with loses it, and which hosts and computers wake through it. The host's key is remembered the first time
it's trusted (with its fingerprint shown), and a changed key is refused until
the person trusts it again, seeing the key trusted before beside the new one,
as in the app. Opening a terminal is recorded in Activity (the
commands typed are not).

A host can also be opened as a **VNC** or **RDP desktop**: the server runs the
same client the app uses and sends the picture to the page (small changes
sharp, busy ones as JPEG), with the pointer, keyboard, clipboard text and
**Ctrl+Alt+Del** going back, and the desktop following the window's size where
the server allows. An RDP desktop plays the computer's **sound** (**Play Sound**
in the host's Connection Options, and **Mute** or **Unmute** in the session's
More; uncompressed, about 1.5 Mb/s) and can use **Shared Files**: ticked when you connect, it shows on the computer as a drive named
Periscope and in a **Shared Files** panel on the page, where you send, download and
delete files (up to 200 MB each, 1 GB in all; a file of the same name already
there is asked about first: Skip, Keep Both or Replace). It's deleted when you
disconnect. VNC has neither. A certificate is confirmed the first time like an SSH key. Up to ten
desktops are open at once; one whose browser has gone without closing (a phone
that slept or lost its network) is ended after 30 seconds.

The desktop is asked for in your screen's own pixels, so it's sharp on a dense
screen, and an RDP computer draws at your screen's scale unless the host has a
**Text Size on the Computer** of its own (a web console choice; the app
doesn't carry it). Its toolbar opens when the mouse reaches the tab at
the top edge (or with a click or tap, or **Ctrl+Alt+Home** from the keyboard,
which also focuses its first button; **Esc** closes it) and folds away 3
seconds after the pointer or the keyboard leaves it. **Full Screen** in Chrome and Edge also sends your
shortcuts (Alt+Tab, the Windows key) to the computer; hold **Esc** to leave.

**Clipboard:** text copied on the computer lands on your clipboard where the
browser lets the page write it (HTTPS, the page in front); otherwise at your
next click, or with **Copy the Computer's Clipboard** in More. **Ctrl+V**
(**Cmd+V** on a Mac) pastes what you copied here: the text goes to the
computer's clipboard, then Ctrl+V is pressed there. **Send My Clipboard** and
**Type Clipboard Text** in More do it by hand. Text only on this page, up to
100,000 characters (more is said, not sent). **Share Clipboard** in Settings >
Remote Desktop (on unless you turn it off, this browser's choice, as the
app's) turns the automatic part off: nothing is read or written by itself, and
More's items still work.

**If the connection drops** between the server and the computer, or between
you and the server, the page signs in again by itself with what you typed
(kept in that tab only): three tries, after 2, 4 and 8 seconds, under a note
with **Cancel** and **Reconnect Now**. A session ended on purpose at the
computer isn't retried, and neither is a sign-in the computer turns down (a
password changed since). A phone that was in another app long enough for the
server to close its session signs in again at once when you come back. A recording under way is saved when the session drops.

**Microphone:** an RDP host's Connection Options has **Send Microphone** (the
same choice as the app's, kept in step between them). When the computer asks for a
microphone (a call, a recording program), the browser asks to use yours, the page
sends what it hears in 20 ms pieces over the session's connection, and the server
passes it on; a microphone button in the toolbar mutes it and shows when it's live.
It needs the page served over HTTPS (or localhost), as browsers require, and your
voice passes through the server without being kept.

**The look follows you:** with the app's **Sync App Settings** and **Show My Hosts in
the Web Console** on, the theme (system, light or dark), the accent, pure black, less
motion, the terminal's color scheme and **Confirm Before Waking** are the same in the app and the web console:
choose one in either and the other takes it, the newest choice winning. They're kept
on the server as plain choices (nothing secret). Text size and spacing stay per
device.

**Trusted keys:** **Settings > Trusted Servers** lists the SSH host keys and RDP
certificates you've trusted for your saved hosts, by address, with **Forget** (the
next connection shows it and asks again), as the app's Trusted Servers. A key
trusted in the app or on the web is trusted on the other side too, where that side
has none. Two
different ones are never swapped: each keeps its own, and **What Sync Changed** says
so. Fingerprints aren't secret, which is why they travel.

**Quick Connect:** the Add Host form also has **Quick Connect**, which opens an SSH
terminal or a VNC or RDP desktop to an address without saving it. The server holds
it for an hour (so you can reconnect or confirm its key), keeps it out of the lists
and the app's hosts, and then forgets it.

**The app's hosts in the web console:** in the app, **Account >
Synced Connections > Show My Hosts in the Web Console** keeps your SSH, VNC
and RDP hosts and the ones saved here the same list, both ways (an add, edit or
delete on either side reaches the other; edited on both keeps the server's). The
server sees where each host is and its username, never passwords or keys, so this
is separate from the encrypted sync and is off until you turn it on. The app
offers it once, as a card at the top of Account (**Show My Hosts** or **Not
Now**), when it's signed in to a server that has the web terminal on and the
device has hosts to show. A host's settings have **Keep Off the Web Console**
for one only that device can reach (the server makes the connection itself, so it
has to be able to reach each address) or one you'd rather the server not list;
marking a host that was shown takes it off the server and keeps it on the device.

In the web console, mirrored hosts in no group are under **Synced Hosts**
(saying when the app last synced), and the app marks its mirrored hosts
with the sync mark; **Move All to a Group** in that heading's **…** gives
them one.

**Import and export:** **Add > Import Hosts** in the web console reads the same
files as the app's import: Microsoft `.rdp` files, Remmina profiles, an
OpenSSH `~/.ssh/config` and Periscope's own host list. **Export Hosts** (under
**More** at the end of the filters) saves your saved hosts as Periscope's
host list, a JSON file, without passwords or keys (the server has none).

**What a mirrored host carries:** the same on both sides, so a host looks and
works alike in the app and the web console: name, address, port, username, group,
authentication, the display options (quality, desktop size, keyboard layout,
desktop effects), how it connects (Remote Desktop Gateway and its user, sound,
shared files, view only), its **MAC address** (a **Wake** button on the
web) and **Wake Through** (the SSH host, a router say, that sends it), **Send Microphone**, the **favorite** (kept at the top
of its group), **tags**, **notes**, and the system it runs (shown as its logo,
found out by the app). Notes, tags, the favorite, the MAC address and Wake Through are yours alone,
not shown to people a host is shared with. Passwords, keys, jump hosts and
tunnels stay on the device. An app from before these choices syncs only the
display options and leaves the rest as the web console has it.

**When a host changes on both sides:** the app and the web console agree on each
host field by field, against what they last agreed on, so a name changed on your
phone and notes changed on the web both stay. Only when the **same field** was
changed in both places is there a winner: the **newer edit** (each side knows when
it last edited the host). When the times can't tell them apart, the web console's
wins, since it's the one copy every device shares. The loser is never lost:
**Account > Synced Connections > What Sync Changed** in the app lists what came in,
what went out, and each clash with both values, which won and why, and a button to
**take the other value back**. A host deleted on one side is deleted on the other
unless it was edited there since, in which case it stays. Saving a host in the
web console is refused if the app changed it since you opened it (the list then
shows the new copy), and the app's sync leaves a host the web console changed
while it was sending as it is and merges the two on the next pass, so an edit is
never silently written over. The app checks every 10 minutes, when it opens and
5 seconds after you change a host; the web list refreshes every minute while the
tab is in view.

**Groups:** a host can be kept in a group, and a whole
group shared with everyone or chosen people: everything in it opens for them, now
or added later, each with their own password. Groups sync with the app's
when the app's hosts are mirrored, and both share them the same way (a
group's **…** > **Share Hosts in Group**).

**Sharing hosts:** the person who saved a host can share it with everyone on
the server or with chosen people, from its menu's **Share** (in the app and
the web console alike: one Share sheet, with a search once there are many
people). Those people see it in their Computers, marked
shared, and open it, its files and its Power menu with their own password; only
the owner can change, remove or wake it (its MAC address is theirs), and a changed
key or certificate is confirmed by each person. In the app, **Save a Copy** makes
it one of your own hosts on that device.

## Files in the browser

A computer's page has **Files** (for a computer that lets people in right
away): browse its folders, download, upload (up to 100 MB at a time, counted in powers of 1024), make folders, rename and delete, without
opening its screen. Uploads still going when the agent loses its connection
to the server are stopped there and their partial files removed. The server asks the
computer's agent, which reads and writes as the person signed in there (never
as root or SYSTEM). It needs the files right on a share (view-only people
don't have it), and is not offered for a computer set to ask someone there
first, since it would skip that question. Each download, upload and change is
in Activity.

## Share links

A computer's page (and the app's) has **Share Link**: **Make a Link** opens
the choices and **Make and Copy** puts the link on the clipboard. It's a link for someone with
no account to watch that computer for a while (15 minutes to 7 days, and
optionally a number of opens; an open is one visit to the link, however its
viewer ends up connecting, and it covers reconnecting for ten minutes).
They get a watch-only viewer with the computer's sound: no pointer,
keyboard, files, clipboard or chat, though they can **Draw** to point
things out (as "Guest", see [Drawing on the screen](input.md#drawing-on-the-screen)),
and its bar says whose computer it is and how
long is left ("Shared by Alex, 30 min left"), with **Leave**. The computer's
list of links reads the same in the app and the web console ("until 7:44 PM,
3 opens left, made by Alex"), and turning one off says so. A link stays in
that list until its time is up, even with no opens left, and says "someone
is connected now" while its guest is, so **Turn Off** is always there to end
their session. A link that has
run out or been turned off opens a page that says so, and a guest still
connected through it is told at once ("This Link No Longer Works"). By default someone at the computer has to allow
each viewer, with the same code check as any connection; turn that off for a
computer nobody sits at. When the time is up, or you turn the link off, new
opens are refused and a session made through it ends. Links and their use are
in Activity. Only the computer's owner and admins can make them, and not
for a help session.

**Invite**, in a session's people sheet and its **More** menu (see
[Together](browser.md#together)), makes one of these links in a step: one
open, for an hour, not asked at the computer (unless the computer asks every
time), and copies it. Whoever opens it joins whoever's on, watching. It's
listed with the computer's other links, to turn off like any other.

## Syncing connections

Everyone can keep their saved connections (hosts, and if they choose their
passwords and SSH keys, settings and snippets) on the server, as a backup that
a new phone or computer restores from, or that stays in step between their
devices (**Keep in Sync Automatically**, which merges host by host). It is optional: the app keeps working from its own
files, and nothing is sent until the person uses **Account > Synced
Connections > Sync to the Server** in the app.

What the server holds is the app's encrypted backup, locked with a **sync
passphrase** only that person knows. The server can't read it, and neither
can an admin; it only keeps the last five versions (so a bad sync can be
undone) and refuses a push made from an out-of-date copy, so two devices
don't overwrite each other. A forgotten passphrase can't be recovered. The
person can delete what's kept from the same screen (**Delete from the
Server**): syncing stops on that device and, at their next sync, on their
other devices, so none of them puts it back. Their hosts in the web console
(Show My Hosts in the Web Console) and the copies inside the server's own
backups aren't touched; the dialog says so. **Change Sync Passphrase**
encrypts what's kept with a new one and deletes the versions kept under the old
one; the other devices then say where and when it was changed and ask for it. `PERISCOPE_SYNC_MAX_MB` limits a version's size.

A device set not to sync passwords and keys sends the ones already on the
server back unchanged, so the devices that sync them keep them. Restoring the
server from a backup gives its data a new identity: each app then merges what
it holds with what came back (nothing missing from the server counts as
deleted, a host held two ways waits in Changes to Review, and hosts deleted on
purpose stay deleted), so connections added since the backup aren't lost, and
puts the result back. **Update the Periscope apps before restoring:** once a
server has been restored (or someone used Delete from the Server), an app from
before this release can't sync to it and says to update. Hosts gone from the server all at once without word from another
device that they were deleted stay on a device too (it says so under Synced
Connections).

## Computer Pictures

The Computers page shows each computer's last picture. The browser viewer sends
a small one (320 pixels wide, about 15 KB) soon after it starts showing, every
minute, and as it closes, and the server keeps the latest for each computer.
Only people who can connect to a computer see its picture, and it goes when
the computer is removed. **Server > Features > Computer Pictures** turns
this off, which deletes every picture. The app sends one too, on every
platform, from a session with a computer on the server, or with one of your
saved hosts the web console has too (when it ends or drops, and every minute
while it's in view).

## Keeping agents up to date

An agent that has just been updated is **on trial**: if the new build fails
to stay up (it crashes, or won't run), it's started up to four times, and
then the build before it is put back and started, so an update can't strand
a computer that nobody is at. (A build that stays up for a minute and a half
is kept.)

On Linux, the service can't change its own program (its unit keeps `/usr`
and `/etc` read-only to it), so the new build puts itself in place from a
unit of its own (`journalctl -u periscope-agent-update` shows how it went),
brings the service's unit up to date and restarts the service. A new build
that doesn't start as the service within 30 seconds is taken back at once,
with the unit it replaced, and Deploy says so; one that starts but keeps
failing is taken back the same way. Because the unit
(`/etc/systemd/system/periscope-agent-system.service`) is written again on
every update, put your own changes to it in a drop-in
(`sudo systemctl edit periscope-agent-system`), which updates leave alone.
If the new build is in place but the service couldn't be restarted on it,
Deploy says that instead of a failed update. A Linux service installed by a much older agent can't update
itself: its update fails with "Read-only file system". Run the install
command from Add Computer on that computer once (or
`sudo periscope-agent install-service` with the new agent), and later
updates work.

On Windows, an update that can't finish leaves the build that was running in
place, and on both systems a download that gets no answer gives up after a
minute. An agent running as the service also restarts itself after an
internal failure, rather than staying offline.

**Deploy** shows each build (its size, the day it was made and its build
hash), each computer's agent version ("Version unknown, offline" for one that
never said) with **Update** for one that's behind, and the deploy keys, each with its install
command ready to copy; **Update All** and **New Deploy Key** sit beside
their headings. After you update the server's image, **Update All** (its count is the online computers that are
behind: only they can be told) sends every online computer the new agent:
it downloads it, checks it, waits until nobody's connected, and restarts
itself. Help sessions aren't listed: there's no agent there to update. In **Computers**, a computer whose agent is older than the server's
says so on its card: admins get **Update Agent** there (pointing at it
says the version it has), which then shows how the update is going
(**Updating…**, after the session if someone is connected, and **Update
Failed: Try Again** if it fails); everyone else sees **Out of Date**.

## Activity

Changes to a computer (name, group, access, tags, offline alerts), to someone's
role, to the server's name and to the password policy keep what they were,
shown as *was to now* under the entry, with **Undo** for an admin. Undo puts it
back only while the thing still has the value that change gave it, so an old
change never overwrites a newer one.

**Activity** (admins) keeps 90 days of who signed in (and failed to), who
connected to which computer and for how long, help sessions, a computer's
who joined a session already going, asked for, gave, took or stopped
controlling a computer and who removed whom (Together: "Sam joined the
session on Desk", "Alex gave control of Desk to Sam", "Alex removed Sam from
Desk"), helpers invited to a help session, joining from an invite and
handing over, a computer's
keyboard and mouse blocked and given back (and how: by the viewer, with
Ctrl+Alt+Del at the computer, or as the viewer left), Privacy Mode turned
on and how it ended (turned off by the viewer, Ctrl+Alt+Del at the computer,
the viewer leaving or their connection dropping, or the agent stopping: each
but the first locked the computer), computers added and
removed, people invited, email addresses changed, settings changed
(a computer's Connection Notices and Lock on Disconnect included), Power
and Restart (Safe Mode too), [Run Command](#run-command), notes left and
read ([Leave a Note](agent.md#leave-a-note)),
[recordings](#recordings) kept, played, downloaded and deleted, ports
forwarded ([Port Forwarding](agent.md#port-forwarding)) and printouts
sent ([Remote Printing](agent.md#remote-printing)), each with
the address it came from. Who gains power is always there, however it happened: someone a sign-in
provider added ("joined, as a member, added by Example ID"), someone a
provider's admin claim made an admin, and every backup downloaded (a backup is
the whole database, password hashes and secrets included), as well as one
fetched with the token for copies elsewhere.
Filter it by kind (**All**, **Connections**, **Sign-Ins**, **Computers**,
**People**), or search it; **Load More** at the end reaches further back. It's grouped by day (Today, Yesterday, then
the date), and the same thing several times in a row is one line with a count
("Wrong password for root, 6 times") and the times from first to last, the
same in the app and the web console. People, invites and deploy keys say when
in words too ("Last active 51 min ago", "works until Friday at 7:34 PM").

### Export Activity

**Export** at the top of Activity saves everything it shows as a file: the
kind you picked and your search (and the one person, when it came from their
page), all of it, not only what's loaded, newest first. Choose **How Far Back**
(**7 Days**, **30 Days**, the default, or **Everything** Activity
keeps) and the format:

- **CSV** opens in a spreadsheet. Its columns are Time (in your time zone,
  with its offset from UTC, as `2026-12-15T09:30:00-05:00`), Person, Computer,
  What (the sentence Activity shows, word for word), Kind (the entry's code,
  as `sign_in_failed`), Details (what a change was, and Undone) and Address
  (where it came from). It's UTF-8 with a byte order mark, so Excel reads
  names like "José Müller" right, and any field that starts like a formula
  (`=`, `+`, `-`, `@`) gets an apostrophe in front, so a name someone chose
  can't run as one in a spreadsheet.
- **JSON** has the same fields, then everything the server keeps for each
  entry (its id, the time in seconds, the raw details), for scripts.

A person's page has **Export Activity** under Recent Activity (only what they
did), and a computer's page under History (everything about that computer).
The file is named for what's in it: `periscope-activity-2026-12-15.csv`, or
`periscope-activity-2026-12-15-Desk.csv` for one computer or person. A big
export counts up as it goes ("Exporting 2,400 entries…") and can be
canceled; if the server can't be reached it says why, with **Try Again**. The
web console downloads the file; the app asks where to save it (on Android,
the system's file picker, which can save to Downloads or a cloud drive).

The owner of a computer who isn't an admin can export its History from its
page too, and gets what its History shows them: connections, updates,
sharing and changes, without addresses. Nothing else of Activity is theirs to
export. The export asks the server for 1,000 entries at a time
(`GET /api/activity?limit=1000&since=...&device=...`); an older
server still exports right for an admin, more slowly, and a member is
told to update it.

## Server Log

**Server > Diagnostics > Server Log** in the web console and the app (admins): the latest lines the server
wrote to its output (2,000 at most, and 256 KB at most, so it can be read whole),
newest at the bottom, with a filter, **Wake Only**, **Copy**,
**Save** (Save or Share in the app) and **Refresh**. It's kept in memory only,
so a restart starts it empty, and `docker logs` has the same lines.

Every wake writes a set of `wake:` lines: who asked, the computer or host, its MAC
addresses and the address it's woken at, the networks its agent reported (those a
wake can't use marked), where the server is and whether that counts as the
computer's network, which agent computers were asked to pass it on and which were
skipped (with their addresses), the Wake Router chosen and why, the router's
interfaces and the ones chosen, the command run there with its exit status and
errors, the address a unicast went to, and the result. For example:

```
2026-10-03T14:06:00Z wake: DESK-OFFICE: asked by alex (computer #3)
2026-10-03T14:06:00Z wake: DESK-OFFICE: networks it reported: Ethernet 192.0.2.106 00:00:5e:00:53:22 wired; vEthernet (Default Switch) 172.20.48.1 00:00:5e:00:53:03 virtual (not used)
2026-10-03T14:06:00Z wake: DESK-OFFICE: MACs 00:00:5e:00:53:22 (from the agent's report), target 192.0.2.106
2026-10-03T14:06:00Z wake: DESK-OFFICE: server at 172.18.0.2, not on its network, so it doesn't broadcast itself
2026-10-03T14:06:00Z wake: DESK-OFFICE: agents: none of the owner's computers with the agent is online
2026-10-03T14:06:00Z wake: DESK-OFFICE: route: through Wake Router Router at 192.0.2.1:22 (matched network 192.0.2.0/24)
2026-10-03T14:06:01Z wake: DESK-OFFICE: result: sent through Router on br0
```

`GET /api/server-log` returns the same as plain text (admins only); `?filter=wake`
keeps the lines that contain it. The answer to a wake (`POST /api/devices/{id}/wake`
or `/api/hosts/{id}/wake`) carries that wake's lines as `log`, on an error too.

## Connections: direct or relayed

Each connection first tries to go straight between the device and the
computer: on the same network, and across the internet where the routers
allow (both ends learn their public address from a public service, STUN).
Where that isn't possible, it goes through the server's relay, still
encrypted end to end. **Session Info** in a session says which it is.

Where only web traffic gets through (a network that blocks UDP, such as a
hotel's, an office's or a phone hotspot, or a server behind a Cloudflare
Tunnel with no UDP port), a connection that can't go direct or through the
relay over UDP goes over HTTPS instead, through the server's own address,
with nothing more to open: the app and the agent reach the relay over a
WebSocket, still encrypted end to end, and a browser that can't connect
within 8 seconds gets the session through the server. Session Info then
says **Through the server's relay, over HTTPS**. It's slower than the other
ways, and a browser needs the server's `https://` address for it.

**Server > Connection** shows the server's address, the relay's port and
address, and whether it's on.

## Signing in from the app

The app's first launch offers **Sign In to Your Server** or **Use Without a
Server**; later, **Sign In to a Server** is in the menu under you at the
foot of the sidebar (or under **You** on a phone). Give it the server's
address, your username and password (and your two-step code, if it's on).
Pasting the setup link from a new server's log works too: it fills in the
address and, under **Set Up This New Server**, the code. The server's
computers then appear in the Computers list, in their groups. If the server has single
sign-on, its providers are buttons in the same dialog. **Forgot Password?**
is always there: with email set up on the server it sends a reset link, and
without it, it says to ask an admin for one.

### The remote desktop in the browser

A saved VNC or RDP host opens in a full-window viewer built like the app's
session screen: a tab at the top folds the toolbar away. The toolbar has the
touch mode (on a touch screen), **Actual Size** or **Fit to Window**, **Full
Screen** (Alt+Tab and the Windows key go to the computer), **Show Keyboard**
and **Show Special Keys** (on a touch screen), **Picture-in-Picture** where the
browser has it, and **More**: View Only (or **Take Control**), the
microphone's mute, **Capture Mouse**, Send Ctrl+Alt+Del (or **Ctrl+Alt+End**),
Type Clipboard Text, Send My Clipboard, Copy the Computer's Clipboard, Send
Files, Browse Files and Shared Files (with an RDP session's drive), **Mute**
(RDP), Save Screenshot, **Record Session** (saved as a WebM file when you
stop), Show Performance, Session Info, Power and Disconnect. On a touch screen
the screen works as a trackpad (drag to move, tap to click, two fingers to
right-click or scroll) or directly, three fingers bring up the keyboard, and
with **Magnifier** on (Settings > Remote Desktop) a press and hold shows a
close-up under your finger on a desktop drawn small. Zoomed in (pinch, or Actual Size on a
desktop bigger than the window), an overview in the corner shows where you
are, as in the app; drag on it to move. **Show Performance** has frames a
second, bandwidth and the round trip, your browser to the server plus the
server to the computer. An RDP host's **Authentication**
(Automatic, TLS only or NLA) is shared with the app's.
**Display Options** (quality, desktop size up to 3840x2160, or the
**Server's Own Size** for VNC, text size on the computer, keyboard layout and
the desktop effects) and **Connection Options** (a Remote Desktop Gateway and
its user, Play Sound, Shared Files, Send Microphone, and **View Only** to
start without control) are kept on the host or chosen for one session.

### Home and remote addresses

**Account > Server Addresses** holds two addresses for
the same server: **Home** (on your home network, for example
`http://192.0.2.10:8080`) and **Remote** (from anywhere, for example
`https://periscope.example.com`). Change either whenever you like. With both
set, the app uses Home whenever the server answers there and Remote when it
doesn't, checking when the app opens, when you come back to it and at most
every 15 seconds while the list refreshes, so it moves by itself as you come and go.
A **Home** or **Remote** pill beside the address, and on the server's heading
in the Computers list, says which is in use. Leave Home blank to always use Remote.
Your sign-in and synced connections stay the same across both.

A saved host that is the same machine as one of the server's computers (the
same address or MAC, or the same name) offers it as another way in: **Connect
Through** the server in the host's sheet while that computer is on, and **Also
Saved on This Device** in the computer's sheet. An offline computer the server
can wake offers **Wake** there too, and every computer has a **Computer Page**.

### Managing the server from the app

Once signed in, the app has the web console's places (Android, Linux and
Windows), in the same sidebar, with what your role can do on the web. On a
phone, **You** lists the ones its four tabs leave out:

- **Everyone:** **Account** (in the menu under you; name, email, password, two-step verification with
  its QR code and recovery codes, the single sign-on accounts you can
  sign in with, added through the browser, and Signed-In Devices, with
  **Open Web Console** to open the same server in your browser) and the
  server's computers in **Computers**, beside your saved hosts (search, add a
  computer with an install link, and open its **Computer Page** to rename it,
  change its group, tags, notes and whether it asks first, share it with
  Control, Files and Clipboard rights, wake it, turn on detailed logging,
  save its log, see its history, [run a command](#run-command) on it,
  [leave a note](agent.md#leave-a-note) and remove it; **Select** in a
  card's menu (a long press opens it) picks several to Wake, Move, Add Tag,
  Remove Tag, Update Agent, Run Command or Remove together).
- **Admins also:** **People** (invite, with an email if the server can send
  one, and each person's page: make admin or member, reset a password, turn
  off someone's two-step, remove), **Deploy** (agent builds, which computers
  are out of date, update them, deploy keys), **Activity** (the same entries and
  wording as the web page, by day, searchable and filtered, with
  [Session Reports](#session-reports), [Recordings](#recordings) and
  [Export](#export-activity) at the top) and **Server**,
  in the web console's sections: Overview, General, Sign-In, Notifications, Features,
  Connection, Server Backups and Diagnostics (with the
  [Server Log](#server-log) and where the server keeps its files).

The app asks the server as you, so it can never do more than the web page
would let you.

## Backups and updates

**Server > Server Backups** in the web console and the app (admins, the same schedule, list, download, restore and restore from a file), keeps copies of everything the server holds:
people, computers, hosts, settings, Activity, and each person's encrypted
synced connections. A backup is one gzipped SQLite file named for when it was
made (UTC), like `periscope-20261002-030000.db.gz`, and it's taken from the
running server, so nothing stops while it's made. The links that let someone
in or add a computer are left out of it: invites, password reset links,
install links, deploy keys, share links and helper invites. A backup that
ends up somewhere else can't be used to get in with one, and a restore never
brings one back.

- **Schedule:** Off, Daily, Weekly (Sundays) or Monthly (the 1st), at a time
  you choose in the server's own time zone (set `TZ`, such as
  `TZ=Europe/Berlin`, in its environment; without one it's the system's,
  which in the container is UTC; the page names the zone and says what the
  time is for you where it differs) and how many to keep
  (the newest 1 to 99 scheduled ones; the older ones are deleted). Backups
  made with **Back Up Now** (`...-manual.db.gz`) and the copy each restore
  makes first (`...-before-restore.db.gz`) keep their own last 5 each, so
  they never push scheduled ones out. A server that was off at
  the scheduled time makes its backup as it starts. Turning a schedule on
  makes the first backup right away.
- **Back Up Now, Download and Delete** for each kept backup. The files are
  readable only by the server's user. **Download** can lock the file with a
  passphrase on the way (typed twice, at least 12 characters, with a strength
  meter and **Generate a Strong One**; leave it empty for the file as it
  is): it's then `periscope-….db.gz.age`, in [age](https://age-encryption.org)'s
  format, so it's safe to keep anywhere, and `age -d` opens it on any
  computer as well as Restore from File does (a file `age` locked itself
  opens too, up to 1 GB of the memory its passphrase asks for). Nobody can
  recover a forgotten passphrase.
- **Restore** puts the server back to how it was at a backup, from the list or
  from a file you bring (**Restore from File**: a backup you downloaded,
  locked or not, or a bare `periscope.db`; a locked one asks for its
  passphrase). It checks the file first (a Periscope database,
  undamaged, not from a newer server), backs the server up as it is now (so a
  wrong choice can be undone by restoring that one), then restarts. Everyone
  is signed out, and no link from the backup's time works again: invites,
  password reset links, install links, deploy keys, share links and helper
  invites are cleared (from an older backup or a bare `periscope.db` that
  still has them, too), so make new ones where you need them (an install
  script made with a deploy key needs a new key). Computers reconnect by
  themselves. People removed since the backup come back as they were then. Apps that
  sync connections merge theirs back in (update them first: older apps are
  turned away from a restored server's sync). The restore is in the restored
  server's Activity. It first checks there is room (about four times the
  backup on the data folder's disk, and twice the database, journal included,
  where backups are kept) and says how much is missing if not. **It needs the server to start itself again**: it exits with code
  75, so Docker's `restart: unless-stopped` (as in `compose.yml`) and a
  systemd unit with `Restart=on-failure` both bring it back.
- **A new server restores too:** on the first-run page, and in the app's
  **Set Up This Server**, **Restore from a Backup Instead** takes the setup
  code and then a backup file (and its passphrase, if it's locked), so moving
  or rebuilding a server doesn't mean setting it up again. Once it's back,
  sign in with an account from the backup.
- **Copies Elsewhere:** **Make Token** gives a token (shown once) for
  fetching a fresh backup without signing in, from a cron job or another
  computer:

  ```sh
  curl -fsS -H "Authorization: Bearer <token>" \
    -o periscope-$(date +\%F).db.gz https://<your server>/api/backups/pull
  ```

  (The `\%` keeps cron from reading `%` as a new line; a shell reads it the
  same as `%`.)

  For a cron job, keep the token out of the command line (and so out of
  `ps` and the crontab): put `Authorization: Bearer <token>` in a file only
  you can read, and use `-H @that-file` in its place. To have the copy
  locked with a passphrase on the way, add an `X-Backup-Passphrase` line to
  that file with the passphrase in base64 (`base64 -w0 < a-file-holding-it`,
  which keeps it out of the shell's history too), and name the file
  `.db.gz.age`.

  Each fetch makes a new backup for itself (the kept ones and their number
  stay as they are), one at a time. **Make a New Token** replaces it (the old
  one stops working), **Turn Off** stops it, and the page says when it was
  last used. Wrong tokens count as wrong tries: too many from one address,
  and it waits a few minutes. Restoring a backup turns copies elsewhere off
  (a token turned off since it was made doesn't come back); make a new one.
- Every backup, schedule change, deletion, restore, token and fetch is in
  [Activity](#activity).

Where backups live matters: by default they're in the `backups` folder of the
data folder, so the same disk has them. A copy elsewhere is what protects you
from losing the disk: set `PERISCOPE_BACKUP_PATH` to another disk or a share
(and mount it into the container), fetch them from elsewhere with a token, or
download them now and then. A backup
holds password hashes and sign-in secrets, so keep the files like the
server's own data. (Synced connections inside it stay locked with each
person's sync passphrase, which the server never has.)

To update:

```sh
docker compose pull && docker compose up -d
```

then **Deploy > Update All** for the agents. Back up first if the release
notes say the data changes.

## Security

- **The setup code** is printed only in the server's log.
- **Passwords** are hashed with Argon2; sign-in sessions are kept as hashes,
  so a copy of the database signs nobody in.
- **Too many wrong tries** (passwords, codes) from one address are held back
  for a while. Only that address is held, so nobody can keep someone else out
  by trying their username; thirty wrong tries a minute for one username from
  everywhere together still hold it. Behind more than one proxy, or none, set
  `PERISCOPE_TRUSTED_PROXIES` so the address is the real one.
- **The web page** is served with a strict content security policy and
  refuses to be framed; changes from another site's page are refused.
- **Agents** sign in with a secret of their own; removing a computer ends
  its access at once.
- **Recordings** kept on the server are seen by admins and the computer's
  owner only, and deleted only by admins; see [Recordings](#recordings).
- **Port Forwarding** is only for a computer's owner and admins, as the
  server says when they connect, and the computer's agent checks every
  target itself: see [Port Forwarding](agent.md#port-forwarding).
- **Run Command** is only for a computer's owner and admins, checked by
  the server for every computer before anything is sent (someone it's shared
  with, a share link or a help session's computer is refused); a command is
  at most 16 KB, and Activity records it before it's sent. The agent takes a
  command only from its own server, over the connection it signed in with,
  and never during a help session. It runs as the agent's account or the
  signed-in person, as chosen, which on a service is SYSTEM or root: turn it
  off for the server in **Server > Features**, or at a computer in its
  agent's settings (**Allow Run Command**).
