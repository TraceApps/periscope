//! VNC backend (`vnc-rs`).
//!
//! Built before RDP deliberately: RFB is far simpler, so it proves the texture
//! upload and input pipeline on an easier protocol before IronRDP lands.

#![allow(dead_code)]

use periscope_core::{ConnectionConfig, Session, SessionEvent};

pub struct VncSession {
    events: Vec<SessionEvent>,
}

impl Default for VncSession {
    fn default() -> Self {
        Self::new()
    }
}

impl VncSession {
    pub fn new() -> Self {
        Self { events: Vec::new() }
    }
}

impl Session for VncSession {
    fn connect(&mut self, _config: &ConnectionConfig) -> anyhow::Result<()> {
        anyhow::bail!("not implemented: Phase 2")
    }

    fn poll_event(&mut self) -> Option<SessionEvent> {
        self.events.pop()
    }

    fn disconnect(&mut self) -> anyhow::Result<()> {
        Ok(())
    }
}
