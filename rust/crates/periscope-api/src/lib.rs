//! Periscope's bridge surface, consumed from Dart via flutter_rust_bridge.

#[cfg(target_os = "android")]
mod android;
pub mod api;

// Injected by flutter_rust_bridge codegen; regenerate with
// `flutter_rust_bridge_codegen generate`.
mod frb_generated;
