//! Port Forwarding in an agent session (see periscope_stream::forward): a
//! port on this device, 127.0.0.1 only, that reaches a service on the
//! computer or near it. The app's Port Forwarding sheet drives it.

use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

use periscope_stream::forward::{ForwardInfo, ForwardLink};

/// Each session's forwards, by texture.
fn links() -> &'static Mutex<HashMap<i64, Arc<ForwardLink>>> {
    static LINKS: OnceLock<Mutex<HashMap<i64, Arc<ForwardLink>>>> = OnceLock::new();
    LINKS.get_or_init(|| Mutex::new(HashMap::new()))
}

pub(crate) fn register(texture_id: i64, link: Arc<ForwardLink>) {
    if let Some(old) = links().lock().unwrap().insert(texture_id, link) {
        old.closed();
    }
}

/// The session's over: its listeners close.
pub(crate) fn unregister(texture_id: i64) {
    if let Some(link) = links().lock().unwrap().remove(&texture_id) {
        link.closed();
    }
}

fn link(texture_id: i64) -> Result<Arc<ForwardLink>, String> {
    links().lock().unwrap().get(&texture_id).cloned().ok_or_else(|| periscope_stream::forward::why::ENDED.to_owned())
}

/// A forward, as the sheet lists it.
pub struct AgentForward {
    pub id: u32,
    /// The port on this device (127.0.0.1).
    pub local: u16,
    /// Where it goes, as the computer reaches it.
    pub host: String,
    pub port: u16,
    pub connections: u32,
    /// Bytes from here to the computer, and back.
    pub sent: u64,
    pub received: u64,
    /// Stopped, and why (a word: "ended", "off", "others"...); None while
    /// it listens.
    pub stopped: Option<String>,
}

impl From<ForwardInfo> for AgentForward {
    fn from(f: ForwardInfo) -> Self {
        Self { id: f.id, local: f.local, host: f.host, port: f.port, connections: f.connections, sent: f.sent, received: f.received, stopped: f.stopped }
    }
}

/// Starts forwarding 127.0.0.1:[local] to [host]:[port] as the computer
/// reaches it; waits for the computer's answer. An error is a word
/// (periscope_stream::forward::why) the app says in its own words.
pub fn agent_forward_add(texture_id: i64, host: String, port: u16, local: u16) -> Result<AgentForward, String> {
    link(texture_id)?.add(&host, port, local).map(Into::into)
}

/// Stops forward [id]: its port closes and its connections end.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_forward_stop(texture_id: i64, id: u32) -> Result<(), String> {
    link(texture_id)?.remove(id);
    Ok(())
}

/// The session's forwards, first made first.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_forwards(texture_id: i64) -> Vec<AgentForward> {
    link(texture_id).map(|l| l.list().into_iter().map(Into::into).collect()).unwrap_or_default()
}

/// A free port on this device for a forward to [port]: the same, or the
/// next free one (see periscope_stream::forward::free_port).
#[flutter_rust_bridge::frb(sync)]
pub fn agent_forward_free_port(port: u16) -> u16 {
    periscope_stream::forward::free_port(port)
}

