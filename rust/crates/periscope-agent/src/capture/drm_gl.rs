//! A display framebuffer read through the graphics card's own OpenGL, for a
//! card with no VA-API video processing: NVIDIA's own driver above all. Its
//! framebuffers are in a layout only it knows, so they can't be mapped and
//! read (drm_memory.rs): the driver is handed the buffer (EGL's DMA-BUF
//! import), draws it into a plain picture, and that is read back.
//!
//! EGL and GBM are loaded when they're needed, from the graphics driver the
//! desktop itself runs on, so the agent still starts where there are none.

use std::ffi::{CStr, CString, c_char, c_int, c_uint, c_void};
use std::os::fd::{AsRawFd, OwnedFd, RawFd};
use std::ptr;
use std::time::Instant;

use anyhow::{Context, Result, bail};

use super::Frame;
use super::drm::{Buffers, Card, fourcc};

type Ptr = *mut c_void;

/// Functions looked up by name, kept in a struct.
macro_rules! functions {
    ($set:ident { $($name:ident = $symbol:literal ($($arg:ty),*) $(-> $ret:ty)?;)* }) => {
        struct $set { $($name: unsafe extern "C" fn($($arg),*) $(-> $ret)?,)* }
        impl $set {
            /// SAFETY: [find] gives each name's function, or null.
            unsafe fn load(find: impl Fn(&CStr) -> Ptr) -> Result<Self> {
                Ok(Self { $($name: {
                    let p = find($symbol);
                    if p.is_null() {
                        bail!("the graphics driver has no {}", $symbol.to_string_lossy());
                    }
                    // SAFETY: the function of that name, as its header has it.
                    unsafe { std::mem::transmute::<Ptr, unsafe extern "C" fn($($arg),*) $(-> $ret)?>(p) }
                },)* })
            }
        }
    };
}

functions!(Gbm {
    create = c"gbm_create_device" (c_int) -> Ptr;
    destroy = c"gbm_device_destroy" (Ptr);
});

functions!(Egl {
    proc_address = c"eglGetProcAddress" (*const c_char) -> Ptr;
    error = c"eglGetError" () -> c_int;
    initialize = c"eglInitialize" (Ptr, *mut c_int, *mut c_int) -> c_uint;
    terminate = c"eglTerminate" (Ptr) -> c_uint;
    query_string = c"eglQueryString" (Ptr, c_int) -> *const c_char;
    bind_api = c"eglBindAPI" (c_uint) -> c_uint;
    choose_config = c"eglChooseConfig" (Ptr, *const c_int, *mut Ptr, c_int, *mut c_int) -> c_uint;
    create_context = c"eglCreateContext" (Ptr, Ptr, Ptr, *const c_int) -> Ptr;
    destroy_context = c"eglDestroyContext" (Ptr, Ptr) -> c_uint;
    make_current = c"eglMakeCurrent" (Ptr, Ptr, Ptr, Ptr) -> c_uint;
    release_thread = c"eglReleaseThread" () -> c_uint;
});

functions!(EglExt {
    platform_display = c"eglGetPlatformDisplayEXT" (c_uint, Ptr, *const c_int) -> Ptr;
    create_image = c"eglCreateImageKHR" (Ptr, Ptr, c_uint, Ptr, *const c_int) -> Ptr;
    destroy_image = c"eglDestroyImageKHR" (Ptr, Ptr) -> c_uint;
});

functions!(EglDevices {
    list = c"eglQueryDevicesEXT" (c_int, *mut Ptr, *mut c_int) -> c_uint;
    string = c"eglQueryDeviceStringEXT" (Ptr, c_int) -> *const c_char;
});

functions!(Layouts {
    of = c"eglQueryDmaBufModifiersEXT" (Ptr, c_int, c_int, *mut u64, *mut c_uint, *mut c_int) -> c_uint;
});

functions!(Gl {
    get_error = c"glGetError" () -> c_uint;
    get_string = c"glGetString" (c_uint) -> *const c_char;
    viewport = c"glViewport" (c_int, c_int, c_int, c_int);
    draw_arrays = c"glDrawArrays" (c_uint, c_int, c_int);
    pixel_storei = c"glPixelStorei" (c_uint, c_int);
    read_pixels = c"glReadPixels" (c_int, c_int, c_int, c_int, c_uint, c_uint, Ptr);
    gen_textures = c"glGenTextures" (c_int, *mut c_uint);
    delete_textures = c"glDeleteTextures" (c_int, *const c_uint);
    bind_texture = c"glBindTexture" (c_uint, c_uint);
    tex_parameteri = c"glTexParameteri" (c_uint, c_uint, c_int);
    image_target_texture = c"glEGLImageTargetTexture2DOES" (c_uint, Ptr);
    gen_framebuffers = c"glGenFramebuffers" (c_int, *mut c_uint);
    bind_framebuffer = c"glBindFramebuffer" (c_uint, c_uint);
    framebuffer_renderbuffer = c"glFramebufferRenderbuffer" (c_uint, c_uint, c_uint, c_uint);
    check_framebuffer = c"glCheckFramebufferStatus" (c_uint) -> c_uint;
    gen_renderbuffers = c"glGenRenderbuffers" (c_int, *mut c_uint);
    bind_renderbuffer = c"glBindRenderbuffer" (c_uint, c_uint);
    renderbuffer_storage = c"glRenderbufferStorage" (c_uint, c_uint, c_int, c_int);
    create_shader = c"glCreateShader" (c_uint) -> c_uint;
    shader_source = c"glShaderSource" (c_uint, c_int, *const *const c_char, *const c_int);
    compile_shader = c"glCompileShader" (c_uint);
    delete_shader = c"glDeleteShader" (c_uint);
    create_program = c"glCreateProgram" () -> c_uint;
    attach_shader = c"glAttachShader" (c_uint, c_uint);
    link_program = c"glLinkProgram" (c_uint);
    get_programiv = c"glGetProgramiv" (c_uint, c_uint, *mut c_int);
    delete_program = c"glDeleteProgram" (c_uint);
    use_program = c"glUseProgram" (c_uint);
});

const EGL_NONE: c_int = 0x3038;
const EGL_EXTENSIONS: c_int = 0x3055;
const EGL_WIDTH: c_int = 0x3057;
const EGL_HEIGHT: c_int = 0x3056;
const EGL_SURFACE_TYPE: c_int = 0x3033;
const EGL_RENDERABLE_TYPE: c_int = 0x3040;
const EGL_OPENGL_ES3_BIT: c_int = 0x40;
const EGL_OPENGL_ES_API: c_uint = 0x30A0;
const EGL_CONTEXT_MAJOR_VERSION: c_int = 0x3098;
const EGL_PLATFORM_GBM: c_uint = 0x31D7;
const EGL_PLATFORM_DEVICE: c_uint = 0x313F;
const EGL_DRM_DEVICE_FILE: c_int = 0x3233;
const EGL_LINUX_DMA_BUF: c_uint = 0x3270;
const EGL_LINUX_DRM_FOURCC: c_int = 0x3271;
/// Each plane's descriptor, offset, pitch, and its modifier's two halves.
const PLANES: [[c_int; 5]; 4] = [
    [0x3272, 0x3273, 0x3274, 0x3443, 0x3444],
    [0x3275, 0x3276, 0x3277, 0x3445, 0x3446],
    [0x3278, 0x3279, 0x327A, 0x3447, 0x3448],
    [0x3440, 0x3441, 0x3442, 0x3449, 0x344A],
];

const GL_VENDOR: c_uint = 0x1F00;
const GL_RENDERER: c_uint = 0x1F01;
const GL_VERSION: c_uint = 0x1F02;
const GL_TEXTURE_2D: c_uint = 0x0DE1;
const GL_TEXTURE_EXTERNAL: c_uint = 0x8D65;
const GL_FRAMEBUFFER: c_uint = 0x8D40;
const GL_RENDERBUFFER: c_uint = 0x8D41;
const GL_RGBA8: c_uint = 0x8058;
const GL_RGBA: c_uint = 0x1908;
const GL_UNSIGNED_BYTE: c_uint = 0x1401;
const GL_NEAREST: c_int = 0x2600;
const GL_CLAMP_TO_EDGE: c_int = 0x812F;

/// The card's drivers whose framebuffers are read this way. Not a virtual
/// machine's (drm_memory.rs), and not vmwgfx, whose pixels are on the host.
const CARDS: &[&str] = &["nvidia-drm", "nouveau", "amdgpu", "radeon", "i915", "xe"];

/// Whether [driver]'s framebuffers are read through its OpenGL.
pub(super) fn takes(driver: &str) -> bool {
    CARDS.contains(&driver) || forced()
}

/// PERISCOPE_SCREEN_READ=opengl reads every screen this way, VA-API or not:
/// for trying it on a computer that wouldn't need it.
pub(super) fn forced() -> bool {
    std::env::var("PERISCOPE_SCREEN_READ").is_ok_and(|v| v.eq_ignore_ascii_case("opengl"))
}

/// The card's OpenGL, reading framebuffers. For one thread.
pub(super) struct Drawer {
    egl: Egl,
    ext: EglExt,
    gl: Gl,
    display: Ptr,
    context: Ptr,
    /// What [display] was made from; None when from EGL's list of devices,
    /// whose displays are one per card and stay.
    gbm: Option<(Gbm, Ptr, OwnedFd)>,
    /// Draws a texture, by its target.
    plain: c_uint,
    external: Option<c_uint>,
    /// What's drawn into, and its size.
    renderbuffer: c_uint,
    size: (u32, u32),
    /// The driver, in its own words.
    pub(super) name: String,
}

fn library(name: &CStr) -> Result<Ptr> {
    // SAFETY: loading a system library; kept for the run.
    let lib = unsafe { libc::dlopen(name.as_ptr(), libc::RTLD_NOW | libc::RTLD_LOCAL) };
    if lib.is_null() {
        bail!("{} isn't installed", name.to_string_lossy());
    }
    Ok(lib)
}

fn text(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    // SAFETY: a string of the driver's, or null (above).
    unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
}

/// The render node of the display device [card] is.
fn render_node(card: RawFd) -> Result<String> {
    // SAFETY: plain query into our own struct.
    let mut st: libc::stat = unsafe { std::mem::zeroed() };
    if unsafe { libc::fstat(card, &mut st) } != 0 {
        return Err(std::io::Error::last_os_error()).context("can't look at the display device");
    }
    let dir = format!("/sys/dev/char/{}:{}/device/drm", libc::major(st.st_rdev), libc::minor(st.st_rdev));
    std::fs::read_dir(&dir)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .find(|n| n.starts_with("renderD"))
        .map(|n| format!("/dev/dri/{n}"))
        .context("the display device has no render node")
}

/// What EGL is told of a framebuffer to import it.
fn attributes(b: &Buffers) -> Vec<c_int> {
    let mut a = vec![EGL_WIDTH, b.width as c_int, EGL_HEIGHT, b.height as c_int, EGL_LINUX_DRM_FOURCC, b.format as c_int];
    for ((fd, offset, pitch), names) in b.planes.iter().zip(PLANES) {
        a.extend([names[0], fd.as_raw_fd(), names[1], *offset as c_int, names[2], *pitch as c_int]);
        // Said only when the driver said it: without, it goes by what it
        // keeps with the buffer.
        if let Some(m) = b.modifier {
            a.extend([names[3], m as u32 as c_int, names[4], (m >> 32) as u32 as c_int]);
        }
    }
    a.push(EGL_NONE);
    a
}

impl Drawer {
    /// The OpenGL of the card [card] is.
    pub(super) fn new(card: &Card) -> Result<Self> {
        let egl_lib = library(c"libEGL.so.1")?;
        // The way every Wayland desktop opens its card, then EGL's own list.
        let through_gbm = Self::through_gbm(card, egl_lib);
        match through_gbm {
            Ok(d) => Ok(d),
            Err(first) => Self::through_devices(card, egl_lib).map_err(|second| anyhow::anyhow!("{first:#}; {second:#}")),
        }
    }

    /// SAFETY: [lib] is libEGL.
    unsafe fn functions(lib: Ptr) -> Result<(Egl, EglExt)> {
        unsafe {
            let egl = Egl::load(|n| libc::dlsym(lib, n.as_ptr()))?;
            let ext = EglExt::load(|n| (egl.proc_address)(n.as_ptr()))?;
            Ok((egl, ext))
        }
    }

    fn through_gbm(card: &Card, egl_lib: Ptr) -> Result<Self> {
        let node = render_node(card.fd().as_raw_fd())?;
        let file: OwnedFd = std::fs::OpenOptions::new().read(true).write(true).open(&node).with_context(|| format!("can't open {node}"))?.into();
        let gbm_lib = library(c"libgbm.so.1")?;
        // SAFETY: GBM's and EGL's functions, as their headers have them; the
        // device outlives the display (see Drop).
        unsafe {
            let gbm = Gbm::load(|n| libc::dlsym(gbm_lib, n.as_ptr()))?;
            let (egl, ext) = Self::functions(egl_lib)?;
            let device = (gbm.create)(file.as_raw_fd());
            if device.is_null() {
                bail!("GBM can't use {node}");
            }
            let display = (ext.platform_display)(EGL_PLATFORM_GBM, device, ptr::null());
            Self::on(egl, ext, display, Some((gbm, device, file))).with_context(|| format!("OpenGL on {node}"))
        }
    }

    fn through_devices(card: &Card, egl_lib: Ptr) -> Result<Self> {
        // SAFETY: EGL's functions, as their headers have them.
        unsafe {
            let (egl, ext) = Self::functions(egl_lib)?;
            let devices = EglDevices::load(|n| (egl.proc_address)(n.as_ptr()))?;
            let (mut list, mut n) = ([ptr::null_mut(); 16], 0);
            if (devices.list)(list.len() as c_int, list.as_mut_ptr(), &mut n) == 0 {
                bail!("EGL lists no graphics cards");
            }
            let Some(device) = list[..n.clamp(0, 16) as usize].iter().copied().find(|d| text((devices.string)(*d, EGL_DRM_DEVICE_FILE)) == card.path) else {
                bail!("EGL doesn't list {}", card.path);
            };
            let display = (ext.platform_display)(EGL_PLATFORM_DEVICE, device, ptr::null());
            Self::on(egl, ext, display, None).with_context(|| format!("OpenGL on {}, from EGL's list", card.path))
        }
    }

    /// SAFETY: [display] is EGL's, or null.
    unsafe fn on(egl: Egl, ext: EglExt, display: Ptr, gbm: Option<(Gbm, Ptr, OwnedFd)>) -> Result<Self> {
        unsafe {
            // Made whole at once, so that whatever fails is undone by Drop.
            let gl = Gl::load(|n| (egl.proc_address)(n.as_ptr()))?;
            let mut d = Self {
                egl,
                ext,
                gl,
                display,
                context: ptr::null_mut(),
                gbm,
                plain: 0,
                external: None,
                renderbuffer: 0,
                size: (0, 0),
                name: String::new(),
            };
            if display.is_null() || (d.egl.initialize)(display, ptr::null_mut(), ptr::null_mut()) == 0 {
                bail!("it won't start (EGL {:#x})", (d.egl.error)());
            }
            let has = format!(" {} ", text((d.egl.query_string)(display, EGL_EXTENSIONS)));
            for needed in ["EGL_EXT_image_dma_buf_import", "EGL_KHR_surfaceless_context"] {
                if !has.contains(&format!(" {needed} ")) {
                    bail!("it has no {needed}");
                }
            }
            (d.egl.bind_api)(EGL_OPENGL_ES_API);
            let wanted = [EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE];
            d.context = (d.egl.create_context)(display, ptr::null_mut(), ptr::null_mut(), wanted.as_ptr());
            if d.context.is_null() {
                // A driver that wants one of its configurations named.
                let (mut config, mut n) = (ptr::null_mut(), 0);
                let like = [EGL_SURFACE_TYPE, 0, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_NONE];
                if (d.egl.choose_config)(display, like.as_ptr(), &mut config, 1, &mut n) != 0 && n > 0 {
                    d.context = (d.egl.create_context)(display, config, ptr::null_mut(), wanted.as_ptr());
                }
            }
            if d.context.is_null() {
                bail!("no OpenGL ES 3 (EGL {:#x})", (d.egl.error)());
            }
            d.current()?;
            d.name = format!("{}, {}, {}", text((d.gl.get_string)(GL_VENDOR)), text((d.gl.get_string)(GL_RENDERER)), text((d.gl.get_string)(GL_VERSION)));
            d.plain = d.program("", "sampler2D")?;
            d.external = d.program("#extension GL_OES_EGL_image_external_essl3 : require\n", "samplerExternalOES").ok();
            let mut fb = 0;
            (d.gl.gen_framebuffers)(1, &mut fb);
            (d.gl.bind_framebuffer)(GL_FRAMEBUFFER, fb);
            (d.gl.gen_renderbuffers)(1, &mut d.renderbuffer);
            (d.gl.pixel_storei)(0x0D05, 1);
            Ok(d)
        }
    }

    fn current(&self) -> Result<()> {
        // SAFETY: our own display and context, drawing to no window.
        if unsafe { (self.egl.make_current)(self.display, ptr::null_mut(), ptr::null_mut(), self.context) } == 0 {
            bail!("OpenGL can't be used (EGL {:#x})", unsafe { (self.egl.error)() });
        }
        Ok(())
    }

    /// Draws a [sampler]'s picture over all there is, as BGRx: a texture's
    /// first row is the buffer's, and goes to the first one read back.
    ///
    /// SAFETY: the context is current.
    unsafe fn program(&self, first: &str, sampler: &str) -> Result<c_uint> {
        let vertex = "#version 300 es\nout vec2 at;\nvoid main() {\n\
            vec2 p = vec2(float((gl_VertexID & 1) << 2), float((gl_VertexID & 2) << 1));\n\
            at = p * 0.5;\ngl_Position = vec4(p - 1.0, 0.0, 1.0);\n}\n"
            .to_owned();
        let fragment = format!(
            "#version 300 es\n{first}precision highp float;\nprecision highp {sampler};\nuniform {sampler} screen;\nin vec2 at;\nout vec4 color;\n\
             void main() {{ color = vec4(texture(screen, at).bgr, 1.0); }}\n"
        );
        let gl = &self.gl;
        unsafe {
            let program = (gl.create_program)();
            for (kind, source) in [(0x8B31, vertex), (0x8B30, fragment)] {
                let source = CString::new(source)?;
                let shader = (gl.create_shader)(kind);
                (gl.shader_source)(shader, 1, &source.as_ptr(), ptr::null());
                (gl.compile_shader)(shader);
                (gl.attach_shader)(program, shader);
                (gl.delete_shader)(shader);
            }
            (gl.link_program)(program);
            let mut linked = 0;
            (gl.get_programiv)(program, 0x8B82, &mut linked);
            if linked == 0 {
                (gl.delete_program)(program);
                self.errors();
                bail!("the graphics driver won't draw a {sampler}");
            }
            Ok(program)
        }
    }

    /// The first OpenGL error since last asked, and none left waiting.
    fn errors(&self) -> Option<c_uint> {
        // SAFETY: the context is current. Bounded: a lost context answers
        // with an error forever.
        let mut all = (0..16).map(|_| unsafe { (self.gl.get_error)() }).take_while(|e| *e != 0);
        let first = all.next();
        all.for_each(drop);
        first
    }

    /// The framebuffer [b] as it is now. Imported each time: what a driver
    /// shows of a buffer kept from before, once it's drawn into again, is its
    /// own business.
    pub(super) fn read(&mut self, b: &Buffers, captured: Instant) -> Result<Frame> {
        self.current()?;
        let (width, height) = (b.width, b.height);
        let new = self.size != (width, height);
        let mut data = vec![0u8; width as usize * height as usize * 4];
        // SAFETY: the context is current; [data] is the size read into it.
        unsafe {
            if new {
                let gl = &self.gl;
                (gl.bind_renderbuffer)(GL_RENDERBUFFER, self.renderbuffer);
                (gl.renderbuffer_storage)(GL_RENDERBUFFER, GL_RGBA8, width as c_int, height as c_int);
                (gl.framebuffer_renderbuffer)(GL_FRAMEBUFFER, 0x8CE0, GL_RENDERBUFFER, self.renderbuffer);
                if (gl.check_framebuffer)(GL_FRAMEBUFFER) != 0x8CD5 {
                    self.errors();
                    bail!("the graphics card can't draw a {width}x{height} picture");
                }
                self.size = (width, height);
            }
            let (image, texture, target) = self.import(b)?;
            let gl = &self.gl;
            (gl.viewport)(0, 0, width as c_int, height as c_int);
            (gl.use_program)(if target == GL_TEXTURE_2D { self.plain } else { self.external.unwrap_or(self.plain) });
            (gl.draw_arrays)(4, 0, 3);
            (gl.read_pixels)(0, 0, width as c_int, height as c_int, GL_RGBA, GL_UNSIGNED_BYTE, data.as_mut_ptr() as Ptr);
            (gl.delete_textures)(1, &texture);
            (self.ext.destroy_image)(self.display, image);
        }
        if let Some(e) = self.errors() {
            bail!("the graphics card couldn't read the screen (OpenGL {e:#x})");
        }
        if new {
            let ms = captured.elapsed().as_secs_f64() * 1e3;
            logln!("read the screen: {width}x{height} {} modifier {}, {ms:.1} ms the first time", fourcc(b.format), layout_text(b.modifier));
        }
        Ok(Frame { data, width, height, stride: (width * 4) as i32, captured, gpu: None })
    }

    /// [b] as an image and a texture of it, bound, with the texture's kind:
    /// the caller's to delete.
    ///
    /// SAFETY: the context is current.
    unsafe fn import(&self, b: &Buffers) -> Result<(Ptr, c_uint, c_uint)> {
        let asked = attributes(b);
        // SAFETY: the attributes end with EGL_NONE and name open descriptors.
        unsafe {
            let image = (self.ext.create_image)(self.display, ptr::null_mut(), EGL_LINUX_DMA_BUF, ptr::null_mut(), asked.as_ptr());
            if image.is_null() {
                bail!("the graphics driver won't take the screen's buffer ({} modifier {}, EGL {:#x})", fourcc(b.format), layout_text(b.modifier), (self.egl.error)());
            }
            self.errors();
            let gl = &self.gl;
            for target in [GL_TEXTURE_2D, GL_TEXTURE_EXTERNAL] {
                if target == GL_TEXTURE_EXTERNAL && self.external.is_none() {
                    continue;
                }
                let mut texture = 0;
                (gl.gen_textures)(1, &mut texture);
                (gl.bind_texture)(target, texture);
                (gl.image_target_texture)(target, image);
                for (what, how) in [(0x2801, GL_NEAREST), (0x2800, GL_NEAREST), (0x2802, GL_CLAMP_TO_EDGE), (0x2803, GL_CLAMP_TO_EDGE)] {
                    (gl.tex_parameteri)(target, what, how);
                }
                if self.errors().is_none() {
                    return Ok((image, texture, target));
                }
                (gl.delete_textures)(1, &texture);
            }
            (self.ext.destroy_image)(self.display, image);
            bail!("the graphics driver won't draw from the screen's buffer ({} modifier {})", fourcc(b.format), layout_text(b.modifier))
        }
    }

    /// The layouts the driver takes for [format]; None where it can't say
    /// (for `drm-info`).
    pub(super) fn layouts(&self, format: u32) -> Option<Vec<u64>> {
        // SAFETY: EGL's function, given room for as many as it's told.
        unsafe {
            let ask = Layouts::load(|n| (self.egl.proc_address)(n.as_ptr())).ok()?;
            let (mut list, mut outside, mut n) = ([0u64; 256], [0; 256], 0);
            if (ask.of)(self.display, format as c_int, 256, list.as_mut_ptr(), outside.as_mut_ptr(), &mut n) == 0 {
                return None;
            }
            Some(list[..n.clamp(0, 256) as usize].to_vec())
        }
    }
}

/// A framebuffer's modifier, in the log.
pub(super) fn layout_text(modifier: Option<u64>) -> String {
    modifier.map_or("not said".to_owned(), |m| format!("{m:#x}"))
}

impl Drop for Drawer {
    fn drop(&mut self) {
        // SAFETY: our own context, display and device, let go of in the
        // order they were made from each other. The rest goes with the context.
        unsafe {
            if !self.context.is_null() {
                (self.egl.make_current)(self.display, ptr::null_mut(), ptr::null_mut(), ptr::null_mut());
                (self.egl.destroy_context)(self.display, self.context);
            }
            if let Some((gbm, device, _file)) = &self.gbm {
                if !self.display.is_null() {
                    (self.egl.terminate)(self.display);
                }
                (gbm.destroy)(*device);
            }
            (self.egl.release_thread)();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_graphics_cards_own_drivers_are_drawn_from() {
        assert!(takes("nvidia-drm") && takes("nouveau") && takes("amdgpu"));
        // Rows of pixels in a virtual machine, and pixels kept on the host.
        assert!(!takes("virtio_gpu") && !takes("bochs-drm") && !takes("vmwgfx") && !takes(""));
    }

    #[test]
    fn a_layout_is_told_only_when_the_driver_said_it() {
        let null = || OwnedFd::from(std::fs::File::open("/dev/null").unwrap());
        let mut b = Buffers { width: 4, height: 2, format: 7, modifier: None, planes: vec![(null(), 0, 16), (null(), 64, 8)] };
        let a = attributes(&b);
        assert_eq!(a.len(), 6 + 2 * 6 + 1);
        assert!(!a.contains(&0x3443));
        b.modifier = Some(0x0300_0000_0060_6014);
        let a = attributes(&b);
        assert_eq!(a.len(), 6 + 2 * 10 + 1);
        for (low, high) in [(0x3443, 0x3444), (0x3445, 0x3446)] {
            let i = a.iter().position(|v| *v == low).unwrap();
            assert_eq!(a[i..i + 4], [low, 0x0060_6014, high, 0x0300_0000]);
        }
        assert_eq!(a.last(), Some(&EGL_NONE));
    }

    functions!(Bo {
        create = c"gbm_bo_create" (Ptr, u32, u32, u32, u32) -> Ptr;
        create_as = c"gbm_bo_create_with_modifiers2" (Ptr, u32, u32, u32, *const u64, c_uint, u32) -> Ptr;
        map = c"gbm_bo_map" (Ptr, u32, u32, u32, u32, u32, *mut u32, *mut Ptr) -> Ptr;
        unmap = c"gbm_bo_unmap" (Ptr, Ptr);
        fd = c"gbm_bo_get_fd" (Ptr) -> c_int;
        planes = c"gbm_bo_get_plane_count" (Ptr) -> c_int;
        pitch = c"gbm_bo_get_stride_for_plane" (Ptr, c_int) -> u32;
        offset = c"gbm_bo_get_offset" (Ptr, c_int) -> u32;
        modifier = c"gbm_bo_get_modifier" (Ptr) -> u64;
        destroy = c"gbm_bo_destroy" (Ptr);
    });

    /// On a computer with a graphics card: a picture in the card's own
    /// layout, made as a desktop makes its screens, comes out as it went in.
    #[test]
    fn a_cards_own_layout_comes_out_as_it_went_in() {
        use std::os::fd::FromRawFd as _;
        let path = "/dev/dri/renderD128";
        let Ok(file) = std::fs::OpenOptions::new().read(true).write(true).open(path) else { return };
        let card = Card::opened(path, file.into());
        let (Ok(mut drawer), Ok(lib)) = (Drawer::new(&card), library(c"libgbm.so.1")) else { return };
        println!("{}", drawer.name);
        // Each layout the driver has, and the one it picks unasked.
        let mut each = Vec::new();
        for (name, w, h) in [(b"XR24", 1283u32, 717u32), (b"XB24", 640, 480), (b"XR30", 1280, 720)] {
            each.push((name, w, h, None));
            each.extend(drawer.layouts(u32::from_le_bytes(*name)).unwrap_or_default().into_iter().map(|l| (name, w, h, Some(l))));
        }
        each.push((b"XR24", 3840, 2160, None));
        for (name, w, h, layout) in each {
            let format = u32::from_le_bytes(*name);
            // SAFETY: GBM's functions, on the drawer's own device.
            unsafe {
                let bo = Bo::load(|n| libc::dlsym(lib, n.as_ptr())).unwrap();
                let device = drawer.gbm.as_ref().unwrap().1;
                // For the screen, and to be drawn to.
                let buffer = match layout {
                    None => (bo.create)(device, w, h, format, 1 | 4),
                    Some(l) => (bo.create_as)(device, w, h, format, &l, 1, 4),
                };
                if buffer.is_null() {
                    println!("{} {w}x{h}, modifier {}: the driver won't make one", fourcc(format), layout_text(layout));
                    continue;
                }
                let want = |x: u32, y: u32, shift: u32| ((x * 7 + shift) as u8, (y * 5) as u8, (x ^ y) as u8);
                let mut took = std::time::Duration::ZERO;
                for shift in 0..3 {
                    let (mut stride, mut held) = (0, ptr::null_mut());
                    let at = (bo.map)(buffer, 0, 0, w, h, 2, &mut stride, &mut held) as *mut u8;
                    assert!(!at.is_null());
                    for y in 0..h {
                        let row = std::slice::from_raw_parts_mut(at.add((y * stride) as usize), (w * 4) as usize);
                        for (x, px) in row.chunks_exact_mut(4).enumerate() {
                            let (r, g, b) = want(x as u32, y, shift);
                            px.copy_from_slice(&match name {
                                b"XB24" => [r, g, b, 0],
                                b"XR30" => {
                                    let ten = |v: u8| u32::from(v) << 2 | u32::from(v) >> 6;
                                    (ten(r) << 20 | ten(g) << 10 | ten(b)).to_le_bytes()
                                }
                                _ => [b, g, r, 0],
                            });
                        }
                    }
                    (bo.unmap)(buffer, held);
                    let modifier = (bo.modifier)(buffer);
                    let planes = (0..(bo.planes)(buffer))
                        .map(|p| (OwnedFd::from_raw_fd((bo.fd)(buffer)), (bo.offset)(buffer, p), (bo.pitch)(buffer, p)))
                        .collect();
                    let modifier = (modifier != 0x00ff_ffff_ffff_ffff).then_some(modifier);
                    let b = Buffers { width: w, height: h, format, modifier, planes };
                    let started = Instant::now();
                    let frame = drawer.read(&b, started).unwrap();
                    took = started.elapsed();
                    if shift == 0 {
                        println!("{} {w}x{h}, modifier {}, {} planes", fourcc(format), layout_text(modifier), b.planes.len());
                    }
                    for y in 0..h {
                        for x in 0..w {
                            let i = ((y * w + x) * 4) as usize;
                            let (r, g, b) = want(x, y, shift);
                            assert_eq!(frame.data[i..i + 4], [b, g, r, 255], "{x},{y} of {w}x{h}");
                        }
                    }
                }
                println!("  read in {:.1} ms", took.as_secs_f64() * 1e3);
                (bo.destroy)(buffer);
            }
        }
    }
}
