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

// ---- Get Help: the screen's encoder hands its pictures over here ----

/// An encoded picture from the screen's encoder (HelpCapture.kt): H.264 in
/// Annex B, [size] bytes at [offset] of a direct [buffer] (MediaCodec's
/// output, read in place), a keyframe with its SPS and PPS before it.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_periscope_periscope_HelpCapture_nativeFrame(
    env: jni::JNIEnv,
    _class: jni::objects::JClass,
    buffer: jni::objects::JByteBuffer,
    offset: jni::sys::jint,
    size: jni::sys::jint,
    key: jni::sys::jboolean,
    width: jni::sys::jint,
    height: jni::sys::jint,
) {
    let Some(host) = crate::api::help::current() else { return };
    let (Ok(offset), Ok(size), Ok(width), Ok(height)) =
        (usize::try_from(offset), usize::try_from(size), u32::try_from(width), u32::try_from(height))
    else {
        return;
    };
    let Ok(base) = env.get_direct_buffer_address(&buffer) else { return };
    let Ok(capacity) = env.get_direct_buffer_capacity(&buffer) else { return };
    if base.is_null() || offset.saturating_add(size) > capacity || size == 0 {
        return;
    }
    // SAFETY: inside the direct buffer's capacity, checked above; MediaCodec
    // keeps the buffer until Kotlin releases it, after this returns.
    let data = unsafe { std::slice::from_raw_parts(base.add(offset), size) }.to_vec();
    host.frame(periscope_stream::host::Frame { data, key: key != 0, width, height });
}

/// The device's sound for the help session: [size] bytes of 16-bit stereo
/// at 48 kHz (little-endian, interleaved) at the start of a direct
/// [buffer] (AudioRecord's), as it's captured.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_periscope_periscope_HelpCapture_nativeSound(
    env: jni::JNIEnv,
    _class: jni::objects::JClass,
    buffer: jni::objects::JByteBuffer,
    size: jni::sys::jint,
) {
    let Some(host) = crate::api::help::current() else { return };
    let Ok(size) = usize::try_from(size) else { return };
    let Ok(base) = env.get_direct_buffer_address(&buffer) else { return };
    let Ok(capacity) = env.get_direct_buffer_capacity(&buffer) else { return };
    if base.is_null() || size > capacity || size < 2 {
        return;
    }
    // SAFETY: inside the direct buffer's capacity, checked above; Kotlin
    // reuses the buffer only after this returns.
    let bytes = unsafe { std::slice::from_raw_parts(base, size) };
    let pcm: Vec<i16> = bytes.chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]])).collect();
    host.sound(&pcm);
}

/// Ends the help session (the helper is told), from Kotlin: Periscope was
/// swiped away from Recents, and the app's own side may never run again.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_periscope_periscope_HelpCapture_nativeHelpStop(_env: jni::JNIEnv, _class: jni::objects::JClass) {
    crate::api::help::help_stop();
}

/// Whether the encoder should make its next picture a keyframe: a helper
/// just came in, or lost a packet it can't do without.
#[unsafe(no_mangle)]
pub extern "system" fn Java_app_periscope_periscope_HelpCapture_nativeWantsKeyframe(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
) -> jni::sys::jboolean {
    jni::sys::jboolean::from(crate::api::help::current().is_some_and(|h| h.take_keyframe_wish()))
}
