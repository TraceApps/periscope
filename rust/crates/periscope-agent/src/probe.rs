//! Check From the Network: the server asks this agent to ping another
//! computer's address on this network (one that's offline on the server),
//! to tell "asleep or off" from "on, but its agent isn't connected". The
//! system's own ping does it (no raw sockets needed, as a person or as the
//! service), on a thread of its own; the answer waits in [OUTBOX] for the
//! server connection's next turn.

use std::net::Ipv4Addr;
use std::process::Command;
use std::sync::Mutex;

use periscope_core::ping::replies;
use serde_json::{Value, json};

/// How many pings each check sends.
pub const COUNT: usize = 4;

/// Answers ready for the server, sent on the connection's next turn.
static OUTBOX: Mutex<Vec<String>> = Mutex::new(Vec::new());

/// What's ready for the server.
pub fn drain() -> Vec<String> {
    std::mem::take(&mut *OUTBOX.lock().unwrap())
}

/// Pings [address] (an IPv4 address, nothing else) and answers the server's
/// request [id] with each reply's time in milliseconds (null for one lost).
pub fn start(id: Value, address: &str) {
    let Ok(ip) = address.parse::<Ipv4Addr>() else {
        OUTBOX.lock().unwrap().push(json!({ "type": "probe_result", "id": id, "error": "Not an address." }).to_string());
        return;
    };
    let _ = std::thread::Builder::new().name("probe".into()).spawn(move || {
        let answer = match run(ip) {
            Ok(text) => json!({ "type": "probe_result", "id": id, "replies": replies(&text, COUNT) }),
            Err(e) => json!({ "type": "probe_result", "id": id, "error": format!("Couldn't ping: {e}") }),
        };
        logln!("checked {ip} for the server: {answer}");
        OUTBOX.lock().unwrap().push(answer.to_string());
    });
}

fn run(ip: Ipv4Addr) -> std::io::Result<String> {
    let mut cmd = Command::new("ping");
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.args(["-n", &COUNT.to_string(), "-w", "1000", &ip.to_string()]);
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
    #[cfg(not(windows))]
    cmd.args(["-n", "-c", &COUNT.to_string(), "-W", "1", "-i", "0.3", &ip.to_string()]);
    // A lost ping makes it exit with an error; the replies are what count.
    let out = cmd.output()?;
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}
