//! The GPU path Linux has (frames handed from capture to encoder as VAAPI
//! surfaces) isn't built on Windows yet: frames come to the encoder as
//! pixels. These stand in for its types so the shared code reads the same;
//! no frame here ever carries them.

use std::sync::Arc;

/// A frame on the GPU; never made on Windows.
pub struct GpuFrame;

/// A GPU frame placed within a bigger picture.
pub struct Placed {
    pub frame: Arc<GpuFrame>,
    pub size: (u32, u32),
    pub at: (u32, u32),
}
