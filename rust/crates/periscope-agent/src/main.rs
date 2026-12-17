//! Periscope's host agent: this computer's screen, sound and input for the
//! Periscope app and browser viewer, over WebRTC, on Linux and Windows.

#[macro_use]
mod logs;
mod session_report;
mod recording;
mod about;
mod controller_support;
mod display_support;
mod block;
mod boost;
mod boot;
mod access;
use periscope_stream::adapt;
mod capture;
mod carry;
mod card;
mod chat;
mod command;
mod power;
mod privacy;
mod decode;
mod diagnostics;
mod encode;
mod files;
mod follow;
mod forward;
mod help_link;
#[cfg(target_os = "linux")]
mod hostd;
mod joining;
mod lock_leave;
mod notes;
mod os;
mod probe;
mod serve;
mod server;
mod settings;
mod stage;
mod taking;
mod together;
mod physical;
mod pen;
mod print;
mod uninstall;
mod update;
mod upgrade;
mod wol;

// Each system's own: Linux's here, Windows' in win/ under the same names.
#[cfg(target_os = "linux")]
mod approve;
#[cfg(target_os = "linux")]
mod audio;
#[cfg(target_os = "linux")]
mod clipboard;
#[cfg(target_os = "linux")]
mod gamepad;
#[cfg(target_os = "linux")]
mod gpu;
#[cfg(target_os = "linux")]
mod machine;
#[cfg(target_os = "linux")]
mod service;
#[cfg(target_os = "linux")]
mod tray;
#[cfg(target_os = "linux")]
mod va;
#[cfg(target_os = "linux")]
mod virtual_display;

#[cfg(windows)]
mod win;
#[cfg(windows)]
use win::{approve, audio, clipboard, gamepad, gpu, machine, service, tray, virtual_display};

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result};
use str0m::format::Codec;
use str0m::media::{Direction, MediaKind, MediaTime};
use str0m::Event;

fn main() -> Result<()> {
    // Run by CUPS as the Periscope printer's backend (see print.rs).
    #[cfg(target_os = "linux")]
    if print::linux::is_backend() {
        std::process::exit(print::linux::backend(&std::env::args().collect::<Vec<_>>()));
    }
    ffmpeg_next::init()?;
    str0m::crypto::from_feature_flags().install_process_default();
    // TLS to a Periscope Server: one crypto provider for the process, as
    // more than one is linked in. aws-lc-rs (already linked for WebRTC) has
    // the post-quantum key exchange (X25519MLKEM768) that ring lacks.
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    let mut args: Vec<String> = std::env::args().collect();
    // Opened from the help page's download (a help link at the end of this
    // file): help, and a window that stays to say why if it can't.
    if args.len() == 1
        && let Some(link) = help_link::own()
    {
        args.extend(["get-help".to_owned(), link]);
        help_link::quiet_window();
        if let Err(e) = run(&args) {
            println!("\nPeriscope couldn't start: {e:#}\n\nPress Enter to close this window.");
            let _ = std::io::stdin().read_line(&mut String::new());
        }
        return Ok(());
    }
    run(&args)
}

/// `periscope-agent help`: each command, its words lined up in one column.
const HELP: &str = "Periscope Agent: remote access to this computer, for the Periscope app.\n\n\
             periscope-agent install             run always, starting with the desktop session\n\
             periscope-agent uninstall           take it off this computer (--forget: its settings too)\n\
             periscope-agent install-service     run as a service for the whole computer (needs administrator rights)\n\
             periscope-agent uninstall-service   take the service off (--forget: its settings too)\n\
             periscope-agent start               on again, after quitting it\n\
             periscope-agent serve [port]        run now, in this terminal (port 8740)\n\
             periscope-agent join LINK           join a Periscope Server with its install link\n\
             periscope-agent get-help LINK       be helped, from a help link (nothing installed)\n\
             periscope-agent devices             the paired devices\n\
             periscope-agent unpair N            unpair one, by its number in that list\n\
             periscope-agent password [--clear]  set (or remove) the password\n\
             periscope-agent code                a one-time code, for one connection\n\
             periscope-agent ask-every-time on|off\n\
             periscope-agent printer install     the Periscope printer, for Remote Printing (remove, status)\n\n\
             Settings, with all of these: the tray icon, or http://127.0.0.1:8740/settings";

fn run(args: &[String]) -> Result<()> {
    // With the service installed, the commands that change who may connect
    // act on the service's own settings (in ProgramData, so they need an
    // administrator), not on a person's.
    #[cfg(windows)]
    if matches!(
        args.get(1).map(String::as_str),
        Some("password" | "code" | "devices" | "unpair" | "ask-every-time" | "join")
    ) && win::system::installed()
    {
        win::paths::set_service_mode();
    }
    match args.get(1).map(String::as_str) {
        None | Some("help" | "--help" | "-h") => println!("{HELP}"),
        Some("bench-encode") => {
            for (w, h) in [(1920, 1080), (2560, 1440), (3840, 1080)] {
                bench_encode(w, h, 300)?;
            }
        }
        // Joining a Periscope Server with an install link.
        Some("join") => {
            let link = args.get(2).context("join which? `periscope-agent join https://server/join/ABCDE-12345`")?;
            let identity = access::identity()?;
            let e = server::join(link, &identity, &about::about())?;
            println!("This computer joined {} (as device {}).", e.url, e.device);
            service::joined();
        }
        // Always on: a user service, started with the desktop session.
        Some("install") => service::install()?,
        // From the app menu's Periscope Agent: on again, if it was turned off.
        Some("start") => service::start()?,
        // As a Windows service for the whole computer (needs an administrator;
        // Windows asks): see win/system.rs.
        #[cfg(windows)]
        Some("install-service") => {
            let join = args.iter().position(|a| a == "--join").and_then(|i| args.get(i + 1)).map(String::as_str);
            let from = args.iter().position(|a| a == "--from").and_then(|i| args.get(i + 1)).map(std::path::Path::new);
            win::system::install(join, from)?
        }
        #[cfg(windows)]
        Some("uninstall-service") => {
            // Started by the service for itself (uninstall_detached_in): it
            // finishes what it's doing first.
            if let Some(secs) = args.iter().position(|a| a == "--after").and_then(|i| args.get(i + 1)).and_then(|s| s.parse::<u64>().ok()) {
                std::thread::sleep(Duration::from_secs(secs.min(60)));
            }
            win::system::uninstall(args.iter().any(|a| a == "--forget"))?
        }
        // Started by uninstall-service run from the service's own program.
        #[cfg(windows)]
        Some("remove-program") => win::system::remove_program_when_gone(args.get(2).and_then(|p| p.parse().ok()).context("which process?")?)?,
        // Run by the service manager, and by the service for its worker.
        #[cfg(windows)]
        Some("service-run") => win::system::run_service()?,
        #[cfg(windows)]
        Some("serve-system") => {
            // Started in Safe Mode: the next start is normal again, first
            // (win/safe_mode.rs), and said once the log is open.
            let cleared = win::safe_mode::clear_if_active();
            win::system::prepare_worker()?;
            match cleared {
                Ok(true) => logln!("worker: started in Safe Mode; the next start is normal again"),
                Ok(false) => {}
                Err(e) => logln!("worker: started in Safe Mode, and {e:#}"),
            }
            update::startup_check();
            serve::run(serve::Mode::Service { port: 8740 }, 15_000_000)?;
        }
        // The system service's own process on Linux (started by its systemd
        // unit): the whole computer, from before anyone signs in. See hostd.rs.
        // As a service for the whole computer (needs administrator rights; sudo
        // or pkexec asks): see hostd.rs.
        #[cfg(target_os = "linux")]
        Some("install-service") => {
            let join = args.iter().position(|a| a == "--join").and_then(|i| args.get(i + 1)).map(String::as_str);
            let from = args.iter().position(|a| a == "--from").and_then(|i| args.get(i + 1)).map(std::path::Path::new);
            hostd::install(join, from)?
        }
        #[cfg(target_os = "linux")]
        Some("uninstall-service") => hostd::uninstall(args.iter().any(|a| a == "--forget"))?,
        // The systemd unit the service installs, for packages (deb, rpm, AUR).
        #[cfg(target_os = "linux")]
        Some("print-service-unit") => print!("{}", hostd::unit_text()),
        // An update's new build (or, going back, the one before), started
        // by the service in a unit of its own: see hostd.rs.
        #[cfg(target_os = "linux")]
        Some("finish-update") => hostd::finish_update(args.iter().any(|a| a == "--back"))?,
        #[cfg(target_os = "linux")]
        Some("serve-system") => {
            hostd::set_system_mode();
            update::startup_check();
            // An update that ended while this build was stopped (put back,
            // or in place without a restart): said on Deploy.
            if let Some(why) = hostd::take_update_result() {
                update::said_failed(&why);
            }
            serve::run(serve::Mode::Service { port: 8740 }, 15_000_000)?;
        }
        // Remote Printing's printer: see print.rs.
        Some("printer") => print::command(args.get(2).map(String::as_str))?,
        Some("uninstall") => {
            uninstall::uninstall(args.iter().any(|a| a == "--forget"), uninstall::By::Here);
        }
        // Who may connect: see access.rs.
        Some("password") => {
            let mut access = access::Access::load();
            if args.get(2).map(String::as_str) == Some("--clear") {
                access.set_password(None)?;
                access.save()?;
                println!("No password now: devices get in by pairing, or by being let in at the computer.");
            } else {
                let first = os::read_secret("New password: ")?;
                if first.chars().count() < 8 {
                    anyhow::bail!("a password needs at least 8 characters");
                }
                if os::read_secret("Again: ")? != first {
                    anyhow::bail!("the two didn't match; nothing changed");
                }
                access.set_password(Some(&first))?;
                access.save()?;
                println!("Password set: a device that knows it gets in without anyone at the computer.");
            }
        }
        Some("code") => {
            let mut access = access::Access::load();
            let code = access.new_one_time();
            access.save()?;
            println!(
                "One-time code: {code}\nIt lets one connection in, within {} minutes.",
                access::ONE_TIME_FOR.as_secs() / 60
            );
        }
        Some("devices") => {
            let access = access::Access::load();
            if access.devices.is_empty() {
                println!("No paired devices.");
            }
            for (i, d) in access.devices.iter().enumerate() {
                println!("{}. {}  (paired {}, last seen {})", i + 1, d.name, ago(d.paired), ago(d.last_seen));
            }
        }
        Some("unpair") => {
            let mut access = access::Access::load();
            let which = args.get(2).and_then(|n| n.parse::<usize>().ok()).filter(|n| (1..=access.devices.len()).contains(n));
            let Some(n) = which else {
                anyhow::bail!("which one? `periscope-agent devices` lists them by number");
            };
            let gone = access.devices.remove(n - 1);
            access.save()?;
            println!("{} is no longer paired.", gone.name);
        }
        Some("ask-every-time") => {
            let mut access = access::Access::load();
            access.ask_every_time = match args.get(2).map(String::as_str) {
                Some("on") => true,
                Some("off") => false,
                _ => anyhow::bail!("on or off?"),
            };
            access.save()?;
            println!(
                "{}",
                if access.ask_every_time {
                    "Every connection is asked about at the computer, paired or not."
                } else {
                    "Paired devices connect without asking."
                }
            );
        }
        Some("bench-stream") => {
            for (w, h) in [(1920, 1080), (2560, 1440)] {
                bench_stream(w, h, 600, None)?;
            }
        }
        Some("bench-capture") => {
            let cap = capture::start()?;
            // The portal may not say the size; the first frame does.
            let first = cap.monitors[0]
                .latest
                .take(Duration::from_secs(10))
                .ok_or_else(|| anyhow::anyhow!("no frame from the screen in 10 s"))?;
            let (w, h) = (first.width, first.height);
            println!("screen {w}x{h}: move something on it (a video, a window) for the next 20 s");
            bench_stream(w, h, 600, Some(cap.monitors[0].latest.clone()))?;
        }
        Some("serve") => {
            // With the system service installed, it's the agent: a person's own
            // copy (from an older install) stands aside.
            #[cfg(target_os = "linux")]
            if hostd::installed() && !hostd::system_mode() {
                println!("Periscope Agent runs as a service on this computer; nothing to start here.");
                return Ok(());
            }
            // Started by an updating copy: it ends first, freeing the lock and the port.
            #[cfg(windows)]
            if let Some(pid) = std::env::var(win::service::UPDATED_FROM).ok().and_then(|p| p.parse::<u32>().ok()) {
                win::service::wait_for_exit(pid, 30);
            }
            update::startup_check();
            let port = args.get(2).and_then(|p| p.parse().ok()).unwrap_or(8740);
            // The installed Windows copy has no terminal: its output goes to
            // a log file, one serving copy runs at a time, and it stops
            // cleanly when told to (an update, or uninstall).
            #[cfg(windows)]
            let _instance = {
                // With the service installed, it's the agent: a person's copy
                // (started at sign-in by an older install) stands aside.
                if win::system::installed() && !win::paths::service_mode() {
                    println!("Periscope Agent runs as a service on this computer; nothing to start here.");
                    return Ok(());
                }
                let installed = win::paths::is_installed_copy();
                if installed {
                    service::log_to_file();
                    service::leave_console();
                }
                let mut instance = service::single_instance();
                // Just put in place by an update (an older copy starts it and
                // ends some seconds later): wait for the one before to go.
                if installed && instance.is_none() && update::on_trial() {
                    for _ in 0..80 {
                        std::thread::sleep(std::time::Duration::from_millis(500));
                        instance = service::single_instance();
                        if instance.is_some() {
                            break;
                        }
                    }
                }
                if installed && instance.is_none() {
                    println!("Periscope Agent is already running.");
                    return Ok(());
                }
                service::watch_for_quit();
                instance
            };
            serve::run(serve::Mode::Service { port }, 15_000_000)?;
        }
        // Being helped, from a help link: nothing installed or kept.
        Some("get-help") => {
            let link = args.get(2).context("get-help needs the help link")?;
            // The session's report and its own log, from the start.
            crate::session_report::start();
            let identity = periscope_stream::identity::Identity::generate()?;
            // A help session never locks the computer: said from the first About.
            crate::lock_leave::HELP.store(true, std::sync::atomic::Ordering::Relaxed);
            let about = about::about();
            let joined = server::enroll(link, &identity, &about)?;
            let helper = joined.helper.clone().unwrap_or_else(|| "Your helper".to_owned());
            serve::run(
                serve::Mode::Help {
                    enrollment: joined,
                    identity,
                    helper,
                },
                15_000_000,
            )?;
        }
        // The Virtual Display Driver, step by step, for trying it at the
        // computer as an administrator (the service does all this itself).
        #[cfg(windows)]
        Some("display-driver") => {
            win::paths::set_service_mode();
            match args.get(2).map(String::as_str) {
                Some("install") => {
                    display_support::start();
                    loop {
                        std::thread::sleep(Duration::from_millis(500));
                        let p = display_support::progress();
                        if matches!(p.state, "done" | "failed") {
                            println!("{} {}", p.state, p.detail);
                            break;
                        }
                    }
                }
                Some("on") => {
                    let size = args.get(3).map_or("1920x1080", String::as_str);
                    let (w, h) = size.split_once('x').context("a size, as 1920x1080")?;
                    let d = virtual_display::VirtualDisplay::new(w.parse()?, h.parse()?, 1.0, 60, Arc::default())?;
                    println!("on: {}x{} at {},{}", d.monitor.width, d.monitor.height, d.monitor.x, d.monitor.y);
                    // For so many seconds, or till Enter.
                    if let Some(secs) = args.get(4).and_then(|s| s.parse().ok()) {
                        std::thread::sleep(Duration::from_secs(secs));
                    } else {
                        let mut line = String::new();
                        std::io::stdin().read_line(&mut line)?;
                    }
                    drop(d);
                }
                Some("off") => win::display_driver::set_enabled(false)?,
                _ => println!(
                    "installed: {:?}, on: {}, offered: {}",
                    display_support::installed(),
                    win::display_driver::enabled(),
                    virtual_display::available()
                ),
            }
        }
        // What the display devices show and whether the GPU can take it (run
        // as root for the buffers; reads nothing of the picture).
        #[cfg(target_os = "linux")]
        Some("drm-info") => capture::drm::info()?,
        // One frame of the first screen, through the session's GPU path, as a
        // .ppm picture (as root).
        #[cfg(target_os = "linux")]
        Some("drm-grab") => capture::drm::grab_one(args.get(2).map(String::as_str).unwrap_or("screen.ppm"))?,
        // Windows, for the service: the signed-in person's tray icon.
        #[cfg(windows)]
        Some("tray") => {
            let port = args.get(2).and_then(|p| p.parse().ok()).unwrap_or(8740);
            win::tray::run_client(port, args.iter().any(|a| a == "--replacing"))?;
        }
        Some("dump") => {
            // A few seconds of the test pattern as an H.264 file, for
            // checking decoders against.
            let path = args.get(2).map(String::as_str).unwrap_or("agent.h264");
            let profile = args.get(3).map(String::as_str).unwrap_or("high");
            let mut enc = if args.get(4).map(String::as_str) == Some("h265") {
                encode::Encoder::fitting_codec(1920, 1080, 60, 15_000_000, encode::MAX_OUTPUT, 2, encode::VideoCodec::H265)?
            } else {
                encode::Encoder::with_profile(1920, 1080, 60, 15_000_000, profile)?
            };
            let mut bgra = vec![0u8; 1920 * 1080 * 4];
            let mut out = Vec::new();
            for i in 0..120 {
                encode::test_pattern(&mut bgra, 1920, 1080, i);
                out.extend(enc.encode_bgra(&bgra, i as i64)?.packets.concat());
            }
            std::fs::write(path, out)?;
        }
        Some(other) => anyhow::bail!("unknown command {other}"),
    }
    Ok(())
}

/// Encodes [frames] of a moving test pattern at 60 fps pacing-free and
/// prints how long each stage takes per frame.
fn bench_encode(width: u32, height: u32, frames: usize) -> Result<()> {
    let mut enc = encode::Encoder::new(width, height, 60, 20_000_000)?;
    let mut bgra = vec![0u8; (width * height * 4) as usize];
    let mut convert = Vec::new();
    let mut total = Vec::new();
    let mut bytes = 0usize;
    for i in 0..frames {
        encode::test_pattern(&mut bgra, width, height, i);
        let t0 = Instant::now();
        let stats = enc.encode_bgra(&bgra, i as i64)?;
        total.push(t0.elapsed().as_secs_f64() * 1e3);
        convert.push(stats.convert_ms);
        bytes += stats.bytes;
    }
    // The first frames warm the GPU up; judge the steady state.
    let steady = |v: &mut Vec<f64>| {
        let mut s: Vec<f64> = v[30..].to_vec();
        s.sort_by(|a, b| a.partial_cmp(b).unwrap());
        (s[s.len() / 2], s[s.len() * 99 / 100])
    };
    let (c50, c99) = steady(&mut convert);
    let (t50, t99) = steady(&mut total);
    println!(
        "{width}x{height}: convert+upload p50 {c50:.2} ms p99 {c99:.2} ms | frame in to packet out p50 {t50:.2} ms p99 {t99:.2} ms | {:.1} Mbit/s at 60 fps",
        bytes as f64 * 8.0 / frames as f64 * 60.0 / 1e6
    );
    Ok(())
}

fn percentiles(v: &[f64]) -> (f64, f64) {
    let mut s = v.to_vec();
    s.sort_by(|a, b| a.partial_cmp(b).unwrap());
    (s[s.len() / 2], s[(s.len() * 99 / 100).min(s.len() - 1)])
}

/// The whole path but the screen: a test pattern encoded on the GPU, sent
/// over WebRTC on this machine to a second peer that decodes it, at 60 fps.
/// Prints each stage's p50 and p99.
fn bench_stream(
    width: u32,
    height: u32,
    frames: usize,
    screen: Option<Arc<capture::Latest>>,
) -> Result<()> {
    let mut agent = periscope_stream::peer::Peer::new("127.0.0.1", None)?;
    let mut client = periscope_stream::peer::Peer::new("127.0.0.1", None)?;
    let mut api = agent.rtc.sdp_api();
    let mid = api.add_media(MediaKind::Video, Direction::SendOnly, None, None, None);
    let (offer, pending) = api.apply().expect("an offer");
    let answer = client.rtc.sdp_api().accept_offer(offer)?;
    agent.rtc.sdp_api().accept_answer(pending, answer)?;

    // When each frame was taken and when it left the encoder, by number.
    let sent: Arc<Mutex<Vec<(Instant, Instant)>>> = Arc::default();
    let sent_by_agent = sent.clone();
    let interval = Duration::from_micros(16_667);

    let agent_thread = std::thread::spawn(move || -> Result<()> {
        let mut enc = encode::Encoder::new(width, height, 60, 20_000_000)?;
        let mut bgra = vec![0u8; (width * height * 4) as usize];
        let mut next = Instant::now();
        let (mut frame, mut connected, mut keyframe) = (0usize, false, true);
        let stop = Instant::now() + Duration::from_secs(60);
        while frame < frames + 30 && Instant::now() < stop {
            // A screen is encoded as each frame arrives, not on a tick: a
            // frame waiting for the next tick is latency for nothing. Until
            // connected, though, there's only the network to wait for.
            let until = match (&screen, connected) {
                (Some(_), true) => Instant::now() + Duration::from_micros(500),
                (Some(_), false) => Instant::now() + Duration::from_millis(5),
                (None, _) => next,
            };
            for e in agent.run_until(until)? {
                if crate::diagnostics::on() {
                    logln!("agent event {e:?}");
                }
                match e {
                    Event::Connected => connected = true,
                    Event::KeyframeRequest(_) => keyframe = true,
                    _ => {}
                }
            }
            if screen.is_none() {
                if Instant::now() < next {
                    continue;
                }
                next += interval;
            }
            if !connected {
                continue;
            }
            // The screen's newest frame, or the test pattern.
            let (taken, out) = if let Some(screen) = &screen {
                let Some(f) = screen.take(Duration::from_millis(3)) else {
                    continue;
                };
                if f.width != width || f.height != height {
                    continue;
                }
                let out = match &f.gpu {
                    Some(placed) => {
                        enc.encode_placed(placed, (f.width, f.height), frame as i64, keyframe)?
                    }
                    None => enc.encode_bgra_strided(&f.data, f.stride, frame as i64, keyframe)?,
                };
                (f.captured, out)
            } else {
                encode::test_pattern(&mut bgra, width, height, frame);
                let taken = Instant::now();
                let out =
                    enc.encode_bgra_strided(&bgra, (width * 4) as i32, frame as i64, keyframe)?;
                (taken, out)
            };
            keyframe = false;
            let encoded = Instant::now();
            let data: Vec<u8> = periscope_stream::record::without_filler(out.packets.concat(), false);
            if data.is_empty() {
                continue;
            }
            let Some(writer) = agent.rtc.writer(mid) else { continue };
            let Some(pt) = writer
                .payload_params()
                .find(|p| p.spec().codec == Codec::H264)
                .map(|p| p.pt())
            else {
                anyhow::bail!("no H.264 in the answer");
            };
            sent_by_agent.lock().unwrap().push((taken, encoded));
            writer.write(pt, taken, MediaTime::from_90khz(frame as u64 * 1500), data)?;
            // Packetized and sent now, not at str0m's next timer.
            agent.rtc.handle_input(str0m::Input::Timeout(Instant::now()))?;
            frame += 1;
        }
        // Long enough for the last frames to arrive.
        agent.run_until(Instant::now() + Duration::from_millis(300))?;
        Ok(())
    });

    let mut dec = decode::Decoder::new()?;
    let (mut encode_ms, mut network_ms, mut decode_ms, mut total_ms) =
        (Vec::new(), Vec::new(), Vec::new(), Vec::new());
    let mut received = 0usize;
    let stop = Instant::now() + Duration::from_secs(60);
    while received < frames + 30 && Instant::now() < stop && !agent_thread.is_finished() {
        for e in client.run_until(Instant::now() + Duration::from_millis(2))? {
            if let Event::MediaData(d) = e {
                let arrived = Instant::now();
                dec.decode(&d.data)?;
                let decoded = Instant::now();
                let Some(&(taken, encoded)) = sent.lock().unwrap().get(received) else {
                    continue;
                };
                received += 1;
                // The first frames warm everything up.
                if received > 30 {
                    let ms = |a: Instant, b: Instant| (b - a).as_secs_f64() * 1e3;
                    encode_ms.push(ms(taken, encoded));
                    network_ms.push(ms(encoded, arrived));
                    decode_ms.push(ms(arrived, decoded));
                    total_ms.push(ms(taken, decoded));
                }
            }
        }
    }
    let agent_result = agent_thread.join();
    if total_ms.is_empty() {
        logln!("agent: {:?}; received {received}", agent_result.map(|r| r.map_err(|e| e.to_string())));
        anyhow::bail!("no frames arrived");
    }
    let show = |name: &str, v: &[f64]| {
        let (p50, p99) = percentiles(v);
        format!("{name} {p50:.2}/{p99:.2}")
    };
    println!(
        "{width}x{height} over WebRTC, {} frames (ms, p50/p99): {} | {} | {} | frame in to picture out {}",
        total_ms.len(),
        show("encode", &encode_ms),
        show("send+receive", &network_ms),
        show("decode", &decode_ms),
        show("", &total_ms).trim_start(),
    );
    Ok(())
}

/// How long ago a time (seconds since 1970) was, roughly.
fn ago(t: u64) -> String {
    let s = access::now().saturating_sub(t);
    match s {
        0..60 => "just now".to_owned(),
        60..3600 => format!("{} min ago", s / 60),
        3600..86_400 => format!("{} h ago", s / 3600),
        _ => format!("{} days ago", s / 86_400),
    }
}

#[cfg(test)]
mod help_tests {
    /// Every command's words start in the same column, on a line of its own
    /// (two once ran on from the line before, indented with the source's
    /// spaces).
    #[test]
    fn help_lines_up() {
        let lines: Vec<&str> = super::HELP.lines().filter(|l| l.starts_with("periscope-agent ")).collect();
        assert!(lines.len() >= 12, "{lines:?}");
        assert!(super::HELP.lines().all(|l| !l.starts_with(' ')), "a line starts with spaces:\n{}", super::HELP);
        let column = |l: &str| l.find("  ").map(|i| i + l[i..].len() - l[i..].trim_start().len());
        let first = column(lines[0]).unwrap();
        for l in &lines {
            if let Some(c) = column(l) {
                assert_eq!(c, first, "{l}");
            }
        }
    }
}
