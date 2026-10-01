//! A display made for the viewer, as KDE's agent can (see Linux's
//! virtual_display.rs). Windows needs a display driver of its own for that
//! (an Indirect Display driver, signed by Microsoft), which this agent
//! doesn't have yet: none is offered, so viewers never ask.

use std::sync::Arc;

use anyhow::{Result, bail};

use crate::capture::{CursorSlot, Monitor};

pub fn available() -> bool {
    false
}

pub struct VirtualDisplay {
    pub monitor: Monitor,
    pub asked: (u32, u32, u32),
    pub owner: String,
}

impl VirtualDisplay {
    pub fn new(_width: u32, _height: u32, _scale: f64, _rate: u32, _cursor: Arc<CursorSlot>) -> Result<Self> {
        bail!("this computer can't make a display for the viewer")
    }

    pub fn reshape(&mut self, _width: u32, _height: u32, _scale: f64, _rate: u32) -> bool {
        false
    }

    pub fn set_primary(&mut self, _shown: bool) {}

    pub fn point(&self, _x: f64, _y: f64) {}
}
