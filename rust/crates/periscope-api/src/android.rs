//! Android process setup that Rust crates expect and Flutter does not do.

use std::sync::OnceLock;

use irondash_engine_context::EngineContext;

/// Kept for the life of the process: ndk-context holds a raw pointer to it.
static APP_CONTEXT: OnceLock<jni::objects::GlobalRef> = OnceLock::new();

/// Gives ndk-context the JavaVM and the application Context.
///
/// cpal's AAudio backend calls into Java through ndk-context to read the
/// output buffer size, and panics when it was never initialized. That panic
/// would land on a session thread the first time a server sent sound, ending
/// the session with no explanation. Must run on the platform thread, which
/// `get_activity` requires.
pub(crate) fn init_ndk_context(engine_handle: i64) {
    if APP_CONTEXT.get().is_some() {
        return;
    }
    let result = (|| -> Result<(), String> {
        let engine = EngineContext::get().map_err(|e| format!("{e:?}"))?;
        let vm = EngineContext::get_java_vm().map_err(|e| format!("{e:?}"))?;
        let activity = engine
            .get_activity(engine_handle)
            .map_err(|e| format!("{e:?}"))?;
        let mut env = vm.get_env().map_err(|e| e.to_string())?;
        // The application context, not the activity: an activity is torn
        // down and replaced on every rotation.
        let app = env
            .call_method(
                activity.as_obj(),
                "getApplicationContext",
                "()Landroid/content/Context;",
                &[],
            )
            .and_then(|v| v.l())
            .map_err(|e| e.to_string())?;
        let global = env.new_global_ref(app).map_err(|e| e.to_string())?;
        // SAFETY: both pointers stay valid for the life of the process: the
        // JavaVM by definition, the context because APP_CONTEXT keeps a
        // global reference to it that is never released.
        unsafe {
            ndk_context::initialize_android_context(
                vm.get_java_vm_pointer().cast(),
                global.as_obj().as_raw().cast(),
            );
        }
        let _ = APP_CONTEXT.set(global);
        Ok(())
    })();
    if let Err(e) = result {
        tracing::warn!("could not initialize ndk-context, remote audio will be unavailable: {e}");
    }
}
