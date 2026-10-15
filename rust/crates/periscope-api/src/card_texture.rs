//! Pictures still on the graphics card, shown as they are (Linux): each one
//! a DMA-BUF of RGB (periscope_core::GpuPicture, from the hardware decoder),
//! taken into a GL texture of ours through an EGLImage, on the thread and
//! in the GL context Flutter draws with. Nothing comes back to memory.
//!
//! EGL and GL are loaded when first needed, not linked: a computer where
//! Flutter draws through GLX (some X11 desktops) has no EGL context to take
//! a DMA-BUF into, and its pictures come through memory as before.
//!
//! Only the 2D texture binding is touched in Flutter's context, and put
//! back. A picture is kept until the one after next is shown, so the card
//! never writes over one still being drawn.

use std::ffi::c_void;
use std::sync::OnceLock;

use periscope_core::GpuPicture;

const EGL_NONE: i32 = 0x3038;
const EGL_WIDTH: i32 = 0x3057;
const EGL_HEIGHT: i32 = 0x3056;
const EGL_LINUX_DMA_BUF_EXT: u32 = 0x3270;
const EGL_LINUX_DRM_FOURCC_EXT: i32 = 0x3271;
const EGL_DMA_BUF_PLANE0_FD_EXT: i32 = 0x3272;
const EGL_DMA_BUF_PLANE0_OFFSET_EXT: i32 = 0x3273;
const EGL_DMA_BUF_PLANE0_PITCH_EXT: i32 = 0x3274;
const EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT: i32 = 0x3443;
const EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT: i32 = 0x3444;
/// DRM's "no modifier said" (DRM_FORMAT_MOD_INVALID).
const MOD_INVALID: u64 = 0x00ff_ffff_ffff_ffff;

pub const GL_TEXTURE_2D: u32 = 0x0DE1;
const GL_TEXTURE_BINDING_2D: u32 = 0x8069;
const GL_TEXTURE_MIN_FILTER: u32 = 0x2801;
const GL_TEXTURE_MAG_FILTER: u32 = 0x2800;
const GL_TEXTURE_WRAP_S: u32 = 0x2802;
const GL_TEXTURE_WRAP_T: u32 = 0x2803;
const GL_LINEAR: i32 = 0x2601;
const GL_CLAMP_TO_EDGE: i32 = 0x812F;

type EglImage = *mut c_void;

/// The EGL and GL calls used, from the system's libEGL.
pub struct Egl {
    _lib: libloading::Library,
    get_current_display: unsafe extern "C" fn() -> *mut c_void,
    get_current_context: unsafe extern "C" fn() -> *mut c_void,
    create_image: unsafe extern "C" fn(*mut c_void, *mut c_void, u32, *mut c_void, *const i32) -> EglImage,
    destroy_image: unsafe extern "C" fn(*mut c_void, EglImage) -> u32,
    image_target_texture: unsafe extern "C" fn(u32, EglImage),
    gen_textures: unsafe extern "C" fn(i32, *mut u32),
    delete_textures: unsafe extern "C" fn(i32, *const u32),
    bind_texture: unsafe extern "C" fn(u32, u32),
    tex_parameteri: unsafe extern "C" fn(u32, u32, i32),
    get_integerv: unsafe extern "C" fn(u32, *mut i32),
    get_error: unsafe extern "C" fn() -> u32,
}

impl Egl {
    /// Loaded once, kept for the run; why not, where it can't be.
    pub fn get() -> Result<&'static Egl, String> {
        static EGL: OnceLock<Result<Egl, String>> = OnceLock::new();
        EGL.get_or_init(|| {
            // SAFETY: the system's EGL, its functions of the types EGL
            // defines, kept with the library.
            unsafe { Self::load() }
        })
        .as_ref()
        .map_err(Clone::clone)
    }

    unsafe fn load() -> Result<Self, String> {
        // SAFETY: as get says.
        unsafe {
            let lib = libloading::Library::new("libEGL.so.1").map_err(|e| format!("no EGL: {e}"))?;
            let proc_address: unsafe extern "C" fn(*const std::ffi::c_char) -> *mut c_void =
                *lib.get(b"eglGetProcAddress\0").map_err(|e| e.to_string())?;
            let find = |name: &std::ffi::CStr| -> Result<*mut c_void, String> {
                let p = proc_address(name.as_ptr());
                if p.is_null() {
                    Err(format!("EGL has no {}", name.to_string_lossy()))
                } else {
                    Ok(p)
                }
            };
            Ok(Self {
                get_current_display: *lib.get(b"eglGetCurrentDisplay\0").map_err(|e| e.to_string())?,
                get_current_context: *lib.get(b"eglGetCurrentContext\0").map_err(|e| e.to_string())?,
                create_image: std::mem::transmute::<*mut c_void, _>(find(c"eglCreateImageKHR")?),
                destroy_image: std::mem::transmute::<*mut c_void, _>(find(c"eglDestroyImageKHR")?),
                image_target_texture: std::mem::transmute::<*mut c_void, _>(find(c"glEGLImageTargetTexture2DOES")?),
                gen_textures: std::mem::transmute::<*mut c_void, _>(find(c"glGenTextures")?),
                delete_textures: std::mem::transmute::<*mut c_void, _>(find(c"glDeleteTextures")?),
                bind_texture: std::mem::transmute::<*mut c_void, _>(find(c"glBindTexture")?),
                tex_parameteri: std::mem::transmute::<*mut c_void, _>(find(c"glTexParameteri")?),
                get_integerv: std::mem::transmute::<*mut c_void, _>(find(c"glGetIntegerv")?),
                get_error: std::mem::transmute::<*mut c_void, _>(find(c"glGetError")?),
                _lib: lib,
            })
        }
    }
}

/// A picture taken in, and what it was taken in as.
struct Shown {
    _picture: Box<dyn GpuPicture>,
    image: EglImage,
}

/// Our texture in Flutter's context, showing the newest picture taken in.
pub struct CardTexture {
    egl: &'static Egl,
    /// Flutter's display and context, where the texture and images live.
    display: *mut c_void,
    context: *mut c_void,
    texture: u32,
    width: u32,
    height: u32,
    /// The picture shown, and the one before (kept until it's surely drawn).
    shown: Option<Shown>,
    before: Option<Shown>,
}

// SAFETY: used on the raster thread only (behind the provider's lock); the
// raw EGL handles are just numbers to any other.
unsafe impl Send for CardTexture {}

impl CardTexture {
    /// Ready to take pictures in the GL context current on this thread:
    /// an EGL one, or why not.
    pub fn new() -> Result<Self, String> {
        let egl = Egl::get()?;
        // SAFETY: plain queries of this thread's current context.
        let (display, context) = unsafe { ((egl.get_current_display)(), (egl.get_current_context)()) };
        if display.is_null() || context.is_null() {
            return Err("Flutter isn't drawing through EGL here".to_owned());
        }
        Ok(Self { egl, display, context, texture: 0, width: 0, height: 0, shown: None, before: None })
    }

    /// The texture (GL_TEXTURE_2D) and its size, for Flutter.
    pub fn texture(&self) -> (u32, u32, u32) {
        (self.texture, self.width, self.height)
    }

    /// [picture] taken in: from now on the texture is it.
    pub fn show(&mut self, picture: Box<dyn GpuPicture>) -> Result<(), String> {
        let plane = picture.dma_buf().ok_or("not a DMA-BUF")?;
        let (w, h) = (picture.width(), picture.height());
        let e = self.egl;
        let mut attrs = vec![
            EGL_WIDTH,
            w as i32,
            EGL_HEIGHT,
            h as i32,
            EGL_LINUX_DRM_FOURCC_EXT,
            plane.fourcc as i32,
            EGL_DMA_BUF_PLANE0_FD_EXT,
            plane.fd,
            EGL_DMA_BUF_PLANE0_OFFSET_EXT,
            plane.offset as i32,
            EGL_DMA_BUF_PLANE0_PITCH_EXT,
            plane.pitch as i32,
        ];
        if plane.modifier != MOD_INVALID {
            attrs.extend([
                EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT,
                (plane.modifier & 0xffff_ffff) as u32 as i32,
                EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT,
                (plane.modifier >> 32) as u32 as i32,
            ]);
        }
        attrs.push(EGL_NONE);
        // SAFETY: EGL and GL calls on this thread's current context, with
        // an attribute list ended by EGL_NONE; the binding put back.
        unsafe {
            let display = self.display;
            if (e.get_current_context)() != self.context {
                return Err("not in the context the texture was made in".to_owned());
            }
            let image = (e.create_image)(display, std::ptr::null_mut(), EGL_LINUX_DMA_BUF_EXT, std::ptr::null_mut(), attrs.as_ptr());
            if image.is_null() {
                return Err("EGL wouldn't take the picture".to_owned());
            }
            // Errors left from before (Flutter's own) aren't this one's.
            for _ in 0..16 {
                if (e.get_error)() == 0 {
                    break;
                }
            }
            let mut bound = 0i32;
            (e.get_integerv)(GL_TEXTURE_BINDING_2D, &mut bound);
            if self.texture == 0 {
                (e.gen_textures)(1, &mut self.texture);
            }
            (e.bind_texture)(GL_TEXTURE_2D, self.texture);
            (e.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            (e.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            (e.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            (e.tex_parameteri)(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
            (e.image_target_texture)(GL_TEXTURE_2D, image);
            let error = (e.get_error)();
            (e.bind_texture)(GL_TEXTURE_2D, bound as u32);
            if error != 0 {
                (e.destroy_image)(display, image);
                return Err(format!("GL wouldn't take the picture (error {error:#x})"));
            }
            // The one before last goes now: it's been drawn.
            if let Some(old) = self.before.take() {
                (e.destroy_image)(display, old.image);
            }
            self.before = self.shown.replace(Shown { _picture: picture, image });
        }
        self.width = w;
        self.height = h;
        Ok(())
    }
}

impl Drop for CardTexture {
    fn drop(&mut self) {
        let e = self.egl;
        // SAFETY: images go with the display they were made on, from any
        // thread; the texture only where its context is current (else it
        // goes with the context).
        unsafe {
            for s in [self.shown.take(), self.before.take()].into_iter().flatten() {
                (e.destroy_image)(self.display, s.image);
            }
            if self.texture != 0 && (e.get_current_context)() == self.context {
                (e.delete_textures)(1, &self.texture);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A GL context of its own on the graphics card, with no display (EGL's
    /// surfaceless platform), made current on this thread: as Flutter's is
    /// when it asks for the texture.
    unsafe fn context(egl: &libloading::Library) -> Option<()> {
        // SAFETY: EGL's functions, of the types EGL defines.
        unsafe {
            let proc_address: unsafe extern "C" fn(*const std::ffi::c_char) -> *mut c_void = *egl.get(b"eglGetProcAddress\0").ok()?;
            let platform_display: unsafe extern "C" fn(u32, *mut c_void, *const i32) -> *mut c_void =
                std::mem::transmute(proc_address(c"eglGetPlatformDisplayEXT".as_ptr()));
            let initialize: unsafe extern "C" fn(*mut c_void, *mut i32, *mut i32) -> u32 = *egl.get(b"eglInitialize\0").ok()?;
            let bind_api: unsafe extern "C" fn(u32) -> u32 = *egl.get(b"eglBindAPI\0").ok()?;
            let choose: unsafe extern "C" fn(*mut c_void, *const i32, *mut *mut c_void, i32, *mut i32) -> u32 = *egl.get(b"eglChooseConfig\0").ok()?;
            let create: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void, *const i32) -> *mut c_void = *egl.get(b"eglCreateContext\0").ok()?;
            let make_current: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void, *mut c_void) -> u32 = *egl.get(b"eglMakeCurrent\0").ok()?;
            const SURFACELESS: u32 = 0x31DD;
            let display = platform_display(SURFACELESS, std::ptr::null_mut(), [EGL_NONE].as_ptr());
            if display.is_null() || initialize(display, std::ptr::null_mut(), std::ptr::null_mut()) == 0 {
                return None;
            }
            bind_api(0x30A0);
            let mut config = std::ptr::null_mut();
            let mut n = 0;
            let wanted = [0x3040, 4, 0x3033, 0, EGL_NONE];
            if choose(display, wanted.as_ptr(), &mut config, 1, &mut n) == 0 || n == 0 {
                return None;
            }
            let ctx = create(display, config, std::ptr::null_mut(), [0x3098, 2, EGL_NONE].as_ptr());
            (!ctx.is_null() && make_current(display, std::ptr::null_mut(), std::ptr::null_mut(), ctx) != 0).then_some(())
        }
    }

    /// The texture's pixels, read back through a framebuffer.
    unsafe fn read_back(egl: &libloading::Library, texture: u32, w: u32, h: u32) -> Vec<u8> {
        // SAFETY: GL calls on the current context, a buffer of the size read.
        unsafe {
            let proc_address: unsafe extern "C" fn(*const std::ffi::c_char) -> *mut c_void = *egl.get(b"eglGetProcAddress\0").unwrap();
            let gl = |name: &std::ffi::CStr| proc_address(name.as_ptr());
            let gen_fb: unsafe extern "C" fn(i32, *mut u32) = std::mem::transmute(gl(c"glGenFramebuffers"));
            let bind_fb: unsafe extern "C" fn(u32, u32) = std::mem::transmute(gl(c"glBindFramebuffer"));
            let attach: unsafe extern "C" fn(u32, u32, u32, u32, i32) = std::mem::transmute(gl(c"glFramebufferTexture2D"));
            let status: unsafe extern "C" fn(u32) -> u32 = std::mem::transmute(gl(c"glCheckFramebufferStatus"));
            let read: unsafe extern "C" fn(i32, i32, i32, i32, u32, u32, *mut c_void) = std::mem::transmute(gl(c"glReadPixels"));
            let mut fb = 0;
            gen_fb(1, &mut fb);
            bind_fb(0x8D40, fb);
            attach(0x8D40, 0x8CE0, GL_TEXTURE_2D, texture, 0);
            assert_eq!(status(0x8D40), 0x8CD5, "the texture can't be read back");
            let mut out = vec![0u8; (w * h * 4) as usize];
            read(0, 0, w as i32, h as i32, 0x1908, 0x1401, out.as_mut_ptr().cast());
            out
        }
    }

    /// A picture decoded on the card, taken into the texture, reads back as
    /// that picture: every pixel, every frame.
    #[test]
    fn a_picture_on_the_card_is_shown_as_it_is() {
        use periscope_rdp::video_hw::{Codec, FfmpegDecoder};
        let Ok(mut decoder) = FfmpegDecoder::new(Codec::H265) else {
            assert!(std::env::var("PERISCOPE_EXPECT_HW").is_err(), "expected a hardware decoder");
            eprintln!("skipped: no hardware decoder");
            return;
        };
        // SAFETY: the system's EGL.
        let egl = unsafe { libloading::Library::new("libEGL.so.1") }.expect("EGL");
        // SAFETY: as context says.
        if unsafe { context(&egl) }.is_none() {
            assert!(std::env::var("PERISCOPE_EXPECT_HW").is_err(), "no surfaceless EGL context");
            eprintln!("skipped: no surfaceless EGL");
            return;
        }
        let stream = std::fs::read(concat!(env!("CARGO_MANIFEST_DIR"), "/../periscope-rdp/tests/fixtures/stream_360p.h265")).unwrap();
        let mut starts = Vec::new();
        for i in 0..stream.len() - 4 {
            if stream[i..i + 4] == [0, 0, 0, 1] && ((stream[i + 4] >> 1) & 0x3f) == 35 {
                starts.push(i);
            }
        }
        starts.push(stream.len());
        let mut card = CardTexture::new().expect("ready in an EGL context");
        let mut shown = 0;
        for (n, unit) in starts.windows(2).map(|w| &stream[w[0]..w[1]]).enumerate() {
            let Some(picture) = decoder.decode_on_card(unit, n as i64).unwrap() else { continue };
            let want = picture.pixels().unwrap();
            card.show(Box::new(picture)).unwrap();
            let (texture, w, h) = card.texture();
            assert_eq!((w, h), (640, 360));
            // SAFETY: the current context, our texture.
            let got = unsafe { read_back(&egl, texture, w, h) };
            let off = got.iter().zip(&want).filter(|(a, b)| a != b).count();
            assert_eq!(off, 0, "picture {n}: {off} bytes aren't the picture");
            shown += 1;
        }
        assert!(shown >= 55, "only {shown} pictures shown");
    }
}
