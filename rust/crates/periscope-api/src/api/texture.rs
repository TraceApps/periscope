//! Frame delivery to Flutter via a platform texture.
//!
//! This is the path that decides whether a remote session feels live. Decoded
//! frames are written into a buffer here and handed to Flutter's rasterizer
//! directly; they never cross the Dart FFI boundary as byte arrays, which at
//! 1080p60 would mean copying roughly half a gigabyte a second through the
//! bridge.
//!
//! Threading rules come from `irondash_texture`:
//!
//! * the texture must be *created* on the platform thread,
//! * `PayloadProvider::get_payload` is called on the *raster* thread, so the
//!   provider must be `Send + Sync`,
//! * once converted to a `SendableTexture`, frames can be announced from any
//!   thread.

use std::collections::HashMap;
use std::mem::ManuallyDrop;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Instant;

use irondash_run_loop::util::Capsule;
use irondash_run_loop::{RunLoop, RunLoopSender};
#[cfg(target_os = "android")]
use irondash_texture::SendableTexture;
use irondash_texture::{BoxedPixelData, PayloadProvider, PixelDataProvider, SimplePixelData, Texture};

/// The most recently decoded frame, plus enough bookkeeping to report how the
/// pipeline is performing.
struct FrameBuffer {
    width: i32,
    height: i32,
    /// Pixel order follows `PixelData::FORMAT` for the current platform.
    data: Vec<u8>,
}

impl FrameBuffer {
    fn blank(width: i32, height: i32) -> Self {
        Self {
            width,
            height,
            data: vec![0; (width as usize) * (height as usize) * 4],
        }
    }
}

struct FrameProvider {
    frame: Mutex<FrameBuffer>,
    /// Counted on the raster thread, so it reflects frames Flutter actually
    /// drew rather than frames we produced.
    rasterized: AtomicU64,
}

impl PayloadProvider<BoxedPixelData> for FrameProvider {
    fn get_payload(&self) -> BoxedPixelData {
        let frame = self.frame.lock().unwrap();
        self.rasterized.fetch_add(1, Ordering::Relaxed);
        // One copy remains here because `SimplePixelData` takes ownership.
        // It is a plain memcpy inside Rust, not an FFI crossing. Replacing it
        // with a buffer swap is the next optimization if profiling asks for it.
        SimplePixelData::new_boxed(frame.width, frame.height, frame.data.clone())
    }
}

struct TextureEntry {
    provider: Arc<FrameProvider>,
    /// Released only on the platform thread; see the `Drop` impl.
    texture: ManuallyDrop<Output>,
    produced: AtomicU64,
    started: Instant,
    /// Set to stop any running test-pattern thread.
    stop: Arc<Mutex<bool>>,
    /// A snapshot asked for while a decoder draws straight to the screen;
    /// see [`periscope_core::FrameSink::snapshot_wanted`].
    snapshot_wanted: std::sync::atomic::AtomicBool,
    /// Pictures still on the graphics card, shown as they are (Linux, see
    /// crate::card_texture): a texture of their own, which the app shows in
    /// place of this one while they come. Released on the platform thread,
    /// as [texture] is.
    card: ManuallyDrop<Option<Card>>,
}

/// The texture for pictures on the graphics card, and what it shows.
#[flutter_rust_bridge::frb(ignore)]
struct Card {
    id: i64,
    provider: Arc<CardProvider>,
    #[cfg(target_os = "linux")]
    texture: SharedTexture<irondash_texture::BoxedGLTexture>,
    #[cfg(windows)]
    texture: SharedTexture<irondash_texture::BoxedTextureDescriptor<irondash_texture::DxgiSharedHandle>>,
}

/// The newest picture on the card, taken into the texture when Flutter
/// draws it (on its raster thread, in its GL context).
#[flutter_rust_bridge::frb(ignore)]
#[derive(Default)]
struct CardProvider {
    next: Mutex<Option<Box<dyn periscope_core::GpuPicture>>>,
    #[cfg(target_os = "linux")]
    texture: Mutex<Option<crate::card_texture::CardTexture>>,
    /// The pictures shown last (Windows), newest last: Flutter lets go of
    /// what it's handed before it draws, so the last few are kept here, and
    /// the decoder doesn't write a new picture into one still being drawn.
    #[cfg(windows)]
    current: Mutex<std::collections::VecDeque<Arc<Box<dyn periscope_core::GpuPicture>>>>,
    /// A picture couldn't be taken in: through memory for the rest of the
    /// session.
    failed: std::sync::atomic::AtomicBool,
    /// Pictures on the card are what's shown now.
    on: std::sync::atomic::AtomicBool,
    /// One couldn't be shown just now: the next picture is wanted at once
    /// (through memory).
    keyframe: std::sync::atomic::AtomicBool,
}

#[flutter_rust_bridge::frb(ignore)]
impl CardProvider {
    /// Whether pictures on the card can still be shown (none failed yet).
    fn takes(&self) -> bool {
        !self.failed.load(Ordering::Relaxed)
    }
}

/// A picture on the card as Flutter takes it on Windows: its DXGI shared
/// handle (a BGRA texture), kept while Flutter holds this.
#[cfg(windows)]
struct CardDescriptor {
    _picture: Option<Arc<Box<dyn periscope_core::GpuPicture>>>,
    handle: irondash_texture::DxgiSharedHandle,
    width: i32,
    height: i32,
}

#[cfg(windows)]
impl irondash_texture::TextureDescriptorProvider<irondash_texture::DxgiSharedHandle> for CardDescriptor {
    fn get(&self) -> irondash_texture::TextureDescriptor<'_, irondash_texture::DxgiSharedHandle> {
        irondash_texture::TextureDescriptor {
            handle: &self.handle,
            width: self.width,
            height: self.height,
            visible_width: self.width,
            visible_height: self.height,
            pixel_format: irondash_texture::PixelFormat::BGRA,
        }
    }
}

#[cfg(windows)]
impl PayloadProvider<irondash_texture::BoxedTextureDescriptor<irondash_texture::DxgiSharedHandle>> for CardProvider {
    fn get_payload(&self) -> irondash_texture::BoxedTextureDescriptor<irondash_texture::DxgiSharedHandle> {
        let mut current = self.current.lock().unwrap();
        if let Some(next) = self.next.lock().unwrap().take() {
            current.push_back(Arc::new(next));
            while current.len() > 3 {
                current.pop_front();
            }
        }
        let picture = current.back().cloned();
        let (handle, width, height) = picture
            .as_ref()
            .and_then(|p| p.shared_handle().map(|h| (h, p.width() as i32, p.height() as i32)))
            .unwrap_or((0, 0, 0));
        Box::new(CardDescriptor {
            _picture: picture,
            handle: irondash_texture::DxgiSharedHandle(handle as *mut std::ffi::c_void),
            width,
            height,
        })
    }
}

#[cfg(target_os = "linux")]
struct CardFrame {
    name: u32,
    width: i32,
    height: i32,
}

#[cfg(target_os = "linux")]
impl irondash_texture::GLTextureProvider for CardFrame {
    fn get(&self) -> irondash_texture::GLTexture<'_> {
        irondash_texture::GLTexture {
            target: crate::card_texture::GL_TEXTURE_2D,
            name: &self.name,
            width: self.width,
            height: self.height,
        }
    }
}

#[cfg(target_os = "linux")]
impl PayloadProvider<irondash_texture::BoxedGLTexture> for CardProvider {
    fn get_payload(&self) -> irondash_texture::BoxedGLTexture {
        let mut texture = self.texture.lock().unwrap();
        let next = self.next.lock().unwrap().take();
        if let Some(picture) = next
            && !self.failed.load(Ordering::Relaxed)
        {
            let shown = match texture.as_mut() {
                Some(t) => t.show(picture),
                None => crate::card_texture::CardTexture::new().and_then(|t| texture.insert(t).show(picture)),
            };
            if let Err(e) = shown {
                tracing::warn!("pictures on the graphics card can't be shown here ({e}); through memory instead");
                self.failed.store(true, Ordering::Relaxed);
                self.keyframe.store(true, Ordering::Relaxed);
            }
        }
        let (name, w, h) = texture.as_ref().map_or((0, 0, 0), crate::card_texture::CardTexture::texture);
        Box::new(CardFrame { name, width: w as i32, height: h as i32 })
    }
}

/// The last reference to an entry goes wherever it happens to be let go: the
/// session thread holding the frame sink, or a bridge worker. irondash only
/// allows a texture to be released on the platform thread (on Android,
/// Flutter throws from `unregisterTexture` otherwise and the app is killed),
/// so the texture itself is handed there to be dropped.
/// How pictures reach Flutter.
enum Output {
    /// irondash copies the frame buffer in on each commit.
    Pixels(SharedTexture),
    /// A surface a video decoder draws into itself; see
    /// [`create_video_texture`]. Until one does, the frame buffer is copied
    /// in here, as irondash would.
    #[cfg(target_os = "android")]
    Window {
        _texture: Arc<SendableTexture<irondash_texture::NativeWindow>>,
        window: ndk::native_window::NativeWindow,
        decoder: std::sync::atomic::AtomicBool,
    },
}

impl TextureEntry {
    /// Whether a decoder is drawing straight to the screen, so the frame
    /// buffer holds only what snapshots put there.
    fn decoded_elsewhere(&self) -> bool {
        if self.card.as_ref().is_some_and(|c| c.provider.on.load(Ordering::Relaxed)) {
            return true;
        }
        match &*self.texture {
            #[cfg(target_os = "android")]
            Output::Window { decoder, .. } => decoder.load(Ordering::Relaxed),
            _ => false,
        }
    }

    /// Shows the frame buffer.
    fn present(&self) {
        match &*self.texture {
            Output::Pixels(texture) => texture.mark_frame_available(),
            #[cfg(target_os = "android")]
            Output::Window {
                window, decoder, ..
            } => {
                if !decoder.load(Ordering::Relaxed) {
                    draw_to_window(window, &self.provider.frame.lock().unwrap());
                }
            }
        }
    }
}

/// Copies [frame] into [window]'s next buffer and posts it; the surface
/// tells Flutter itself.
#[cfg(target_os = "android")]
fn draw_to_window(window: &ndk::native_window::NativeWindow, frame: &FrameBuffer) {
    use ndk::hardware_buffer_format::HardwareBufferFormat;
    if frame.width <= 0 || frame.height <= 0 {
        return;
    }
    if (window.width(), window.height()) != (frame.width, frame.height) {
        let _ = window.set_buffers_geometry(
            frame.width,
            frame.height,
            Some(HardwareBufferFormat::R8G8B8A8_UNORM),
        );
    }
    let Ok(mut buffer) = window.lock(None) else { return };
    let (w, h) = (frame.width as usize, frame.height as usize);
    let (dst_w, dst_h, stride) = (buffer.width(), buffer.height(), buffer.stride());
    let bits = buffer.bits() as *mut u8;
    let row = w.min(dst_w) * 4;
    for y in 0..h.min(dst_h) {
        let src = &frame.data[y * w * 4..y * w * 4 + row];
        // SAFETY: the locked buffer is `stride` pixels a row, `dst_h` rows.
        unsafe { std::ptr::copy_nonoverlapping(src.as_ptr(), bits.add(y * stride * 4), row) };
    }
}

impl Drop for TextureEntry {
    fn drop(&mut self) {
        // SAFETY: taken exactly once, here, and never touched again.
        let texture = unsafe { ManuallyDrop::take(&mut self.texture) };
        // SAFETY: the same.
        let card = unsafe { ManuallyDrop::take(&mut self.card) };
        let texture = (texture, card);
        match RunLoop::sender_for_main_thread() {
            Ok(sender) => {
                let main = sender.clone();
                sender.send(move || {
                    // GLib runs it right here when the app is quitting
                    // (its main loop gone): left for the exit to clear.
                    if main.is_same_thread() {
                        drop(texture);
                    } else {
                        std::mem::forget(texture);
                    }
                });
            }
            // No platform thread to release it on: leaking one texture is
            // better than a crash.
            Err(_) => std::mem::forget(texture),
        }
    }
}

fn registry() -> &'static Mutex<HashMap<i64, Arc<TextureEntry>>> {
    static REGISTRY: OnceLock<Mutex<HashMap<i64, Arc<TextureEntry>>>> = OnceLock::new();
    REGISTRY.get_or_init(|| Mutex::new(HashMap::new()))
}

/// How the frame pipeline is performing, for the diagnostics panel.
#[derive(Debug, Clone)]
pub struct TextureStats {
    pub texture_id: i64,
    pub width: i32,
    pub height: i32,
    /// Frames written by the producer.
    pub frames_produced: u64,
    /// Frames Flutter's rasterizer actually pulled.
    pub frames_rasterized: u64,
    pub produced_fps: f64,
    pub rasterized_fps: f64,
}

/// Creates a texture and returns its id for Flutter's `Texture` widget.
///
/// `engine_handle` comes from `EngineContext.instance.getEngineHandle()` on the
/// Dart side.
pub fn create_frame_texture(engine_handle: i64, width: i32, height: i32) -> Result<i64, String> {
    if width <= 0 || height <= 0 {
        return Err("width and height must be positive".to_owned());
    }

    let provider = Arc::new(FrameProvider {
        frame: Mutex::new(FrameBuffer::blank(width, height)),
        rasterized: AtomicU64::new(0),
    });

    let provider_for_thread = provider.clone();

    // Texture creation must happen on the platform thread; flutter_rust_bridge
    // calls arrive on a worker thread, so hop across and wait for the id.
    let result = RunLoop::sender_for_main_thread()
        .map_err(|e| format!("no main thread run loop: {e:?}"))?
        .send_and_wait(move || -> Result<(i64, SharedTexture), String> {
            // Here because this is the first time Rust is on the platform
            // thread with an engine handle, which the setup needs.
            #[cfg(target_os = "android")]
            crate::android::init_ndk_context(engine_handle);
            let texture = Texture::new_with_provider(engine_handle, provider_for_thread)
                .map_err(|e| format!("could not create texture: {e:?}"))?;
            let id = texture.id();
            Ok((id, SharedTexture::new(texture)))
        });

    let (id, texture) = result?;
    register(id, provider, Output::Pixels(texture));
    Ok(id)
}

/// A texture for video: on Android, a surface the phone's hardware decoder
/// draws into itself, so pictures never pass through the processor (see
/// `periscope_rdp::h264_surface`). Everywhere else, and whenever no decoder
/// takes the surface, it works as [`create_frame_texture`]'s does; on Linux
/// with a texture beside it for pictures kept on the graphics card
/// ([`card_texture_id`]).
pub fn create_video_texture(engine_handle: i64, width: i32, height: i32) -> Result<i64, String> {
    #[cfg(target_os = "linux")]
    {
        let id = create_frame_texture(engine_handle, width, height)?;
        // PERISCOPE_ZERO_COPY=0: every picture through memory, as before.
        if std::env::var("PERISCOPE_ZERO_COPY").as_deref() == Ok("0") {
            return Ok(id);
        }
        let provider = Arc::new(CardProvider::default());
        let for_thread = provider.clone();
        let made = RunLoop::sender_for_main_thread()
            .map_err(|e| format!("no main thread run loop: {e:?}"))?
            .send_and_wait(move || -> Result<(i64, SharedTexture<irondash_texture::BoxedGLTexture>), String> {
                // GTK draws through EGL on Wayland; on X11 through GLX, where
                // a DMA-BUF can't be taken in (and the session would show
                // nothing before finding out).
                if !gdk_on_wayland() {
                    return Err("this window isn't on Wayland (GTK draws through GLX on X11)".to_owned());
                }
                let texture = Texture::new_with_provider(engine_handle, for_thread).map_err(|e| format!("could not create texture: {e:?}"))?;
                Ok((texture.id(), SharedTexture::new(texture)))
            });
        match made {
            Ok((card_id, texture)) => {
                if let Some(entry) = registry().lock().unwrap().get_mut(&id).and_then(Arc::get_mut) {
                    *entry.card = Some(Card { id: card_id, provider, texture });
                }
            }
            Err(e) => tracing::warn!("no texture for pictures on the graphics card: {e}"),
        }
        Ok(id)
    }
    // On Windows only when asked (PERISCOPE_ZERO_COPY=1), until it's been
    // seen to work on a real graphics card: a picture shared from the
    // decoder's device into Flutter's can't be checked from here, and one
    // that comes through wrong (black, or torn) would look like no picture.
    #[cfg(windows)]
    {
        let id = create_frame_texture(engine_handle, width, height)?;
        if std::env::var("PERISCOPE_ZERO_COPY").as_deref() != Ok("1") {
            return Ok(id);
        }
        let provider = Arc::new(CardProvider::default());
        let for_thread = provider.clone();
        type Shared = irondash_texture::BoxedTextureDescriptor<irondash_texture::DxgiSharedHandle>;
        let made = RunLoop::sender_for_main_thread()
            .map_err(|e| format!("no main thread run loop: {e:?}"))?
            .send_and_wait(move || -> Result<(i64, SharedTexture<Shared>), String> {
                let texture = Texture::new_with_provider(engine_handle, for_thread).map_err(|e| format!("could not create texture: {e:?}"))?;
                Ok((texture.id(), SharedTexture::new(texture)))
            });
        match made {
            Ok((card_id, texture)) => {
                tracing::info!("pictures on the graphics card: shared with Flutter (PERISCOPE_ZERO_COPY)");
                if let Some(entry) = registry().lock().unwrap().get_mut(&id).and_then(Arc::get_mut) {
                    *entry.card = Some(Card { id: card_id, provider, texture });
                }
            }
            Err(e) => tracing::warn!("no texture for pictures on the graphics card: {e}"),
        }
        Ok(id)
    }
    #[cfg(not(any(target_os = "android", target_os = "linux", windows)))]
    {
        create_frame_texture(engine_handle, width, height)
    }
    #[cfg(target_os = "android")]
    {
        if width <= 0 || height <= 0 {
            return Err("width and height must be positive".to_owned());
        }
        let provider = Arc::new(FrameProvider {
            frame: Mutex::new(FrameBuffer::blank(width, height)),
            rasterized: AtomicU64::new(0),
        });
        let (id, texture, window) = RunLoop::sender_for_main_thread()
            .map_err(|e| format!("no main thread run loop: {e:?}"))?
            .send_and_wait(move || -> Result<_, String> {
                crate::android::init_ndk_context(engine_handle);
                let texture = Texture::<irondash_texture::NativeWindow>::new(engine_handle)
                    .map_err(|e| format!("could not create texture: {e:?}"))?;
                let window = texture.get();
                // irondash's ndk-sys is an older one than ndk's: the same
                // ANativeWindow, typed twice.
                let window = std::ptr::NonNull::new(window.get_native_window().cast())
                    .ok_or("the texture has no surface")?;
                // SAFETY: live while irondash's handle is; this takes its own.
                let window = unsafe { ndk::native_window::NativeWindow::clone_from_ptr(window) };
                Ok((texture.id(), texture.into_sendable_texture(), window))
            })?;
        register(
            id,
            provider,
            Output::Window {
                _texture: texture,
                window,
                decoder: std::sync::atomic::AtomicBool::new(false),
            },
        );
        Ok(id)
    }
}

fn register(id: i64, provider: Arc<FrameProvider>, output: Output) {
    registry().lock().unwrap().insert(
        id,
        Arc::new(TextureEntry {
            provider,
            texture: ManuallyDrop::new(output),
            produced: AtomicU64::new(0),
            started: Instant::now(),
            stop: Arc::new(Mutex::new(false)),
            snapshot_wanted: std::sync::atomic::AtomicBool::new(false),
            card: ManuallyDrop::new(None),
        }),
    );
}

/// Whether GTK's display is a Wayland one (asked of the GTK the app runs, on
/// its thread): by its type's name, so nothing more is linked.
#[cfg(target_os = "linux")]
fn gdk_on_wayland() -> bool {
    // SAFETY: GTK's and GLib's own functions in this process, called on
    // GTK's thread; the name is GLib's, read at once.
    unsafe {
        let this = libloading::os::unix::Library::this();
        let display: Result<libloading::os::unix::Symbol<unsafe extern "C" fn() -> *mut std::ffi::c_void>, _> = this.get(b"gdk_display_get_default\0");
        let name: Result<libloading::os::unix::Symbol<unsafe extern "C" fn(*mut std::ffi::c_void) -> *const std::ffi::c_char>, _> =
            this.get(b"g_type_name_from_instance\0");
        let (Ok(display), Ok(name)) = (display, name) else { return false };
        let d = display();
        if d.is_null() {
            return false;
        }
        let n = name(d);
        !n.is_null() && std::ffi::CStr::from_ptr(n).to_bytes() == b"GdkWaylandDisplay"
    }
}

/// The texture for pictures kept on the graphics card beside video texture
/// [texture_id], where there is one: shown in its place while
/// BridgeEvent::AgentPicturesOnCard says they come.
#[flutter_rust_bridge::frb(sync)]
pub fn card_texture_id(texture_id: i64) -> Option<i64> {
    registry().lock().unwrap().get(&texture_id).and_then(|e| e.card.as_ref().map(|c| c.id))
}

fn entry(texture_id: i64) -> Result<Arc<TextureEntry>, String> {
    registry()
        .lock()
        .unwrap()
        .get(&texture_id)
        .cloned()
        .ok_or_else(|| format!("no texture with id {texture_id}"))
}

/// Drives an animated pattern from a Rust thread as fast as the pipeline
/// allows.
///
/// This exists to measure the real path end to end without Dart in the loop,
/// which is the only honest way to know whether the texture approach is fast
/// enough before a protocol depends on it.
pub fn start_test_pattern(texture_id: i64) -> Result<(), String> {
    let entry = entry(texture_id)?;
    *entry.stop.lock().unwrap() = false;

    let stop = entry.stop.clone();
    let entry_for_thread = entry.clone();

    std::thread::spawn(move || {
        let (width, height) = {
            let f = entry_for_thread.provider.frame.lock().unwrap();
            (f.width, f.height)
        };
        let mut tick: u32 = 0;

        while !*stop.lock().unwrap() {
            {
                let mut frame = entry_for_thread.provider.frame.lock().unwrap();
                render_pattern(&mut frame.data, width, height, tick);
            }
            entry_for_thread.produced.fetch_add(1, Ordering::Relaxed);
            entry_for_thread.present();
            tick = tick.wrapping_add(1);

            // Cap at roughly 120fps. Running flat out would measure how fast
            // we can spin, not whether the pipeline keeps up.
            std::thread::sleep(std::time::Duration::from_micros(8_333));
        }
    });

    Ok(())
}

pub fn stop_test_pattern(texture_id: i64) -> Result<(), String> {
    let entry = entry(texture_id)?;
    *entry.stop.lock().unwrap() = true;
    Ok(())
}

pub fn texture_stats(texture_id: i64) -> Result<TextureStats, String> {
    let entry = entry(texture_id)?;
    let (width, height) = {
        let f = entry.provider.frame.lock().unwrap();
        (f.width, f.height)
    };
    let produced = entry.produced.load(Ordering::Relaxed);
    let rasterized = entry.provider.rasterized.load(Ordering::Relaxed);
    let elapsed = entry.started.elapsed().as_secs_f64().max(0.000_001);

    Ok(TextureStats {
        texture_id,
        width,
        height,
        frames_produced: produced,
        frames_rasterized: rasterized,
        produced_fps: produced as f64 / elapsed,
        rasterized_fps: rasterized as f64 / elapsed,
    })
}

/// A small copy of what a texture is showing.
pub struct TextureSnapshot {
    pub width: u32,
    pub height: u32,
    /// RGBA, row order.
    pub rgba: Vec<u8>,
}

/// A copy of the texture's current frame, at most `max_width` wide, for the
/// host list's "as last seen" previews. None when nothing has been drawn.
pub fn snapshot_texture(texture_id: i64, max_width: u32) -> Option<TextureSnapshot> {
    let entry = registry().lock().unwrap().get(&texture_id).cloned()?;
    // Decoded straight to the screen: the session makes a copy of the
    // picture on the side, from the next keyframe, which takes a moment.
    if entry.decoded_elsewhere() {
        let before = entry.produced.load(Ordering::Relaxed);
        entry.snapshot_wanted.store(true, Ordering::Relaxed);
        let deadline = Instant::now() + std::time::Duration::from_millis(1500);
        while entry.produced.load(Ordering::Relaxed) == before && Instant::now() < deadline {
            std::thread::sleep(std::time::Duration::from_millis(20));
        }
    }
    let frame = entry.provider.frame.lock().unwrap();
    if frame.width <= 0 || frame.height <= 0 || frame.data.iter().all(|b| *b == 0) {
        return None;
    }
    let (w, h, rgba) = downscale(
        &frame.data,
        frame.width as u32,
        frame.height as u32,
        max_width.max(1),
    );
    Some(TextureSnapshot {
        width: w,
        height: h,
        rgba,
    })
}

/// A copy of the texture's frame when it has changed since `seen` (the
/// count of frames written, updated here), for a recording. None when it
/// hasn't, or when a decoder draws straight to the screen (there's nothing
/// in memory to copy); an error once the texture is gone.
pub(crate) fn frame_if_new(texture_id: i64, seen: &mut u64) -> Result<Option<(u32, u32, Vec<u8>)>, ()> {
    let entry = registry().lock().unwrap().get(&texture_id).cloned().ok_or(())?;
    let produced = entry.produced.load(Ordering::Relaxed);
    if produced == *seen || entry.decoded_elsewhere() {
        return Ok(None);
    }
    *seen = produced;
    let frame = entry.provider.frame.lock().unwrap();
    if frame.width <= 0 || frame.height <= 0 {
        return Ok(None);
    }
    Ok(Some((frame.width as u32, frame.height as u32, frame.data.clone())))
}

/// [downscale], for a recording's pictures.
pub(crate) fn shrink(src: &[u8], width: u32, height: u32, max_width: u32) -> (u32, u32, Vec<u8>) {
    downscale(src, width, height, max_width)
}

/// Shrinks an RGBA image to at most `max_width` wide by averaging each block
/// of source pixels, which keeps text as a readable blur rather than the
/// sparkle nearest-neighbour gives.
fn downscale(src: &[u8], width: u32, height: u32, max_width: u32) -> (u32, u32, Vec<u8>) {
    if width <= max_width {
        return (width, height, src.to_vec());
    }
    let out_w = max_width;
    let out_h = ((u64::from(height) * u64::from(out_w)) / u64::from(width)).max(1) as u32;
    let mut out = vec![0u8; (out_w * out_h * 4) as usize];
    for oy in 0..out_h {
        let y0 = oy * height / out_h;
        let y1 = ((oy + 1) * height / out_h).max(y0 + 1).min(height);
        for ox in 0..out_w {
            let x0 = ox * width / out_w;
            let x1 = ((ox + 1) * width / out_w).max(x0 + 1).min(width);
            let mut sum = [0u32; 4];
            for y in y0..y1 {
                let row = (y * width) as usize * 4;
                for x in x0..x1 {
                    let i = row + x as usize * 4;
                    for c in 0..4 {
                        sum[c] += u32::from(src[i + c]);
                    }
                }
            }
            let n = (y1 - y0) * (x1 - x0);
            let o = ((oy * out_w + ox) * 4) as usize;
            for c in 0..4 {
                out[o + c] = (sum[c] / n) as u8;
            }
        }
    }
    (out_w, out_h, out)
}

pub fn dispose_texture(texture_id: i64) -> Result<(), String> {
    if let Some(entry) = registry().lock().unwrap().remove(&texture_id) {
        *entry.stop.lock().unwrap() = true;
    }
    Ok(())
}

/// A moving gradient with a sweeping bar.
///
/// Deliberately not a static image: a still frame cannot reveal tearing,
/// stutter or a stalled rasterizer, and those are exactly what this is meant
/// to expose.
fn render_pattern(data: &mut [u8], width: i32, height: i32, tick: u32) {
    let w = width as usize;
    let h = height as usize;
    let phase = (tick % 360) as f32;
    let bar = ((tick as usize) * 7) % w.max(1);

    for y in 0..h {
        let row = y * w * 4;
        let gy = ((y as f32 / h as f32) * 255.0) as u8;
        for x in 0..w {
            let i = row + x * 4;
            let gx = (((x as f32 / w as f32) * 255.0 + phase) as u32 % 255) as u8;
            let on_bar = x.abs_diff(bar) < 3;
            let (r, g, b) = if on_bar {
                (255u8, 255u8, 255u8)
            } else {
                (gx, gy, 0x80)
            };
            // RGBA, which is PixelData::FORMAT on every platform irondash
            // supports. (An earlier comment here argued the order did not
            // matter; that is how a red/blue swap went unnoticed.)
            data[i] = r;
            data[i + 1] = g;
            data[i + 2] = b;
            data[i + 3] = 255;
        }
    }
}

// ---------------------------------------------------------------------------
// FrameSink: how a protocol backend writes into a texture.
// ---------------------------------------------------------------------------

/// Adapts a registered texture to the protocol-agnostic [`FrameSink`] trait.
///
/// Every write is clamped to the framebuffer. A remote server is untrusted
/// input, and a rectangle that overruns the buffer would be a memory-safety
/// bug in any language that allowed it and a panic in this one, so the bounds
/// are enforced here rather than trusted from the wire.
/// A texture made on the platform thread and only touched there; new
/// frames are told it through the platform's run loop. irondash's
/// SendableTexture panics when that run loop is gone (the app quitting:
/// GLib then runs what's sent on the sender's own thread), which aborts
/// the app; here a frame told from the wrong thread is skipped.
struct SharedTexture<T: 'static = Box<dyn PixelDataProvider>> {
    sender: RunLoopSender,
    texture: Arc<Mutex<MainOnly<T>>>,
}

/// The texture, let go only on the platform thread. The last frame's notice
/// can be the one to let it go, run on the decoder's thread as the app
/// quits; dropping it there would panic (irondash's Capsule), so it's left
/// for the exit to clear instead.
struct MainOnly<T: 'static>(ManuallyDrop<Capsule<Texture<T>>>);

impl<T: 'static> Drop for MainOnly<T> {
    fn drop(&mut self) {
        if self.0.get_ref().is_ok() {
            // SAFETY: dropped once, here, on its own thread.
            unsafe { ManuallyDrop::drop(&mut self.0) };
        }
    }
}

impl<T: 'static> SharedTexture<T> {
    /// Made on the platform thread.
    fn new(texture: Texture<T>) -> Self {
        Self {
            sender: RunLoop::current().new_sender(),
            texture: Arc::new(Mutex::new(MainOnly(ManuallyDrop::new(Capsule::new(texture))))),
        }
    }

    fn mark_frame_available(&self) {
        let texture = self.texture.clone();
        let tell = move || {
            if let Ok(texture) = texture.lock().unwrap().0.get_ref() {
                let _ = texture.mark_frame_available();
            }
        };
        if self.sender.is_same_thread() {
            tell();
        } else {
            self.sender.send(tell);
        }
    }
}

pub(crate) struct TextureSink {
    entry: Arc<TextureEntry>,
}

impl periscope_core::FrameSink for TextureSink {
    fn resize(&self, width: u16, height: u16) {
        let mut frame = self.entry.provider.frame.lock().unwrap();
        *frame = FrameBuffer::blank(width as i32, height as i32);
    }

    fn blit(&self, x: u16, y: u16, width: u16, height: u16, data: &[u8]) {
        let mut frame = self.entry.provider.frame.lock().unwrap();
        let fb_w = frame.width as usize;
        let fb_h = frame.height as usize;
        let (x, y, w, h) = (x as usize, y as usize, width as usize, height as usize);

        if x >= fb_w || y >= fb_h {
            return;
        }
        let copy_w = w.min(fb_w - x);
        let copy_h = h.min(fb_h - y);

        for row in 0..copy_h {
            let src = row * w * 4;
            let dst = ((y + row) * fb_w + x) * 4;
            let len = copy_w * 4;
            if src + len > data.len() || dst + len > frame.data.len() {
                break;
            }
            frame.data[dst..dst + len].copy_from_slice(&data[src..src + len]);
        }
    }

    fn copy_rect(&self, src_x: u16, src_y: u16, dst_x: u16, dst_y: u16, width: u16, height: u16) {
        let mut frame = self.entry.provider.frame.lock().unwrap();
        let fb_w = frame.width as usize;
        let fb_h = frame.height as usize;
        let (sx, sy, dx, dy) = (
            src_x as usize,
            src_y as usize,
            dst_x as usize,
            dst_y as usize,
        );
        let mut w = width as usize;
        let mut h = height as usize;

        if sx >= fb_w || sy >= fb_h || dx >= fb_w || dy >= fb_h {
            return;
        }
        w = w.min(fb_w - sx).min(fb_w - dx);
        h = h.min(fb_h - sy).min(fb_h - dy);
        if w == 0 || h == 0 {
            return;
        }

        // Rows are copied through a scratch buffer because source and
        // destination may overlap, which is the whole point of CopyRect (it is
        // how servers express scrolling).
        let mut scratch = vec![0u8; w * 4];
        let rows: Box<dyn Iterator<Item = usize>> = if dy > sy {
            Box::new((0..h).rev())
        } else {
            Box::new(0..h)
        };
        for row in rows {
            let s = ((sy + row) * fb_w + sx) * 4;
            let d = ((dy + row) * fb_w + dx) * 4;
            let len = w * 4;
            scratch.copy_from_slice(&frame.data[s..s + len]);
            frame.data[d..d + len].copy_from_slice(&scratch);
        }
    }

    fn commit(&self) {
        self.entry.produced.fetch_add(1, Ordering::Relaxed);
        self.entry.present();
    }

    fn video_surface(&self) -> Option<periscope_core::VideoSurface> {
        match &*self.entry.texture {
            #[cfg(target_os = "android")]
            Output::Window { window, .. } => {
                Some(periscope_core::VideoSurface(window.ptr().cast()))
            }
            _ => None,
        }
    }

    fn snapshot_wanted(&self) -> bool {
        self.entry.snapshot_wanted.swap(false, Ordering::Relaxed)
    }

    fn snapshot_pending(&self) -> bool {
        self.entry.snapshot_wanted.load(Ordering::Relaxed)
    }

    fn keyframe_wanted(&self) -> bool {
        self.entry.card.as_ref().is_some_and(|c| c.provider.keyframe.swap(false, Ordering::Relaxed))
    }

    fn takes_gpu_pictures(&self) -> bool {
        self.entry.card.as_ref().is_some_and(|c| c.provider.takes())
    }

    fn present_gpu(&self, picture: Box<dyn periscope_core::GpuPicture>) {
        let Some(card) = self.entry.card.as_ref() else { return };
        *card.provider.next.lock().unwrap() = Some(picture);
        card.provider.on.store(true, Ordering::Relaxed);
        self.entry.produced.fetch_add(1, Ordering::Relaxed);
        #[cfg(any(target_os = "linux", windows))]
        card.texture.mark_frame_available();
    }

    fn gpu_pictures_stopped(&self) {
        if let Some(card) = self.entry.card.as_ref() {
            card.provider.on.store(false, Ordering::Relaxed);
            card.provider.next.lock().unwrap().take();
        }
    }

    fn video_surface_in_use(&self, in_use: bool) {
        #[cfg(target_os = "android")]
        if let Output::Window { decoder, .. } = &*self.entry.texture {
            decoder.store(in_use, Ordering::Relaxed);
        }
        let _ = in_use;
    }
}

/// A sink for an already-registered texture.
pub(crate) fn sink_for(texture_id: i64) -> Result<Arc<dyn periscope_core::FrameSink>, String> {
    Ok(Arc::new(TextureSink {
        entry: entry(texture_id)?,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn downscaling_averages_blocks_and_keeps_the_aspect_ratio() {
        // 4x2: left half red, right half blue.
        let mut src = Vec::new();
        for _ in 0..2 {
            for x in 0..4 {
                src.extend_from_slice(if x < 2 {
                    &[255, 0, 0, 255]
                } else {
                    &[0, 0, 255, 255]
                });
            }
        }
        let (w, h, out) = downscale(&src, 4, 2, 2);
        assert_eq!((w, h), (2, 1));
        assert_eq!(out, vec![255, 0, 0, 255, 0, 0, 255, 255]);
    }

    /// Where Flutter doesn't draw through EGL (here: no context at all), a
    /// picture on the card can't be taken in: the provider stops taking
    /// them, so pictures come through memory for the rest of the session.
    #[cfg(target_os = "linux")]
    #[test]
    fn without_egl_pictures_go_back_through_memory() {
        use periscope_core::GpuPicture;
        struct Fake;
        impl GpuPicture for Fake {
            fn width(&self) -> u32 {
                4
            }
            fn height(&self) -> u32 {
                4
            }
            fn dma_buf(&self) -> Option<periscope_core::DmaBuf> {
                Some(periscope_core::DmaBuf { fd: -1, offset: 0, pitch: 16, fourcc: 0, modifier: 0 })
            }
            fn pixels(&self) -> Option<Vec<u8>> {
                None
            }
        }
        let provider = CardProvider::default();
        assert!(provider.takes());
        *provider.next.lock().unwrap() = Some(Box::new(Fake));
        let frame = provider.get_payload();
        assert_eq!(irondash_texture::GLTextureProvider::get(&*frame).width, 0);
        assert!(!provider.takes(), "a picture that couldn't be taken in gives up on the card");
    }

    #[test]
    fn small_images_are_left_alone() {
        let src = vec![9u8; 3 * 3 * 4];
        let (w, h, out) = downscale(&src, 3, 3, 100);
        assert_eq!((w, h), (3, 3));
        assert_eq!(out, src);
    }

    #[test]
    fn a_blank_frame_is_the_right_size() {
        let f = FrameBuffer::blank(4, 3);
        assert_eq!(f.data.len(), 4 * 3 * 4);
        assert!(f.data.iter().all(|b| *b == 0));
    }

    #[test]
    fn the_pattern_fills_every_pixel_opaque() {
        let mut data = vec![0u8; 8 * 8 * 4];
        render_pattern(&mut data, 8, 8, 0);
        for px in data.as_chunks::<4>().0 {
            assert_eq!(px[3], 255, "alpha must be opaque");
        }
    }

    #[test]
    fn the_pattern_actually_changes_between_ticks() {
        let mut a = vec![0u8; 16 * 16 * 4];
        let mut b = vec![0u8; 16 * 16 * 4];
        render_pattern(&mut a, 16, 16, 0);
        render_pattern(&mut b, 16, 16, 40);
        assert_ne!(a, b, "a static pattern cannot reveal stutter");
    }
}
