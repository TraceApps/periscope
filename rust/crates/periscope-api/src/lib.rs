//! Periscope's bridge surface, consumed from Dart via flutter_rust_bridge.

#[cfg(target_os = "android")]
mod android;

/// A remote desktop allocates several picture-sized buffers every frame (8 MB
/// at 1080p). Android's allocator hands each one back to the system when it
/// is freed, so the next is fresh memory that costs about 5 ms to fill on a
/// Pixel; mimalloc keeps freed memory for reuse, which brings that to about
/// 1.5 ms. Other platforms' allocators already reuse large blocks.
#[cfg(target_os = "android")]
#[global_allocator]
static ALLOCATOR: mimalloc::MiMalloc = mimalloc::MiMalloc;
pub mod api;

/// Session threads that panic, caught (see guarded.rs).
mod guarded;

/// Pictures still on the graphics card shown as they are (Linux).
#[cfg(target_os = "linux")]
mod card_texture;

// Injected by flutter_rust_bridge codegen; regenerate with
// `flutter_rust_bridge_codegen generate`.
mod frb_generated;
