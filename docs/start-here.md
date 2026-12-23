# Start Here

From nothing to your first remote session, in five steps. Each links to the
page with the details.

!!! tip "No server needed for your own machines"
    To reach computers that already speak RDP, VNC or SSH, install the app
    and add them as hosts: [Install](install.md), then
    [Adding hosts](hosts.md). The steps below set up Periscope Server, which
    adds the browser, Periscope Agent on each computer, people, share links
    and Help Someone.

## 1. Run the server

On a machine that's always on (a mini PC or a NAS is plenty), with Docker:
download
[`compose.yml`](https://github.com/TraceApps/periscope/blob/dev/rust/crates/periscope-server/compose.yml)
and
[`.env.example`](https://github.com/TraceApps/periscope/blob/dev/rust/crates/periscope-server/.env.example)
(renamed `.env`) into one folder, put in your two addresses, then:

```sh
docker compose up -d
```

How it's reached from outside (a Cloudflare Tunnel or your own reverse
proxy with HTTPS) and the one UDP port for the relay are in
[Running it](server.md#running-it) and
[Behind a reverse proxy](server.md#behind-a-reverse-proxy). The full
walk-through, router and dynamic DNS included, is
[Running Periscope Server](https://github.com/TraceApps/periscope/blob/dev/rust/crates/periscope-server/DEPLOY.md).

## 2. Make your admin account

```sh
docker logs periscope
```

prints a setup link. Open it, then pick your name, a username and a
password. Moving a server you already had? **Restore from a Backup Instead**
on the same page brings it back from one of its backups. See
[Setting it up](server.md#setting-it-up).

## 3. Add a computer

The first page after setup is **Add This Computer**: a one-line command to
run on the computer you want to reach (Linux or Windows). It installs
Periscope Agent, joins it to your server, and the page says when it's in.
Other computers: **Computers > Add > Add Computer**. See
[Adding computers](server.md#adding-computers) and
[Periscope Agent](agent.md).

## 4. Connect in the browser

Select the computer's card, or **Connect** on it: its screen opens in the
browser, with sound, the clipboard and files. See [In a Browser](browser.md).

## 5. Add the app

Install Periscope on your phone or computer ([Install](install.md)), choose
**Sign In to a Server** and enter your server's address. Your computers are
there, and you can add RDP, VNC and SSH hosts beside them. See
[Signing in from the app](server.md#signing-in-from-the-app).

## Next

- Let other people in: [People](server.md#people).
- Help someone who has nothing installed: [Help Someone](server.md#help-someone).
- Keep the server safe and backed up: [Security and Backups](security.md).
- Something not working: [Troubleshooting](troubleshooting.md).
- What's been proven on real hardware, and what only in test setups: [Tested On](tested-on.md).
