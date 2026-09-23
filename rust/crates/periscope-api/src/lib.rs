//! Periscope's bridge surface, consumed from Dart via flutter_rust_bridge.

pub mod api;
#[cfg(target_os = "android")]
mod android;

// Injected by flutter_rust_bridge codegen; regenerate with
// `flutter_rust_bridge_codegen generate`.
mod frb_generated;
