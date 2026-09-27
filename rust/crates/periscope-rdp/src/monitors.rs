//! Which monitors the remote desktop is made of.
//!
//! A graphics-pipeline server creates one surface per monitor and maps each
//! at that monitor's place on the desktop, so the mapped surfaces are the
//! monitor layout. That is what lets the UI offer "show monitor 2 only" on a
//! host streaming two screens as one desktop.

use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

/// A monitor's rectangle in desktop pixels.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MonitorRect {
    pub x: u32,
    pub y: u32,
    pub width: u32,
    pub height: u32,
}

#[derive(Debug, Default)]
pub(crate) struct MonitorTracker {
    sizes: BTreeMap<u16, (u16, u16)>,
    origins: BTreeMap<u16, (u32, u32)>,
    /// Set whenever the layout may have changed, cleared when read.
    changed: bool,
}

impl MonitorTracker {
    pub(crate) fn created(&mut self, id: u16, width: u16, height: u16) {
        self.sizes.insert(id, (width, height));
        self.changed = true;
    }

    pub(crate) fn mapped(&mut self, id: u16, x: u32, y: u32) {
        self.origins.insert(id, (x, y));
        self.changed = true;
    }

    pub(crate) fn deleted(&mut self, id: u16) {
        self.sizes.remove(&id);
        self.origins.remove(&id);
        self.changed = true;
    }

    pub(crate) fn reset(&mut self) {
        self.sizes.clear();
        self.origins.clear();
        self.changed = true;
    }

    /// The layout, left to right then top to bottom, if it changed since the
    /// last call.
    pub(crate) fn take_changed(&mut self) -> Option<Vec<MonitorRect>> {
        if !std::mem::take(&mut self.changed) {
            return None;
        }
        let mut rects: Vec<MonitorRect> = self
            .origins
            .iter()
            .filter_map(|(id, &(x, y))| {
                let &(w, h) = self.sizes.get(id)?;
                Some(MonitorRect {
                    x,
                    y,
                    width: u32::from(w),
                    height: u32::from(h),
                })
            })
            .collect();
        rects.sort_by_key(|r| (r.x, r.y));
        Some(rects)
    }
}

/// The EGFX handler: records surfaces into a shared tracker, and advertises
/// only the codecs this client can actually decode.
pub(crate) struct EgfxHandler {
    pub(crate) monitors: Arc<Mutex<MonitorTracker>>,
    pub(crate) h264: bool,
    pub(crate) counters: Arc<crate::stats::LinkCounters>,
}

impl ironrdp_egfx::client::GraphicsPipelineHandler for EgfxHandler {
    fn capabilities(&self) -> Vec<ironrdp_egfx::pdu::CapabilitySet> {
        use ironrdp_egfx::pdu::{CapabilitiesV8Flags, CapabilitiesV81Flags, CapabilitySet};
        // Advertising H.264 without a decoder invites the server to send only
        // H.264, which then decodes to nothing: a black desktop from any host
        // that prefers it, which is most Windows machines.
        let v81 = if self.h264 {
            CapabilitiesV81Flags::AVC420_ENABLED | CapabilitiesV81Flags::SMALL_CACHE
        } else {
            CapabilitiesV81Flags::SMALL_CACHE
        };
        vec![
            CapabilitySet::V8_1 { flags: v81 },
            CapabilitySet::V8 {
                flags: CapabilitiesV8Flags::SMALL_CACHE,
            },
        ]
    }

    fn on_reset_graphics(&mut self, _width: u32, _height: u32) {
        self.monitors.lock().unwrap().reset();
    }

    fn on_surface_created(&mut self, surface: &ironrdp_egfx::client::Surface) {
        self.counters
            .saw_surface(surface.width.into(), surface.height.into());
        self.monitors
            .lock()
            .unwrap()
            .created(surface.id, surface.width, surface.height);
    }

    fn on_surface_deleted(&mut self, surface_id: u16) {
        self.monitors.lock().unwrap().deleted(surface_id);
    }

    fn on_bitmap_updated(&mut self, update: &ironrdp_egfx::client::BitmapUpdate) {
        self.counters
            .saw_egfx(update.codec_id, update.width, update.height);
    }

    fn on_surface_mapped(&mut self, surface_id: u16, origin_x: u32, origin_y: u32) {
        self.monitors
            .lock()
            .unwrap()
            .mapped(surface_id, origin_x, origin_y);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mapped_surfaces_become_monitors_in_reading_order() {
        let mut t = MonitorTracker::default();
        t.created(2, 1920, 1080);
        t.created(1, 2560, 1440);
        t.mapped(2, 2560, 0);
        t.mapped(1, 0, 0);
        let rects = t.take_changed().unwrap();
        assert_eq!(
            rects,
            vec![
                MonitorRect {
                    x: 0,
                    y: 0,
                    width: 2560,
                    height: 1440
                },
                MonitorRect {
                    x: 2560,
                    y: 0,
                    width: 1920,
                    height: 1080
                },
            ]
        );
        assert!(t.take_changed().is_none(), "reported twice");
    }

    #[test]
    fn unmapped_surfaces_are_not_monitors() {
        // Off-screen surfaces are caches, not screens.
        let mut t = MonitorTracker::default();
        t.created(1, 1920, 1080);
        t.created(9, 256, 256);
        t.mapped(1, 0, 0);
        assert_eq!(t.take_changed().unwrap().len(), 1);
    }

    #[test]
    fn a_reset_clears_the_layout() {
        let mut t = MonitorTracker::default();
        t.created(1, 1920, 1080);
        t.mapped(1, 0, 0);
        t.take_changed();
        t.reset();
        assert_eq!(t.take_changed().unwrap(), Vec::<MonitorRect>::new());
    }
}
