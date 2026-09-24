//! Bridge initialization, called once from Dart before any other call.

/// Sets up logging and panic handling on the Rust side.
///
/// `#[frb(init)]` makes flutter_rust_bridge call this automatically when the
/// Dart side initializes, so nothing else has to remember to.
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    // Not `setup_default_user_utils`, which logs at Trace: on Android that
    // writes a logcat line for every JNI call the texture code makes, dozens
    // per frame, which costs real time on a phone.
    flutter_rust_bridge::setup_log_to_console(if cfg!(debug_assertions) {
        log::LevelFilter::Info
    } else {
        log::LevelFilter::Warn
    });
    flutter_rust_bridge::setup_backtrace();
}
