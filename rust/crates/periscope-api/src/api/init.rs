//! Bridge initialization, called once from Dart before any other call.

/// Sets up logging and panic handling on the Rust side.
///
/// `#[frb(init)]` makes flutter_rust_bridge call this automatically when the
/// Dart side initializes, so nothing else has to remember to.
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}
