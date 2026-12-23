//! Periscope Server: the self-hosted hub for Periscope's agents. People
//! sign in to it, see the computers they may reach, add new ones with an
//! install link, and connect to them from anywhere, through it when there's
//! no direct way.
//!
//! One program: the web interface is built into it (web/, see web.rs), and
//! everything it keeps is one SQLite file in its data folder.
//!
//! Settings, from the environment:
//! * PERISCOPE_DATA: the data folder (./data);
//! * PERISCOPE_PORT: the port for the web interface and the API, and on UDP
//!   the relay (28740: the agent's is 8740);
//! * PERISCOPE_PUBLIC_URL: how people reach it (https://remote.example.com),
//!   which also says whether cookies need HTTPS;
//! * PERISCOPE_TRUSTED_PROXIES: how many reverse proxies are in front (see
//!   activity.rs: whose word is taken for a caller's address);
//! * PERISCOPE_AGENTS: the folder with the agent's builds, for install
//!   links to download (/opt/periscope/agents);
//! * PERISCOPE_RELAY_PORT: the UDP port connections are relayed on, when
//!   the two ends can't reach each other (the same number as the port);
//! * PERISCOPE_RELAY_ADDRESS: where the relay is reached from outside,
//!   "relay.example.com" or with its port, when it isn't where the web
//!   interface is (behind a proxy or a tunnel that doesn't pass UDP); or
//!   "off", with no UDP port forwarded to it;
//! * PERISCOPE_STUN: the public address services the two ends of a
//!   connection ask (comma-separated "host:port"), for connecting straight
//!   across the internet; "off" for none (Cloudflare's and Google's);
//! * PERISCOPE_RELAY_ONLY=1: for testing, every connection is relayed.
//! * PERISCOPE_RELAY_TEST_KBPS=kbit/s[,ms]: for testing, what agents send
//!   through the relay is slowed to that, as over a slow network.

mod activity;
mod alerts;
mod browse;
mod commands;
mod agents;
mod auth;
mod backup;
mod bridge;
mod connect;
mod db;
mod deploy;
mod devices;
mod drive;
mod email;
mod gateway;
mod health;
mod helper_invite;
mod help_report;
mod guard;
mod host_probe;
mod oidc;
mod people;
mod prefs;
mod reach;
mod restart;
mod pictures;
mod relay;
mod screen;
mod server_log;
mod sync;
mod terminal_tools;
mod settings;
mod lock_leave;
mod notes;
mod recover;
mod recordings;
mod share;
mod signed_in;
mod two_step;
mod wake_router;
mod web;

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Instant;

use anyhow::{Context, Result};
use axum::Router;
use axum::routing::{get, post};

/// What every request shares.
pub struct App {
    pub db: Mutex<rusqlite::Connection>,
    /// Cookies marked Secure: the server is reached over HTTPS.
    pub secure: bool,
    /// Wrong passwords lately, by username: how many and since when.
    pub failures: Mutex<HashMap<String, (u32, Instant)>>,
    /// How people reach the server, when it's been told.
    pub public_url: Option<String>,
    /// Where the agent's builds are, for downloading.
    pub agents_dir: PathBuf,
    /// Where the server keeps its data.
    pub data_dir: PathBuf,
    /// Computers connected now, by device.
    pub agents: Mutex<HashMap<i64, agents::Live>>,
    /// Connections (and log requests) waiting for an agent's answer, by
    /// session, with the device asked: only it may answer (agents.rs
    /// take_waiting).
    pub waiting: Mutex<HashMap<u64, (i64, tokio::sync::oneshot::Sender<Result<String, String>>)>>,
    pub relay: Option<Arc<relay::Relay>>,
    pub relay_address: Option<String>,
    pub relay_only: bool,
    /// Public address services for connections (PERISCOPE_STUN).
    pub stun: Vec<String>,
    /// The agent builds' checksums (deploy.rs).
    pub builds: deploy::Builds,
    /// Wrong tries at passwords and codes, by address (guard.rs).
    pub limits: guard::Limits,
    /// Until there's an admin, the code that makes one: in the server's
    /// log, so only whoever runs the server can (auth::setup).
    pub setup_code: Mutex<Option<String>>,
    /// Two-step verification being set up (two_step.rs).
    pub two_step: two_step::Pending,
    /// File requests waiting on a computer's answer (browse.rs).
    pub files: browse::Pending,
    /// The folders web remote desktops share this session (drive.rs).
    pub drives: drive::Open,
    /// Web terminal sessions that are open, for browsing their files and powering them off.
    pub terminals: terminal_tools::Open,
    /// Computers whose detailed logging was changed on their page while they
    /// were away: told when they're next on (agents.rs).
    pub diagnostics_pending: Mutex<std::collections::HashSet<i64>>,
    /// Upgrades to full access asked for on computers' pages, by computer:
    /// where each has got to. Kept here, not with the connection: the
    /// person's agent goes, and the service that replaces it connects anew.
    pub upgrades: Mutex<HashMap<i64, serde_json::Value>>,
    /// Computers restarted through Power, by computer, until they're back
    /// (restart.rs): Restart and Reconnect for every viewer.
    pub restarts: Mutex<HashMap<i64, restart::Restart>>,
    /// Sign-ins just ended (their stored hashes): what each had open (a web
    /// terminal, remote desktop or bridged session) closes (signed_in.rs).
    pub signed_out: tokio::sync::broadcast::Sender<String>,
}

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|v| !v.trim().is_empty())
}

/// PERISCOPE_STUN as set: its list, none for "off", Cloudflare's and
/// Google's when it isn't set.
fn stun_setting(set: Option<String>) -> Vec<String> {
    match set {
        Some(s) if s.trim().eq_ignore_ascii_case("off") => Vec::new(),
        Some(s) => s.split(',').map(|x| x.trim().to_owned()).filter(|x| !x.is_empty()).collect(),
        None => vec!["stun.cloudflare.com:3478".into(), "stun.l.google.com:19302".into()],
    }
}

impl App {
    /// The public address services each end of a connection asks: the
    /// agent, the browser viewer and the app all follow this one list. None
    /// when every connection is relayed (PERISCOPE_RELAY_ONLY).
    pub fn connection_stun(&self) -> Vec<String> {
        if self.relay_only { Vec::new() } else { self.stun.clone() }
    }
}

/// A server for a handler's test: a fresh database in [dir], nothing else
/// running (no relay, no STUN, no computers).
#[cfg(test)]
pub(crate) fn test_app(dir: &std::path::Path) -> Arc<App> {
    let _ = std::fs::remove_dir_all(dir);
    Arc::new(App {
        db: Mutex::new(db::open(dir).unwrap()),
        secure: false,
        failures: Mutex::default(),
        public_url: Some("http://192.0.2.1:28740".into()),
        data_dir: dir.to_path_buf(),
        agents_dir: dir.join("agents"),
        agents: Mutex::default(),
        waiting: Mutex::default(),
        relay: None,
        relay_address: None,
        relay_only: false,
        stun: Vec::new(),
        builds: deploy::Builds::default(),
        limits: guard::Limits::default(),
        setup_code: Mutex::default(),
        two_step: two_step::Pending::default(),
        files: Default::default(),
        drives: Default::default(),
        terminals: Default::default(),
        diagnostics_pending: Default::default(),
        upgrades: Default::default(),
        restarts: Default::default(),
        signed_out: tokio::sync::broadcast::channel(256).0,
    })
}

/// The commands this build knows, beside running the server (no arguments).
const COMMANDS: &str = "Periscope Server. Run with no arguments to start it, or:\n  \
     periscope-server reset-password <username> [--two-step-off] [--passwords-on]\n  \
     periscope-server health   exits 0 if the server on this machine answers";

/// Ok for no arguments or a command this build knows; otherwise what to
/// say (the list of commands), before anything else happens.
fn known_command(args: &[String]) -> std::result::Result<(), String> {
    match args.first().map(String::as_str) {
        None | Some("reset-password" | "health") => Ok(()),
        Some("help" | "--help" | "-h") => Err(COMMANDS.to_owned()),
        Some(other) => Err(format!("Unknown command: {other}\n\n{COMMANDS}")),
    }
}

/// Whether the server on this machine's [port] answers a public page (the
/// setup check the sign-in page asks first) within five seconds.
async fn health_probe(port: u16) -> bool {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    let ask = async {
        let mut s = tokio::net::TcpStream::connect(("127.0.0.1", port)).await.ok()?;
        s.write_all(b"GET /api/setup HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n").await.ok()?;
        let mut head = [0u8; 12];
        s.read_exact(&mut head).await.ok()?;
        Some(&head == b"HTTP/1.1 200")
    };
    tokio::time::timeout(std::time::Duration::from_secs(5), ask).await.ok().flatten().unwrap_or(false)
}

#[tokio::main]
async fn main() -> Result<()> {
    let data = PathBuf::from(env("PERISCOPE_DATA").unwrap_or_else(|| "data".into()));
    let port: u16 = env("PERISCOPE_PORT").and_then(|p| p.parse().ok()).unwrap_or(28740);
    let public = env("PERISCOPE_PUBLIC_URL");
    // periscope-server reset-password <username>: the owner's way back in.
    let args: Vec<String> = std::env::args().skip(1).collect();
    // Anything else on the command line stops here, before anything is
    // touched: a command this build doesn't know (a newer one's `health`,
    // say) must never start a second server on the same data.
    if let Err(said) = known_command(&args) {
        eprintln!("{said}");
        std::process::exit(if args.first().is_some_and(|a| matches!(a.as_str(), "help" | "--help" | "-h")) { 0 } else { 2 });
    }
    if let Some(code) = recover::run(&args, &data, public.as_deref()) {
        std::process::exit(code);
    }
    // periscope-server health: whether the server on this machine answers,
    // for a container's health check (the image has no curl).
    if args.first().map(String::as_str) == Some("health") {
        std::process::exit(if health_probe(port).await { 0 } else { 1 });
    }
    let relay_port: u16 = env("PERISCOPE_RELAY_PORT").and_then(|p| p.parse().ok()).unwrap_or(port);
    let relay = relay::Relay::start(relay_port)
        .await
        .inspect_err(|e| log_line!("no relay: {e:#}"))
        .ok();
    // A restore an admin asked for, before anything opens the database.
    backup::apply_pending(&data);
    let app = Arc::new(App {
        db: Mutex::new(db::open(&data)?),
        secure: public.as_deref().is_some_and(|u| u.starts_with("https://")),
        failures: Mutex::default(),
        public_url: public.clone(),
        data_dir: data.clone(),
        agents_dir: PathBuf::from(env("PERISCOPE_AGENTS").unwrap_or_else(|| "/opt/periscope/agents".into())),
        agents: Mutex::default(),
        waiting: Mutex::default(),
        relay: relay.clone(),
        relay_address: env("PERISCOPE_RELAY_ADDRESS"),
        relay_only: env("PERISCOPE_RELAY_ONLY").is_some(),
        stun: stun_setting(env("PERISCOPE_STUN")),
        builds: deploy::Builds::default(),
        limits: guard::Limits::default(),
        setup_code: Mutex::default(),
        two_step: two_step::Pending::default(),
        files: Default::default(),
        drives: Default::default(),
        terminals: Default::default(),
        diagnostics_pending: Default::default(),
        upgrades: Default::default(),
        restarts: Default::default(),
        signed_out: tokio::sync::broadcast::channel(256).0,
    });
    gateway::forget_temporary(&app.db.lock().unwrap());
    // The restore that made this database, in its own Activity.
    backup::note_restored(&app.db.lock().unwrap());
    alerts::start(app.clone());
    backup::start(app.clone());
    share::resume(&app);
    drive::clear_stale(&app);
    // A sign-in provider the environment describes, as it says.
    oidc::seed_from_env(&app.db.lock().unwrap());
    let users: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM users", [], |r| r.get(0))?;
    if users == 0 {
        let code = devices::readable_token(3);
        let container = std::path::Path::new("/.dockerenv").exists() || std::path::Path::new("/run/.containerenv").exists();
        print!("{}", setup_lines(&code, port, public.as_deref(), &connect::own_addresses(), container));
        *app.setup_code.lock().unwrap() = Some(code);
    }

    let api = Router::new()
        .route("/setup", get(auth::setup_needed).post(auth::setup))
        // Small bodies only: a password and a few names.
        .route(
            "/password-strength",
            axum::routing::post(auth::password_strength).layer(axum::extract::DefaultBodyLimit::max(4096)),
        )
        .route("/login", post(auth::login))
        .route("/logout", post(auth::logout))
        .route("/me", get(auth::me))
        .route("/auth/providers", get(oidc::providers_public))
        .route("/auth/redeem", post(oidc::redeem))
        .route("/forgot", post(email::forgot))
        .route("/email", get(email::get).put(email::set))
        .route("/email/test", post(email::test))
        .route("/alerts", get(alerts::get).put(alerts::set))
        .route("/alerts/test", post(alerts::test))
        .route("/me/sessions", get(signed_in::list).delete(signed_in::end_others))
        .route("/me/sessions/{id}", axum::routing::delete(signed_in::end))
        .route("/me/sso", get(oidc::mine))
        .route("/me/sso/link-ticket", post(oidc::link_ticket))
        .route("/me/sso/confirm/{code}", get(oidc::link_question).post(oidc::confirm_link).delete(oidc::decline_link))
        .route("/me/sso/{provider}", axum::routing::delete(oidc::unlink))
        .route("/me/email", axum::routing::put(oidc::set_email))
        .route("/me/sync", get(sync::status).put(sync::put).delete(sync::delete).layer(axum::extract::DefaultBodyLimit::max(sync::max_bytes().max(1_000_000) + 1_000)))
        .route("/me/sync/{version}", get(sync::get))
        .route("/me/prefs", get(prefs::get).put(prefs::put))
        .route("/oidc/providers", get(oidc::list).post(oidc::add))
        .route("/oidc/providers/{id}", axum::routing::put(oidc::edit).delete(oidc::remove))
        .route("/oidc/password-login", axum::routing::put(oidc::set_password_login))
        .route("/devices", get(devices::list))
        .route("/devices/{id}", get(devices::detail).patch(devices::change).delete(devices::remove))
        .route("/devices/{id}/shares", get(devices::shares).put(devices::set_shares))
        .route("/devices/{id}/diagnostics", post(devices::diagnostics))
        .route("/devices/{id}/wake", post(devices::wake))
        .route("/devices/{id}/wake-via", axum::routing::put(devices::set_wake_via))
        .route("/devices/{id}/share-links", get(share::list).post(share::make))
        .route("/hosts/mirror", get(gateway::mirror_get).put(gateway::mirror_put))
        .route("/hosts/bulk", post(gateway::bulk))
        .route("/hosts/sync", axum::routing::delete(gateway::sync_off))
        // The relay over a WebSocket, where UDP doesn't get through.
        .route("/relay", get(relay::tunnel))
        .route("/hosts/mirror/{client_id}/shares", get(gateway::mirror_shares_get).put(gateway::mirror_shares_put))
        .route("/hosts/shared", get(gateway::shared_get))
        .route("/hosts", get(gateway::list).post(gateway::add))
        .route("/hosts/{id}", get(gateway::one).put(gateway::change).delete(gateway::remove))
        .route("/hosts/{id}/wake", post(gateway::wake))
        .route("/wake-routers/{client}/detect", post(gateway::detect_router))
        .route("/hosts/{id}/reachable", get(gateway::reachable))
        .route("/hosts-reachable", get(gateway::reachable_all))
        .route("/hosts/{id}/terminal", get(gateway::terminal))
        .route("/hosts/{id}/files", get(gateway::files))
        .route("/hosts/{id}/key", axum::routing::delete(gateway::forget_host_key))
        .route("/terminal/{token}/files", get(terminal_tools::list))
        .route("/terminal/{token}/files/download", get(terminal_tools::download))
        .route("/terminal/{token}/files/upload", axum::routing::put(terminal_tools::upload).layer(axum::extract::DefaultBodyLimit::disable()))
        .route("/terminal/{token}/files/op", post(terminal_tools::change))
        .route("/terminal/{token}/power", post(terminal_tools::power))
        .route("/terminal/{token}/folder", get(terminal_tools::folder))
        .route("/hosts/{id}/screen", get(screen::screen))
        .route("/screen-drive/{token}", get(drive::list))
        .route(
            "/screen-drive/{token}/file",
            get(drive::download).put(drive::upload).delete(drive::remove).layer(axum::extract::DefaultBodyLimit::max(201_000_000)),
        )
        .route("/hosts/{id}/shares", axum::routing::put(gateway::share))
        .route("/hosts-folders/share", axum::routing::put(gateway::share_folder))
        .route("/hosts-folders/rename", axum::routing::put(gateway::rename_group))
        .route("/devices/{id}/browse", get(browse::list))
        .route("/devices/{id}/browse/download", get(browse::download))
        .route("/devices/{id}/browse/upload", axum::routing::put(browse::upload).layer(axum::extract::DefaultBodyLimit::max(101_000_000)))
        .route("/devices/{id}/browse/op", post(browse::change))
        .route("/share-links/{token}", axum::routing::delete(share::revoke))
        .route("/share/{token}/connect", post(share::connect))
        .route("/share/{token}/bridge", get(bridge::share))
        .route("/devices/{id}/picture", get(pictures::get).put(pictures::put))
        .route("/hosts/{id}/picture", get(pictures::host_get).put(pictures::host_put))
        .route("/hosts/client/{client}/picture", get(pictures::client_get).put(pictures::client_put))
        .route("/devices/{id}/disconnect", post(devices::disconnect))
        .route("/devices/{id}/restart", post(devices::restart))
        .route("/devices/{id}/power", post(devices::power))
        .route("/devices/{id}/controller-support", post(devices::controller_support))
        .route("/devices/{id}/display-support", post(devices::display_support))
        .route("/devices/{id}/connection-notices", post(devices::connection_notices))
        .route("/devices/{id}/lock-on-disconnect", post(lock_leave::set))
        .route("/commands", post(commands::run))
        .route("/commands/{id}", get(commands::get))
        .route("/commands/{id}/stop", post(commands::stop))
        .route("/devices/{id}/commands", get(commands::for_device))
        .route("/devices/{id}/notes", get(notes::list).post(notes::leave))
        .route("/devices/{id}/notes/{note}", axum::routing::delete(notes::withdraw))
        .route("/devices/{id}/upgrade", post(devices::upgrade))
        .route("/devices/{id}/ping", post(devices::ping))
        .route("/devices/{id}/probe", post(devices::probe))
        .route("/sessions", get(devices::sessions))
        .route("/devices/bulk", post(devices::bulk))
        .route("/devices/{id}/logs", get(devices::logs))
        .route("/people", get(people::list))
        .route("/people/directory", get(people::directory))
        .route("/people/{id}", axum::routing::patch(people::update).delete(people::remove))
        .route("/people/{id}/removal", get(people::removal))
        .route("/people/{id}/reset", post(people::reset_link))
        .route("/invites", post(people::invite))
        .route("/invites/{token}", axum::routing::delete(people::cancel_invite))
        .route("/invite/{token}", get(people::link_info).post(people::accept))
        .route("/me/name", axum::routing::put(people::rename_me))
        .route("/me/picture", axum::routing::put(pictures::me_put).delete(pictures::me_delete))
        .route("/people/{id}/picture", get(pictures::person_get))
        .route("/me/password", axum::routing::put(people::change_password))
        .route("/me/password/first", post(people::set_first_password))
        .route("/me/two-step", post(two_step::start))
        .route("/me/two-step/confirm", post(two_step::confirm))
        .route("/me/two-step/off", post(two_step::turn_off))
        .route("/me/two-step/recovery-codes", post(two_step::recovery_codes))
        .route("/people/{id}/two-step", axum::routing::delete(two_step::reset))
        .route("/activity", get(activity::list))
        .route("/help-reports", get(help_report::list))
        .route("/help-reports/{id}", get(help_report::get))
        .route("/recordings", get(recordings::list))
        .route("/recordings/{id}", get(recordings::get).delete(recordings::remove))
        .route("/recordings/{id}/play", post(recordings::play))
        .route("/recordings/{id}/video", get(recordings::video))
        .route("/activity/{id}/undo", post(activity::undo))
        .route("/deploy", get(deploy::overview))
        .route("/deploy/keys", post(deploy::new_key))
        .route("/deploy/keys/{token}", axum::routing::delete(deploy::revoke_key))
        .route("/deploy/update", post(deploy::update))
        .route("/settings", get(settings::get).put(settings::set))
        .route("/licenses", get(settings::licenses))
        .route("/health", get(health::get))
        .route("/server-log", get(server_log::get))
        .route("/backups", get(backup::overview).post(backup::make_now))
        .route("/backups/schedule", axum::routing::put(backup::set_schedule))
        .route("/backups/token", post(backup::make_token).delete(backup::remove_token))
        .route("/backups/pull", get(backup::pull))
        .route("/backups/upload-restore", axum::routing::put(backup::upload_restore).layer(axum::extract::DefaultBodyLimit::disable()))
        .route("/backups/{name}", axum::routing::delete(backup::remove))
        .route("/backups/{name}/download", get(backup::download).post(backup::download_locked))
        .route("/backups/{name}/restore", post(backup::restore))
        .route("/setup/restore", axum::routing::put(backup::setup_restore).layer(axum::extract::DefaultBodyLimit::disable()))
        .route("/devices/{id}/connect", post(connect::connect))
        .route("/devices/{id}/helper-invites", post(helper_invite::make))
        .route("/devices/{id}/invited", get(helper_invite::invited))
        // The picture over HTTPS, where a browser's WebRTC can't get through.
        .route("/devices/{id}/bridge", get(bridge::device))
        .route("/join-links", post(devices::new_link))
        .route("/join-links/{token}", get(devices::link_status).delete(devices::cancel_link))
        .route("/join/{token}", get(devices::link_info))
        .route("/help-code", post(devices::help_code_link))
        .route("/enroll", post(devices::enroll))
        .route("/agent", get(agents::connect).delete(agents::leave))
        .route("/agent/handoff", post(agents::handoff))
        .route("/agent/report", post(help_report::upload).layer(axum::extract::DefaultBodyLimit::max(help_report::MOST_UPLOAD + 1)))
        .route("/agent/keep", post(agents::keep))
        .route("/agent/recordings", post(recordings::begin).layer(axum::extract::DefaultBodyLimit::max(64 * 1024)))
        .route("/agent/recordings/{key}", axum::routing::put(recordings::piece).layer(axum::extract::DefaultBodyLimit::max(recordings::PIECE + 1)));
    let router = Router::new()
        .nest("/api", api)
        .route("/auth/oidc/{id}/start", get(oidc::start))
        .route("/auth/oidc/callback", get(oidc::callback))
        .route("/join/{token}/install.sh", get(devices::install_script))
        .route("/join/{token}/install.ps1", get(devices::install_ps1))
        .route("/join/{token}/install-service.ps1", get(devices::install_service_ps1))
        .route("/join/{token}/install-user.ps1", get(devices::install_user_ps1))
        .route("/join/{token}/install-service.sh", get(devices::install_service_sh))
        .route("/downloads/{file}", get(devices::download))
        .route("/connect/{id}", get(connect::page))
        .route("/share/{token}", get(share::page))
        .route("/help/{token}/run.sh", get(devices::help_script))
        .route("/help/{token}/Periscope-Help.exe", get(devices::help_exe))
        .fallback(web::serve)
        .layer(axum::middleware::from_fn_with_state(app.clone(), guard::layer))
        .with_state(app.clone());
    activity::start_pruning(app.clone());
    devices::start_help_sweep(app);

    let listener = tokio::net::TcpListener::bind(("0.0.0.0", port))
        .await
        .with_context(|| format!("can't listen on port {port}"))?;
    println!(
        "Periscope Server on port {port}{}, keeping its data in {}{}",
        public.map(|u| format!(" ({u})")).unwrap_or_default(),
        data.display(),
        relay.map(|r| format!(", relaying on UDP port {}", r.port)).unwrap_or_default()
    );
    // Small control messages (the agent's pings, status, input) go out at
    // once rather than waiting on Nagle, so a round trip over this connection
    // is the network's, not tens of milliseconds more, even on a fast network.
    use axum::serve::ListenerExt;
    let listener = listener.tap_io(|tcp| {
        let _ = tcp.set_nodelay(true);
    });
    // The address each request comes from, for the activity log.
    axum::serve(listener, router.into_make_service_with_connect_info::<std::net::SocketAddr>())
        .with_graceful_shutdown(asked_to_stop())
        .await?;
    Ok(())
}

/// What the server says on first start: a link to set it up for each way to
/// reach it, with the code after `#` (so it never goes to a proxy or an
/// access log, and the page fills it in), then the first as a QR code to
/// scan from a phone, and the code alone for any other address.
fn setup_lines(code: &str, port: u16, public: Option<&str>, addresses: &[std::net::Ipv4Addr], container: bool) -> String {
    let mut links: Vec<String> = Vec::new();
    if let Some(p) = public {
        links.push(format!("{}/setup#{code}", p.trim_end_matches('/')));
    }
    // In a container its own addresses are the container's (172.17.x.x on
    // Docker's bridge), which nothing outside reaches: the machine running
    // it is named instead, and only a public address is drawn as a QR code.
    if !container {
        links.extend(addresses.iter().map(|a| format!("http://{a}:{port}/setup#{code}")));
    }
    let scannable = !links.is_empty();
    if container {
        links.push(format!("http://<the machine running Docker>:{port}/setup#{code}"));
    }
    links.push(format!("http://localhost:{port}/setup#{code}"));
    let mut out = String::from("First run: open one of these in a browser to set up Periscope:\n");
    for l in &links {
        out.push_str(&format!("  {l}\n"));
    }
    if container {
        out.push_str(&format!("  (use the published port if you mapped {port} to another)\n"));
    }
    if scannable && let Ok(qr) = qrcode::QrCode::new(links[0].as_bytes()) {
        // Drawn in light on the (usually dark) terminal: what a scanner
        // expects to see as the code's light squares.
        use qrcode::render::unicode::Dense1x2;
        out.push_str(&qr.render::<Dense1x2>().dark_color(Dense1x2::Light).light_color(Dense1x2::Dark).quiet_zone(true).build());
        out.push('\n');
    }
    out.push_str(&format!("Or any address of this machine, with the setup code {code}\n"));
    out
}

#[cfg(test)]
mod first_run_tests {
    #[test]
    fn the_setup_lines_carry_the_code_in_each_link() {
        let lines = super::setup_lines("K7Q2M-X9PDA-3RT8C", 28740, Some("https://remote.example.com/"), &["192.0.2.10".parse().unwrap()], false);
        assert!(lines.contains("https://remote.example.com/setup#K7Q2M-X9PDA-3RT8C"));
        assert!(lines.contains("http://192.0.2.10:28740/setup#K7Q2M-X9PDA-3RT8C"));
        assert!(lines.contains("http://localhost:28740/setup#K7Q2M-X9PDA-3RT8C"));
        assert!(lines.contains("setup code K7Q2M-X9PDA-3RT8C"));
        assert!(lines.contains('\u{2580}') || lines.contains('\u{2584}') || lines.contains('\u{2588}'), "a QR code");
    }

    #[test]
    fn in_a_container_its_own_addresses_are_left_out() {
        // Docker's bridge: the container's address reaches nothing outside.
        let lines = super::setup_lines("K7Q2M-X9PDA-3RT8C", 28740, None, &["172.17.0.2".parse().unwrap()], true);
        assert!(!lines.contains("172.17.0.2"));
        assert!(lines.contains("http://<the machine running Docker>:28740/setup#K7Q2M-X9PDA-3RT8C"));
        assert!(lines.contains("http://localhost:28740/setup#K7Q2M-X9PDA-3RT8C"));
        // Nothing a phone could open: no QR code.
        assert!(!lines.contains('\u{2580}') && !lines.contains('\u{2584}') && !lines.contains('\u{2588}'));
        // With a public address, that one is drawn.
        let public = super::setup_lines("K7Q2M-X9PDA-3RT8C", 28740, Some("https://remote.example.com"), &["172.17.0.2".parse().unwrap()], true);
        assert!(public.contains("https://remote.example.com/setup#K7Q2M-X9PDA-3RT8C"));
        assert!(public.contains('\u{2580}') || public.contains('\u{2584}') || public.contains('\u{2588}'));
    }

    #[test]
    fn with_no_address_but_localhost_there_is_no_qr_code() {
        let lines = super::setup_lines("K7Q2M-X9PDA-3RT8C", 28740, None, &[], false);
        assert!(lines.contains("http://localhost:28740/setup#K7Q2M-X9PDA-3RT8C"));
        assert!(!lines.contains('\u{2580}') && !lines.contains('\u{2584}') && !lines.contains('\u{2588}'));
    }
}

/// Done when the server is asked to stop: Ctrl+C in a terminal, or SIGTERM,
/// which is what `docker stop`, a compose update and systemd send. In a
/// container the server is process 1, which gets no signal it hasn't asked
/// for: unasked, every stop waited out Docker's ten seconds and was killed.
async fn asked_to_stop() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{SignalKind, signal};
        match signal(SignalKind::terminate()) {
            Ok(mut term) => {
                tokio::select! {
                    _ = tokio::signal::ctrl_c() => {}
                    _ = term.recv() => {}
                }
            }
            Err(_) => {
                let _ = tokio::signal::ctrl_c().await;
            }
        }
    }
    #[cfg(not(unix))]
    {
        let _ = tokio::signal::ctrl_c().await;
    }
    log_line!("stopping");
    // What's under way gets a moment to finish, not for ever: a download to
    // someone who stopped reading, an upload that stalled or a session that
    // stays open would hold the process until whatever looks after it runs
    // out of patience and kills it (ten seconds, for Docker). Backups are
    // written beside their name and renamed when whole, so one cut short
    // leaves nothing half made.
    std::thread::spawn(|| {
        std::thread::sleep(STOP_WITHIN);
        log_line!("stopped with requests still open, after {} s", STOP_WITHIN.as_secs());
        std::process::exit(0);
    });
}

/// How long requests under way get to finish once the server is asked to
/// stop.
const STOP_WITHIN: std::time::Duration = std::time::Duration::from_secs(5);

#[cfg(test)]
mod health_probe_tests {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    /// A one-request server on a free port that answers [reply].
    async fn answering(reply: &'static [u8]) -> u16 {
        let l = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let port = l.local_addr().unwrap().port();
        tokio::spawn(async move {
            let (mut s, _) = l.accept().await.unwrap();
            let mut buf = [0u8; 256];
            let _ = s.read(&mut buf).await;
            let _ = s.write_all(reply).await;
        });
        port
    }

    #[tokio::test]
    async fn healthy_only_when_it_answers_ok() {
        assert!(super::health_probe(answering(b"HTTP/1.1 200 OK\r\ncontent-length: 2\r\n\r\n{}").await).await);
        assert!(!super::health_probe(answering(b"HTTP/1.1 500 Internal Server Error\r\n\r\n").await).await);
        // Nothing listening.
        let free = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await.unwrap().local_addr().unwrap().port();
        assert!(!super::health_probe(free).await);
    }
}

#[cfg(test)]
mod command_tests {
    use super::known_command;

    fn args(a: &[&str]) -> Vec<String> {
        a.iter().map(|s| (*s).to_owned()).collect()
    }

    /// An unknown first word stops before the server starts (a later
    /// build's `health` run by an older one ran its whole startup: restores,
    /// Shared Files cleared, the scheduler).
    #[test]
    fn only_known_commands_go_on() {
        assert!(known_command(&args(&[])).is_ok());
        assert!(known_command(&args(&["reset-password", "rig"])).is_ok());
        assert!(known_command(&args(&["health"])).is_ok());
        for unknown in [&["healthcheck"][..], &["serve"], &["--port", "1"], &["status"]] {
            let said = known_command(&args(unknown)).unwrap_err();
            assert!(said.contains("Unknown command") && said.contains("health"), "{said}");
        }
        assert!(known_command(&args(&["--help"])).unwrap_err().contains("reset-password"));
    }

    #[test]
    fn the_stun_setting_is_a_list_off_or_the_defaults() {
        let set = |s: &str| super::stun_setting(Some(s.to_owned()));
        assert_eq!(set("off"), Vec::<String>::new());
        assert_eq!(set("OFF"), Vec::<String>::new());
        assert_eq!(set("192.0.2.53:3478, stun.example.com:3478"), ["192.0.2.53:3478", "stun.example.com:3478"]);
        assert_eq!(super::stun_setting(None), ["stun.cloudflare.com:3478", "stun.l.google.com:19302"]);
    }
}
