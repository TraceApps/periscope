# Running Periscope Server

One container on a machine that's always on (a mini PC is plenty), reached
through a Cloudflare Tunnel (or any reverse proxy with HTTPS), with one UDP
port forwarded on the router for the relay.

## What goes where

| What | How it's reached |
|---|---|
| Web interface, app sign-in, agents' connections | HTTPS, through the tunnel to port 28740 |
| Relay (connections that can't go direct) | UDP 28740, forwarded on the router to this machine |

A Cloudflare Tunnel carries HTTPS and WebSockets but not UDP, which is why the
relay needs the port forward. Connections that can go direct (on the same
network, and across the internet where the routers allow it) don't touch the
relay at all.

## 1. Let the server pull the image

While the repository is private, the image is a private package on GitHub's registry,
`ghcr.io/traceapps/periscope-server:dev`. On the server, sign in to it
once, with a GitHub token that can read packages (Settings > Developer
settings > Personal access tokens > Tokens (classic), scope
`read:packages`); Docker keeps the sign-in:

```sh
docker login ghcr.io -u YOUR-GITHUB-USERNAME
```

## 2. The compose file and your addresses

Put `compose.yml` in a folder on the server, and beside it a `.env`:

```sh
PERISCOPE_PUBLIC_URL=https://periscope.example.com
PERISCOPE_RELAY_ADDRESS=home.example.com:28740
```

- `PERISCOPE_PUBLIC_URL` is the tunnel's public hostname.
- `PERISCOPE_RELAY_ADDRESS` is your home's address from outside and the
  forwarded UDP port, or `off` until you forward one (then connections from
  outside work only where the two ends can reach each other directly). A hostname that follows your IP is best: many routers
  have one free (often under WAN > DDNS), such as `home.example.com`. It's looked up at
  each connection, so a changed IP is picked up by itself.

Email and single sign-on can go in the same `.env` (see `.env.example`, and
[the table of settings](https://github.com/TraceApps/periscope/blob/dev/docs/server.md#settings-from-the-environment)).
Whatever is set there shows locked in the web page's Server settings, and takes the setting away
from the web page until you remove it.

(Without a registry: `tool/deploy_server.sh user@server` from your PC
copies the image straight across over SSH and does this step too.)

## 3. The tunnel and the router

- **Cloudflare Tunnel**: add a public hostname (`periscope.example.com`)
  whose service is `http://<this machine>:28740`. WebSockets are on by
  default; nothing else to set. Leave Cloudflare Access (or any other login
  page) off this hostname: the agents, the app and the links you send can't
  get past it. See [No login page in front of it](https://github.com/TraceApps/periscope/blob/dev/docs/server.md#no-login-page-in-front-of-it).
  Your own reverse proxy instead (nginx, Caddy) needs WebSockets passed on:
  see [Behind a reverse proxy](https://github.com/TraceApps/periscope/blob/dev/docs/server.md#behind-a-reverse-proxy).
  With a proxy in front of the tunnel, or nothing in front of the server at
  all, set `PERISCOPE_TRUSTED_PROXIES` (2, or 0) so sign-in limits and
  Activity see people's real addresses.
- **Router**: forward **UDP** port 28740 to this machine (ASUS: WAN >
  Virtual Server / Port Forwarding, protocol UDP).

## 4. Start it and set it up

```sh
docker compose pull && docker compose up -d
docker logs periscope
```

The log says `First run: open one of these in a browser to set up
Periscope`, with `https://periscope.example.com/setup#XXXXX-XXXXX-XXXXX`
first and a QR code of it. Open it (the setup code comes with the link) and
make your admin account. The code only works until an admin exists, so nobody who finds the
server first can take it. `docker ps` shows the container as healthy once
the server answers (the image checks itself with `periscope-server health`).

Then, in **Server > Connection** on the web page, it should show
your public address and the relay address as set. Consider turning on
two-step verification for your account (**Account**), and **Strong**
passwords (**Server > Sign-In**) before inviting anyone.

## 5. Your computers and the app

- **Add Computer** on the web page gives a one-line install command for each
  computer (Linux or Windows). The agent runs from then on (on Windows as a
  service for the whole computer, by default).
- In the Periscope app: **Sign In to a Server** (in the menu under you) with
  `https://periscope.example.com`. The server's computers appear in your
  Computers list.

## Updating

```sh
docker compose pull && docker compose up -d
```

Then **Deploy > Update All** on the web page brings every computer's agent
to the new image's build.

## The data folder's owner

The server runs as a regular user, never root: user and group 1000 unless
`PUID` and `PGID` say otherwise (match them to your other containers so
everything in one folder has the same owner). On start it gives its data
folder to that user, so a folder on the host works as well as a volume,
even one Docker made owned by root. Starting it with compose's `user:`
instead works too; then the folder must already be that user's.

## Locked out

If the only admin can't sign in (a forgotten password, or a lost phone and
recovery codes), make a one-time reset link on the server's machine:

```sh
docker exec -u 1000 periscope periscope-server reset-password <username>
```

Add `--two-step-off` to turn two-step verification off for that account
too. See [Locked out](https://github.com/TraceApps/periscope/blob/dev/docs/server.md#locked-out).

## Where things are

- Everything the server keeps is one SQLite file in the `periscope-data`
  volume (`/data/periscope.db`). Back that volume up.
- `docker logs periscope` has who joined, connected and left; the web page's
  **Activity** has the same for admins, for 90 days.
