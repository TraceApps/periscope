//! RDP backend (IronRDP).
//!
//! Phase 0 findings that must survive into the real implementation:
//!
//! 1. krdp refuses any client that does not advertise EGFX
//!    ("Client does not support graphics pipeline which is required").
//!    Set `connector::Config.support_dyn_vc_gfx_protocol = true` AND register a
//!    `GraphicsPipelineClient` on a `DrdynvcClient` via `with_static_channel`.
//!    Advertising the flag without a processor yields a blank desktop.
//! 2. `enable_tls` must be true; krdp rejects standard RDP security outright.
//! 3. Auth mode must be selectable per host. See `AuthMode` in periscope-core.
//! 4. krdp negotiates RemoteFX Progressive unless the client advertises AVC,
//!    so no H.264 decoder is needed to support KDE hosts.

#![allow(dead_code)]

use periscope_core::{ConnectionConfig, Session, SessionEvent};

pub struct RdpSession {
    events: Vec<SessionEvent>,
}

impl Default for RdpSession {
    fn default() -> Self {
        Self::new()
    }
}

impl RdpSession {
    pub fn new() -> Self {
        Self { events: Vec::new() }
    }
}

impl Session for RdpSession {
    fn connect(&mut self, _config: &ConnectionConfig) -> anyhow::Result<()> {
        anyhow::bail!("not implemented: Phase 3")
    }

    fn poll_event(&mut self) -> Option<SessionEvent> {
        self.events.pop()
    }

    fn disconnect(&mut self) -> anyhow::Result<()> {
        Ok(())
    }
}
