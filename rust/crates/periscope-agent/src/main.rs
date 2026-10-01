//! Periscope's host agent. Phase 0: a latency spike, to learn how fast a
//! frame can go from the screen to a client over WebRTC with the GPU's
//! encoder, before building the rest on it.

mod about;
mod access;
mod adapt;
mod approve;
mod audio;
mod capture;
mod chat;
mod clipboard;
mod decode;
mod diagnostics;
mod encode;
mod files;
mod gamepad;
mod gpu;
mod joining;
mod machine;
mod serve;
mod server;
mod settings;
mod tray;
mod uninstall;
mod update;
mod va;
mod virtual_display;

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result};
use str0m::format::Codec;
use str0m::media::{Direction, MediaKind, MediaTime};
use str0m::Event;

fn main() -> Result<()> {
    ffmpeg_next::init()?;
    str0m::crypto::from_feature_flags().install_process_default();
    // TLS to a Periscope Server: one crypto provider for the process, as
    // more than one is linked in.
    let _ = rustls::crypto::ring::default_provider().install_default();
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        None | Some("help" | "--help" | "-h") => println!(
            "Periscope Agent: remote access to this computer, for the Periscope app.\n\n\
             periscope-agent install           run always, starting with the desktop session\n\
             periscope-agent uninstall         take it off this computer (--forget: its settings too)\n\
             periscope-agent start             on again, after quitting it\n\
             periscope-agent serve [port]      run now, in this terminal (port 8740)\n\
             periscope-agent join LINK         join a Periscope Server with its install link\n\
             periscope-agent get-help LINK     be helped, from a help link (nothing installed)\n\
             periscope-agent devices           the paired devices\n\
             periscope-agent unpair N          unpair one, by its number in that list\n\
             periscope-agent password [--clear]  set (or remove) the password\n\
             periscope-agent code              a one-time code, for one connection\n\
             periscope-agent ask-every-time on|off\n\n\
             Settings, with all of these: the tray icon, or http://127.0.0.1:8740/settings"
        ),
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
            // The running service picks it up, if this was its setup (and
            // not another config folder's, a test's say).
            let service_dir = std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default())
                .join(".config/periscope-agent");
            if access::dir() == service_dir
                && std::process::Command::new("systemctl")
                .args(["--user", "is-active", "--quiet", "periscope-agent"])
                .status()
                .is_ok_and(|s| s.success())
            {
                let _ = std::process::Command::new("systemctl")
                    .args(["--user", "restart", "periscope-agent"])
                    .status();
            }
        }
        // Always on: a user service, started with the desktop session.
        Some("install") => install()?,
        // From the app menu's Periscope Agent: on again, if it was turned off.
        Some("start") => start()?,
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
                let first = read_secret("New password: ")?;
                if first.chars().count() < 8 {
                    anyhow::bail!("a password needs at least 8 characters");
                }
                if read_secret("Again: ")? != first {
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
            let port = args.get(2).and_then(|p| p.parse().ok()).unwrap_or(8740);
            serve::run(serve::Mode::Service { port }, 15_000_000)?;
        }
        // Being helped, from a help link: nothing installed or kept.
        Some("get-help") => {
            let link = args.get(2).context("get-help needs the help link")?;
            let identity = periscope_stream::identity::Identity::generate()?;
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
        Some("dump") => {
            // A few seconds of the test pattern as an H.264 file, for
            // checking decoders against.
            let path = args.get(2).map(String::as_str).unwrap_or("agent.h264");
            let profile = args.get(3).map(String::as_str).unwrap_or("high");
            let mut enc = encode::Encoder::with_profile(1920, 1080, 60, 15_000_000, profile)?;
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
                    eprintln!("agent event {e:?}");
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
            let data: Vec<u8> = out.packets.concat();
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
        eprintln!("agent: {:?}; received {received}", agent_result.map(|r| r.map_err(|e| e.to_string())));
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

/// A line typed at the terminal without showing it.
fn read_secret(prompt: &str) -> Result<String> {
    use std::io::Write as _;
    print!("{prompt}");
    std::io::stdout().flush()?;
    let fd = libc::STDIN_FILENO;
    // SAFETY: termios is plain data, filled in by tcgetattr.
    let mut term: libc::termios = unsafe { std::mem::zeroed() };
    let tty = unsafe { libc::tcgetattr(fd, &mut term) } == 0;
    if tty {
        let mut quiet = term;
        quiet.c_lflag &= !libc::ECHO;
        unsafe { libc::tcsetattr(fd, libc::TCSANOW, &quiet) };
    }
    let mut line = String::new();
    let read = std::io::stdin().read_line(&mut line);
    if tty {
        unsafe { libc::tcsetattr(fd, libc::TCSANOW, &term) };
        println!();
    }
    read?;
    Ok(line.trim_end_matches(['\r', '\n']).to_owned())
}

pub(crate) const UNIT: &str = "periscope-agent.service";

fn home() -> std::path::PathBuf {
    std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default())
}

fn systemctl(args: &[&str]) -> Result<()> {
    let status = std::process::Command::new("systemctl").arg("--user").args(args).status()?;
    anyhow::ensure!(status.success(), "systemctl --user {} failed", args.join(" "));
    Ok(())
}

/// Copies this program to ~/.local/bin and runs it as a user service that
/// starts with the desktop session and comes back if it stops by mistake.
/// Run again after an update: it replaces the copy and restarts.
fn install() -> Result<()> {
    let bin_dir = home().join(".local/bin");
    let bin = bin_dir.join("periscope-agent");
    std::fs::create_dir_all(&bin_dir)?;
    let me = std::env::current_exe()?;
    if me.canonicalize().ok() != bin.canonicalize().ok() {
        // Beside it first, then in place: a running copy can be replaced
        // that way, where writing over it can't.
        let tmp = bin.with_extension("new");
        std::fs::copy(&me, &tmp)?;
        std::fs::rename(&tmp, &bin)?;
    }
    let unit_dir = home().join(".config/systemd/user");
    std::fs::create_dir_all(&unit_dir)?;
    std::fs::write(
        unit_dir.join(UNIT),
        "[Unit]\n\
         Description=Periscope Agent (remote access to this computer)\n\
         PartOf=graphical-session.target\n\
         After=graphical-session.target\n\
         \n\
         [Service]\n\
         ExecStart=%h/.local/bin/periscope-agent serve\n\
         # AGENT_DEBUG=1 here logs each second's numbers to the journal, always\n\
         # (Diagnostics in the settings page, or the computer's page on its\n\
         # server, does it for an hour).\n\
         EnvironmentFile=-%h/.config/periscope-agent/environment\n\
         Restart=on-failure\n\
         RestartSec=3\n\
         \n\
         [Install]\n\
         WantedBy=graphical-session.target\n",
    )?;
    systemctl(&["daemon-reload"])?;
    systemctl(&["enable", UNIT])?;
    systemctl(&["restart", UNIT])?;
    launcher()?;
    println!(
        "Periscope Agent runs now, and starts with every desktop session.\n\
         Settings: its tray icon, or http://127.0.0.1:8740/settings\n\
         Log: journalctl --user -u periscope-agent"
    );
    Ok(())
}

/// Periscope Agent in the app menu, for turning it on again after it's quit
/// (see [start]). Written on install, and put back by the service whenever
/// it starts, so a computer that got the agent as an update has it too.
pub fn launcher() -> Result<()> {
    crate::tray::install_icons();
    let apps = home().join(".local/share/applications");
    std::fs::create_dir_all(&apps)?;
    let entry = format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Name=Periscope Agent\n\
         GenericName=Remote Access\n\
         Comment=Let this computer be reached with Periscope\n\
         Exec={} start\n\
         Icon=periscope-agent\n\
         Terminal=false\n\
         Categories=Network;RemoteAccess;\n\
         Keywords=remote;desktop;periscope;agent;\n\
         X-KDE-Wayland-Interfaces=zkde_screencast_unstable_v1,org_kde_kwin_fake_input\n",
        home().join(".local/bin/periscope-agent").display()
    );
    let path = apps.join("periscope-agent.desktop");
    if std::fs::read_to_string(&path).ok().as_deref() != Some(entry.as_str()) {
        std::fs::write(path, entry)?;
        // KDE reads which of its protocols a program may use (for virtual
        // displays, see virtual_display.rs) from the app menu, as it's
        // indexed: indexed again now, rather than whenever it notices.
        let _ = std::process::Command::new("kbuildsycoca6")
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status();
    }
    Ok(())
}

/// Whether it's installed as the user's service ([install]).
pub fn installed() -> bool {
    home().join(".config/systemd/user").join(UNIT).exists()
}

/// On again (the app menu's Periscope Agent): the service started if it's
/// off, and said so at the computer either way.
fn start() -> Result<()> {
    let active = std::process::Command::new("systemctl")
        .args(["--user", "is-active", "--quiet", UNIT])
        .status()
        .is_ok_and(|s| s.success());
    if !active {
        systemctl(&["start", UNIT])?;
    }
    if let Ok(a) = approve::Approvals::start() {
        a.tell(
            "Periscope Agent Is On".into(),
            if active {
                "It was on already: this computer can be reached. Its tray icon has its settings.".into()
            } else {
                "This computer can be reached again. Its tray icon has its settings.".into()
            },
        );
        std::thread::sleep(Duration::from_millis(400));
    }
    Ok(())
}

