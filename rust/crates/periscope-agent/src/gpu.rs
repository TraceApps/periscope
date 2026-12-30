//! The GPU path: a screen's frames stay in GPU memory from the compositor
//! to the encoder. The compositor hands over each frame as a DMA-BUF, which
//! is imported as a VAAPI surface; the GPU's video processor converts it to
//! the encoder's NV12 (and scales it, or places it beside other monitors);
//! the encoder takes that surface as it is. Nothing is copied through the
//! CPU, which is what lets KDE deliver 60 frames a second (its copy into
//! shared memory tops out near 50) and takes the colour conversion off the
//! processor.

use std::ffi::CString;
use std::ptr;
use std::sync::{Arc, OnceLock};

use anyhow::{Result, bail};
use ffmpeg_next::ffi::*;

use crate::va;

/// The GPU, shared by capture and the encoder: surfaces are only valid on
/// the display they were made on.
pub struct Gpu {
    /// FFmpeg's VAAPI device, for the encoder and surface pools.
    pub device: *mut AVBufferRef,
    display: va::VADisplay,
    /// The video processor's configuration.
    vpp_config: va::VAConfigID,
}

// libva displays are thread-safe; contexts are made per thread (see Vpp).
unsafe impl Send for Gpu {}
unsafe impl Sync for Gpu {}

static GPU: OnceLock<Option<Gpu>> = OnceLock::new();

/// The GPU, opened on first use; None where it can't do this path.
pub fn gpu() -> Option<&'static Gpu> {
    GPU.get_or_init(|| match Gpu::open() {
        Ok(g) => Some(g),
        Err(e) => {
            // Seen by whoever is installing it, on most virtual machines:
            // said so it doesn't read as a failed install.
            // The service reads a Wayland screen through this path, or
            // through memory with the drivers that allow it
            // (capture/drm_memory.rs).
            if crate::encode::nvidia() {
                logln!("No VA-API here ({e:#}): using NVIDIA's own driver.");
            } else if crate::hostd::system_mode() {
                logln!("No hardware video here ({e:#}). X11 desktops and most virtual machines still work, with more processor use. If a Wayland desktop shows no picture, install with Just Me instead of Whole Computer.");
            } else {
                logln!("No hardware video here ({e:#}). That's fine: video still works, with more processor use.");
            }
            None
        }
    })
    .as_ref()
}

/// Whether the VA-API driver that calls itself [vendor] is NVIDIA's add-on
/// (nvidia-vaapi-driver). From 0.0.18 it offers a video processor too, which
/// takes a screen's picture and then fails to convert it.
fn only_decodes(vendor: &str) -> bool {
    vendor.contains("NVDEC")
}

fn va_check(status: va::VAStatus, what: &str) -> Result<()> {
    if status as u32 != va::VA_STATUS_SUCCESS {
        let msg = unsafe { std::ffi::CStr::from_ptr(va::vaErrorStr(status)) };
        bail!("{what}: {}", msg.to_string_lossy());
    }
    Ok(())
}

impl Gpu {
    fn open() -> Result<Self> {
        unsafe {
            let mut device = ptr::null_mut();
            let node = CString::new("/dev/dri/renderD128")?;
            // FFmpeg's own line about it looks like an error; ours says it.
            let level = av_log_get_level();
            av_log_set_level(AV_LOG_QUIET);
            let opened = av_hwdevice_ctx_create(
                &mut device,
                AVHWDeviceType::AV_HWDEVICE_TYPE_VAAPI,
                node.as_ptr(),
                ptr::null_mut(),
                0,
            );
            av_log_set_level(level);
            if opened < 0 {
                bail!("no VA-API on /dev/dri/renderD128");
            }
            let hw = (*device).data as *mut AVHWDeviceContext;
            let va_ctx = (*hw).hwctx as *mut AVVAAPIDeviceContext;
            let display = (*va_ctx).display as va::VADisplay;
            let vendor = va::vaQueryVendorString(display);
            if !vendor.is_null() && only_decodes(&std::ffi::CStr::from_ptr(vendor).to_string_lossy()) {
                av_buffer_unref(&mut device);
                bail!("the VA-API add-on for NVIDIA's driver only decodes");
            }
            let mut vpp_config = 0;
            va_check(
                va::vaCreateConfig(
                    display,
                    va::VAProfile_VAProfileNone,
                    va::VAEntrypoint_VAEntrypointVideoProc,
                    ptr::null_mut(),
                    0,
                    &mut vpp_config,
                ),
                "no video processor",
            )?;
            Ok(Self {
                device,
                display,
                vpp_config,
            })
        }
    }

    /// Imports a compositor's BGRx frame (a DMA-BUF) as a surface. The
    /// caller destroys it with [release].
    pub fn import_bgrx(
        &self,
        fd: i32,
        width: u32,
        height: u32,
        stride: u32,
        offset: u32,
        modifier: u64,
    ) -> Result<va::VASurfaceID> {
        self.import_rgb(fd, width, height, stride, offset, modifier, false)
    }

    /// As [import_bgrx], for the 8-bit and 10-bit RGB formats a kernel
    /// framebuffer can be, named by their DRM fourcc ("XR24", "AB24", "AR30").
    /// None for a format the video processor can't be given.
    #[allow(clippy::too_many_arguments)]
    pub fn import_drm(
        &self,
        fd: i32,
        width: u32,
        height: u32,
        stride: u32,
        offset: u32,
        modifier: u64,
        drm_format: u32,
    ) -> Result<va::VASurfaceID> {
        let (fourcc, rt_format) = va_format(drm_format)
            .ok_or_else(|| anyhow::anyhow!("the screen is {} here, which isn't taken yet", fourcc_text(drm_format)))?;
        unsafe {
            let mut desc = va::VADRMPRIMESurfaceDescriptor {
                fourcc,
                width,
                height,
                num_objects: 1,
                num_layers: 1,
                ..Default::default()
            };
            desc.objects[0].fd = fd;
            desc.objects[0].size = offset + stride * height;
            desc.objects[0].drm_format_modifier = modifier;
            desc.layers[0].drm_format = drm_format;
            desc.layers[0].num_planes = 1;
            desc.layers[0].object_index[0] = 0;
            desc.layers[0].offset[0] = offset;
            desc.layers[0].pitch[0] = stride;

            let mut attribs = [va::VASurfaceAttrib::default(), va::VASurfaceAttrib::default()];
            attribs[0].type_ = va::VASurfaceAttribType_VASurfaceAttribMemoryType;
            attribs[0].flags = va::VA_SURFACE_ATTRIB_SETTABLE;
            attribs[0].value.type_ = va::VAGenericValueType_VAGenericValueTypeInteger;
            attribs[0].value.value.i = va::VA_SURFACE_ATTRIB_MEM_TYPE_DRM_PRIME_2 as i32;
            attribs[1].type_ = va::VASurfaceAttribType_VASurfaceAttribExternalBufferDescriptor;
            attribs[1].flags = va::VA_SURFACE_ATTRIB_SETTABLE;
            attribs[1].value.type_ = va::VAGenericValueType_VAGenericValueTypePointer;
            attribs[1].value.value.p = &mut desc as *mut _ as *mut std::ffi::c_void;

            let mut surface = 0;
            va_check(
                va::vaCreateSurfaces(self.display, rt_format, width, height, &mut surface, 1, attribs.as_mut_ptr(), 2),
                "couldn't import the screen's buffer",
            )?;
            Ok(surface)
        }
    }

    /// As [import_bgrx], for a buffer with an alpha byte when [alpha].
    #[allow(clippy::too_many_arguments)]
    pub fn import_rgb(
        &self,
        fd: i32,
        width: u32,
        height: u32,
        stride: u32,
        offset: u32,
        modifier: u64,
        alpha: bool,
    ) -> Result<va::VASurfaceID> {
        let format = u32::from_le_bytes(if alpha { *b"AR24" } else { *b"XR24" });
        self.import_drm(fd, width, height, stride, offset, modifier, format)
    }

    pub fn release(&self, surface: va::VASurfaceID) {
        let mut s = surface;
        unsafe {
            va::vaDestroySurfaces(self.display, &mut s, 1);
        }
    }

    /// The graphics card's name, from its VAAPI driver: "AMD Radeon RX 5700
    /// XT" out of "Mesa Gallium driver 25.2 for AMD Radeon RX 5700 XT (...)".
    pub fn name(&self) -> Option<String> {
        // SAFETY: a string the driver owns, valid while the display is.
        let vendor = unsafe { va::vaQueryVendorString(self.display) };
        if vendor.is_null() {
            return None;
        }
        let vendor = unsafe { std::ffi::CStr::from_ptr(vendor) }.to_string_lossy().into_owned();
        let name = match vendor.split_once(" for ") {
            Some((_, rest)) => rest.split(" (").next().unwrap_or(rest),
            None => vendor.as_str(),
        };
        Some(name.trim().to_owned()).filter(|n| !n.is_empty())
    }

    /// Waits for the GPU to finish with [surface].
    pub fn sync(&self, surface: va::VASurfaceID) -> Result<()> {
        unsafe { va_check(va::vaSyncSurface(self.display, surface), "GPU sync") }
    }
}

/// The video processor's fourcc and surface format for a DRM format, where it
/// takes it: 8-bit RGB (either byte order, with or without alpha) and 10-bit.
fn va_format(drm: u32) -> Option<(u32, u32)> {
    let name = drm.to_le_bytes();
    Some(match &name {
        b"XR24" => (va::VA_FOURCC_BGRX, va::VA_RT_FORMAT_RGB32),
        b"AR24" => (va::VA_FOURCC_BGRA, va::VA_RT_FORMAT_RGB32),
        b"XB24" => (va::VA_FOURCC_RGBX, va::VA_RT_FORMAT_RGB32),
        b"AB24" => (va::VA_FOURCC_RGBA, va::VA_RT_FORMAT_RGB32),
        b"XR30" => (va::VA_FOURCC_X2R10G10B10, va::VA_RT_FORMAT_RGB32_10),
        b"AR30" => (va::VA_FOURCC_A2R10G10B10, va::VA_RT_FORMAT_RGB32_10),
        b"XB30" => (va::VA_FOURCC_X2B10G10R10, va::VA_RT_FORMAT_RGB32_10),
        b"AB30" => (va::VA_FOURCC_A2B10G10R10, va::VA_RT_FORMAT_RGB32_10),
        _ => return None,
    })
}

fn fourcc_text(f: u32) -> String {
    f.to_le_bytes().iter().map(|b| if b.is_ascii_graphic() { *b as char } else { '?' }).collect()
}

/// A place on a surface, in its pixels.
#[derive(Debug, Clone, Copy)]
pub struct Rect {
    pub x: u32,
    pub y: u32,
    pub w: u32,
    pub h: u32,
}

/// The video processor, for one thread: converts, scales and places.
pub struct Vpp {
    gpu: &'static Gpu,
    ctx: va::VAContextID,
}

impl Vpp {
    pub fn new(gpu: &'static Gpu) -> Result<Self> {
        let mut ctx = 0;
        unsafe {
            va_check(
                va::vaCreateContext(
                    gpu.display,
                    gpu.vpp_config,
                    3840,
                    2160,
                    va::VA_PROGRESSIVE as i32,
                    ptr::null_mut(),
                    0,
                    &mut ctx,
                ),
                "no video processor context",
            )?;
        }
        Ok(Self { gpu, ctx })
    }

    /// Draws [src] (all of it, [src_size]) into [dst] at [to], converting
    /// and scaling as needed.
    pub fn blit(
        &self,
        src: va::VASurfaceID,
        src_size: (u32, u32),
        dst: va::VASurfaceID,
        to: Rect,
    ) -> Result<()> {
        let from = va::VARectangle {
            x: 0,
            y: 0,
            width: src_size.0 as u16,
            height: src_size.1 as u16,
        };
        let out = va::VARectangle {
            x: to.x as i16,
            y: to.y as i16,
            width: to.w as u16,
            height: to.h as u16,
        };
        let param = va::VAProcPipelineParameterBuffer {
            surface: src,
            surface_region: &from,
            output_region: &out,
            output_background_color: 0xff00_0000,
            ..Default::default()
        };
        let display = self.gpu.display;
        unsafe {
            let mut buffer = 0;
            va_check(
                va::vaCreateBuffer(
                    display,
                    self.ctx,
                    va::VABufferType_VAProcPipelineParameterBufferType,
                    std::mem::size_of::<va::VAProcPipelineParameterBuffer>() as u32,
                    1,
                    &param as *const _ as *mut std::ffi::c_void,
                    &mut buffer,
                ),
                "video processor buffer",
            )?;
            let result = va_check(va::vaBeginPicture(display, self.ctx, dst), "begin")
                .and_then(|()| {
                    va_check(va::vaRenderPicture(display, self.ctx, &mut buffer, 1), "render")
                })
                .and_then(|()| va_check(va::vaEndPicture(display, self.ctx), "end"));
            va::vaDestroyBuffer(display, buffer);
            result
        }
    }
}

impl Drop for Vpp {
    fn drop(&mut self) {
        unsafe {
            va::vaDestroyContext(self.gpu.display, self.ctx);
        }
    }
}

/// A pool of NV12 surfaces of one size, from FFmpeg, so the encoder can
/// take them as its own.
pub struct Pool {
    frames: *mut AVBufferRef,
    pub width: u32,
    pub height: u32,
}

unsafe impl Send for Pool {}

impl Pool {
    pub fn new(gpu: &Gpu, width: u32, height: u32) -> Result<Self> {
        unsafe {
            let frames = av_hwframe_ctx_alloc(gpu.device);
            let ctx = (*frames).data as *mut AVHWFramesContext;
            (*ctx).format = AVPixelFormat::AV_PIX_FMT_VAAPI;
            (*ctx).sw_format = AVPixelFormat::AV_PIX_FMT_NV12;
            (*ctx).width = width as i32;
            (*ctx).height = height as i32;
            // Grown as needed: frames are held by the latest slot, a view's
            // monitors and the encoder at once.
            (*ctx).initial_pool_size = 0;
            if av_hwframe_ctx_init(frames) < 0 {
                let mut f = frames;
                av_buffer_unref(&mut f);
                bail!("no surface pool for {width}x{height}");
            }
            Ok(Self {
                frames,
                width,
                height,
            })
        }
    }

    pub fn get(&self) -> Result<GpuFrame> {
        unsafe {
            let frame = av_frame_alloc();
            if av_hwframe_get_buffer(self.frames, frame, 0) < 0 {
                let mut f = frame;
                av_frame_free(&mut f);
                bail!("out of surfaces");
            }
            Ok(GpuFrame(frame))
        }
    }
}

impl Drop for Pool {
    fn drop(&mut self) {
        unsafe {
            av_buffer_unref(&mut self.frames);
        }
    }
}

/// An NV12 surface from a [Pool]; back to the pool when dropped.
pub struct GpuFrame(*mut AVFrame);

unsafe impl Send for GpuFrame {}
unsafe impl Sync for GpuFrame {}

impl GpuFrame {
    pub fn surface(&self) -> va::VASurfaceID {
        unsafe { (*self.0).data[3] as usize as va::VASurfaceID }
    }

    /// The picture copied to memory as RGB24 (width, height): for a
    /// diagnostic picture, never for a session.
    pub fn to_rgb(&self) -> Result<(Vec<u8>, u32, u32)> {
        unsafe {
            let (w, h) = ((*self.0).width, (*self.0).height);
            let mut sw = av_frame_alloc();
            (*sw).format = AVPixelFormat::AV_PIX_FMT_NV12 as i32;
            (*sw).width = w;
            (*sw).height = h;
            if av_frame_get_buffer(sw, 32) < 0 || av_hwframe_transfer_data(sw, self.0, 0) < 0 {
                av_frame_free(&mut sw);
                bail!("couldn't copy the picture out of the GPU");
            }
            let ctx = sws_getContext(
                w,
                h,
                AVPixelFormat::AV_PIX_FMT_NV12,
                w,
                h,
                AVPixelFormat::AV_PIX_FMT_RGB24,
                2, // SWS_BILINEAR
                ptr::null_mut(),
                ptr::null_mut(),
                ptr::null(),
            );
            let mut rgb = vec![0u8; (w * h * 3) as usize];
            let dst = [rgb.as_mut_ptr(), ptr::null_mut(), ptr::null_mut(), ptr::null_mut()];
            let stride = [w * 3, 0, 0, 0];
            sws_scale(ctx, (*sw).data.as_ptr() as *const *const u8, (*sw).linesize.as_ptr(), 0, h, dst.as_ptr(), stride.as_ptr());
            sws_freeContext(ctx);
            av_frame_free(&mut sw);
            Ok((rgb, w as u32, h as u32))
        }
    }

    /// The picture copied out of the GPU into [canvas] (BGRA, rows [stride]
    /// bytes apart) at [at], scaled to [size]: for the software encoder,
    /// which can't read the GPU's surfaces.
    pub fn copy_bgra_into(&self, canvas: &mut [u8], stride: u32, at: (u32, u32), size: (u32, u32)) -> Result<()> {
        let (w, h) = size;
        let end = (u64::from(at.1) + u64::from(h).saturating_sub(1)) * u64::from(stride) + (u64::from(at.0) + u64::from(w)) * 4;
        if w == 0 || h == 0 || end > canvas.len() as u64 {
            bail!("the picture doesn't fit where it goes");
        }
        unsafe {
            let (fw, fh) = ((*self.0).width, (*self.0).height);
            let mut sw = av_frame_alloc();
            (*sw).format = AVPixelFormat::AV_PIX_FMT_NV12 as i32;
            (*sw).width = fw;
            (*sw).height = fh;
            if av_frame_get_buffer(sw, 32) < 0 || av_hwframe_transfer_data(sw, self.0, 0) < 0 {
                av_frame_free(&mut sw);
                bail!("couldn't copy the picture out of the GPU");
            }
            let ctx = sws_getContext(
                fw,
                fh,
                AVPixelFormat::AV_PIX_FMT_NV12,
                w as i32,
                h as i32,
                AVPixelFormat::AV_PIX_FMT_BGRA,
                2, // SWS_BILINEAR
                ptr::null_mut(),
                ptr::null_mut(),
                ptr::null(),
            );
            if ctx.is_null() {
                av_frame_free(&mut sw);
                bail!("couldn't convert the picture");
            }
            let dst = [canvas.as_mut_ptr().add((at.1 * stride + at.0 * 4) as usize), ptr::null_mut(), ptr::null_mut(), ptr::null_mut()];
            let strides = [stride as i32, 0, 0, 0];
            sws_scale(ctx, (*sw).data.as_ptr() as *const *const u8, (*sw).linesize.as_ptr(), 0, fh, dst.as_ptr(), strides.as_ptr());
            sws_freeContext(ctx);
            av_frame_free(&mut sw);
        }
        Ok(())
    }

    /// A surface from [pool] filled with one colour (Y, U, V): for tests.
    #[cfg(test)]
    pub fn filled(pool: &Pool, yuv: (u8, u8, u8)) -> Result<Self> {
        let frame = pool.get()?;
        unsafe {
            let mut sw = av_frame_alloc();
            (*sw).format = AVPixelFormat::AV_PIX_FMT_NV12 as i32;
            (*sw).width = pool.width as i32;
            (*sw).height = pool.height as i32;
            if av_frame_get_buffer(sw, 32) < 0 {
                av_frame_free(&mut sw);
                bail!("no frame");
            }
            ptr::write_bytes((*sw).data[0], yuv.0, ((*sw).linesize[0] as u32 * pool.height) as usize);
            for i in 0..((*sw).linesize[1] as u32 * pool.height / 2) as usize {
                *(*sw).data[1].add(i) = if i % 2 == 0 { yuv.1 } else { yuv.2 };
            }
            let ok = av_hwframe_transfer_data(frame.0, sw, 0) >= 0;
            av_frame_free(&mut sw);
            if !ok {
                bail!("couldn't upload the picture");
            }
        }
        Ok(frame)
    }
}

impl Drop for GpuFrame {
    fn drop(&mut self) {
        unsafe {
            av_frame_free(&mut self.0);
        }
    }
}

/// A monitor's frame placed in the picture being sent.
#[derive(Clone)]
pub struct Placed {
    pub frame: Arc<GpuFrame>,
    pub size: (u32, u32),
    pub at: (u32, u32),
}

#[cfg(test)]
mod tests {
    #[test]
    fn nvidias_add_on_isnt_taken_for_a_gpu_path() {
        assert!(super::only_decodes("VA-API NVDEC driver [direct backend]"));
        assert!(!super::only_decodes("Mesa Gallium driver 26.3.3 for AMD Radeon Graphics (radeonsi)"));
        assert!(!super::only_decodes("Intel iHD driver for Intel(R) Gen Graphics - 25.4.0"));
    }
}
