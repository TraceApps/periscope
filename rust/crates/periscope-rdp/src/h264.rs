//! H.264 decoding: in whichever framing the server sends, and on the
//! device's own video hardware where it has some and it can be trusted.
//!
//! IronRDP's decoder expects each NAL unit behind a four-byte length (the
//! AVC form) and converts that to start codes for OpenH264. FreeRDP-based
//! servers, krdp among them, send the start-code form (Annex B) as their
//! encoder produced it. Read as lengths, `00 00 00 01` is a one-byte unit
//! followed by garbage, the frame decodes to nothing, and the session ends
//! with a PDU error before the first picture. This accepts both.
//!
//! On Android, a phone's hardware decoder (MediaCodec) does the work that
//! OpenH264 does on the CPU, for a fraction of the battery and heat. It is
//! not taken on trust: for the first frames both decode, and the hardware
//! is used only once its pictures match OpenH264's and arrive on time.
//! Decoders differ in how they lay out their output, and some hold frames
//! back, which in a remote desktop would leave the screen a frame behind.
//! Any doubt, and the session stays on OpenH264.

use std::sync::Arc;

use ironrdp_egfx::decode::{DecodedFrame, DecoderError, DecoderResult, H264Decoder};
use ironrdp_egfx::pdu::{annex_b_to_avc, avc_to_annex_b_into};

use crate::stats::LinkCounters;

/// Starts with a start code. A length-prefixed stream beginning the same
/// way would describe a one-byte NAL unit, which no encoder produces.
pub fn is_annex_b(data: &[u8]) -> bool {
    data.starts_with(&[0, 0, 0, 1]) || data.starts_with(&[0, 0, 1])
}

/// A picture as a hardware decoder hands it over: YUV 4:2:0 in one buffer.
pub(crate) struct HwPicture {
    pub data: Vec<u8>,
    /// The visible size.
    pub width: u32,
    pub height: u32,
    /// Bytes per luma row, and luma rows before the chroma starts.
    pub stride: u32,
    pub slice_height: u32,
    pub format: HwFormat,
}

/// What the decoder says its output is.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[cfg_attr(
    not(target_os = "android"),
    allow(dead_code, reason = "made by the Android decoder")
)]
pub(crate) enum HwFormat {
    Planar,
    SemiPlanar,
    /// "Flexible": 4:2:0, but the layout isn't said. Worked out by
    /// comparing against OpenH264.
    Flexible,
}

/// How the chroma of a [HwPicture] is laid out.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Layout {
    I420,
    Nv12,
    Nv21,
}

impl HwFormat {
    fn candidates(self) -> &'static [Layout] {
        match self {
            Self::Planar => &[Layout::I420],
            Self::SemiPlanar => &[Layout::Nv12],
            Self::Flexible => &[Layout::Nv12, Layout::I420, Layout::Nv21],
        }
    }
}

/// A hardware decoder, one access unit at a time.
pub(crate) trait HwDecoder: Send {
    fn name(&self) -> &str;

    /// Decodes one Annex B access unit tagged [pts], and returns its picture
    /// if it came out in time. A picture for an earlier unit, or none at
    /// all, is a decoder holding frames back.
    fn decode(&mut self, annex_b: &[u8], pts: i64) -> Option<HwPicture>;

    /// Drops everything for a new stream, whose first picture may take as
    /// long as the very first did.
    fn reset(&mut self) {}

    /// The FFmpeg decoder underneath, which can keep pictures on the card.
    #[cfg(any(target_os = "linux", windows))]
    fn on_card(&mut self) -> Option<&mut crate::video_hw::FfmpegDecoder> {
        None
    }
}

/// How a stream's YUV turns into RGB, whatever a decoder assumes: neither
/// stream says so in it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Colors {
    range: yuv::YuvRange,
    matrix: yuv::YuvStandardMatrix,
}

impl Colors {
    /// MS-RDPEGFX AVC420 (3.3.8.3.1): full-range BT.709.
    pub const RDP: Colors = Colors { range: yuv::YuvRange::Full, matrix: yuv::YuvStandardMatrix::Bt709 };
    /// Periscope's agent: BT.601 in video range, as FFmpeg's conversion and
    /// OpenH264 write it (measured on its VA-API and OpenH264 encoders: each
    /// patch within 3 of its source this way, up to 44 off as RDP's).
    pub const AGENT: Colors = Colors { range: yuv::YuvRange::Limited, matrix: yuv::YuvStandardMatrix::Bt601 };
}

/// OpenH264, its pictures read with the stream's [Colors] (ironrdp's own
/// reads every stream as RDP's).
pub(crate) struct SwDecoder {
    decoder: openh264::decoder::Decoder,
    annex_b: Vec<u8>,
    colors: Colors,
}

impl SwDecoder {
    pub(crate) fn new(colors: Colors) -> DecoderResult<Self> {
        let decoder = openh264::decoder::Decoder::new().map_err(|e| DecoderError::new("failed to create OpenH264 decoder", e))?;
        Ok(Self { decoder, annex_b: Vec::new(), colors })
    }
}

impl H264Decoder for SwDecoder {
    fn decode(&mut self, data: &[u8]) -> DecoderResult<DecodedFrame> {
        use openh264::formats::YUVSource as _;
        avc_to_annex_b_into(data, &mut self.annex_b);
        let yuv = self
            .decoder
            .decode(&self.annex_b)
            .map_err(|e| DecoderError::new("OpenH264 decode failed", e))?
            .ok_or_else(|| DecoderError::msg("OpenH264 returned no picture"))?;
        let (width, height) = yuv.dimensions();
        let (y_stride, u_stride, v_stride) = yuv.strides();
        let (w, h) = (width as u32, height as u32);
        let mut rgba = vec![0u8; width * height * 4];
        let planar = yuv::YuvPlanarImage {
            y_plane: yuv.y(),
            y_stride: y_stride as u32,
            u_plane: yuv.u(),
            u_stride: u_stride as u32,
            v_plane: yuv.v(),
            v_stride: v_stride as u32,
            width: w,
            height: h,
        };
        yuv::yuv420_to_rgba(&planar, &mut rgba, w * 4, self.colors.range, self.colors.matrix)
            .map_err(|e| DecoderError::new("failed to convert YUV420 to RGBA", e))?;
        Ok(DecodedFrame::new(rgba, w, h))
    }

    fn reset(&mut self) {
        match openh264::decoder::Decoder::new() {
            Ok(d) => self.decoder = d,
            Err(e) => tracing::warn!("H.264: couldn't start OpenH264 again, keeping the old one: {e}"),
        }
    }
}

/// Converts [pic] to RGBA as [layout], read with [colors], or None when its
/// buffer is too small to be laid out that way.
pub(crate) fn to_rgba(pic: &HwPicture, layout: Layout, colors: Colors) -> Option<DecodedFrame> {
    // 4:2:0 converts in pairs of rows and columns. An odd size converts the
    // even part and repeats its last column or row: a picture even a pixel
    // narrower than its place on screen is refused, and the session ends.
    let (full_w, full_h) = (pic.width, pic.height);
    let (w, h) = (full_w & !1, full_h & !1);
    if w == 0 || h == 0 {
        return None;
    }
    let stride = pic.stride.max(w) as usize;
    let slice = pic.slice_height.max(h) as usize;
    let (wu, hu) = (w as usize, h as usize);
    let y_len = stride * slice;
    let data = &pic.data;
    // The last row of each plane need not be padded out to the stride.
    let needed = |start: usize, row: usize, rows: usize, used: usize| {
        start + row * rows.saturating_sub(1) + used
    };
    let row = full_w as usize * 4;
    let mut rgba = vec![0u8; row * full_h as usize];
    let ok = match layout {
        Layout::I420 => {
            let c_stride = stride / 2;
            let u_start = y_len;
            let v_start = u_start + c_stride * (slice / 2);
            if data.len() < needed(v_start, c_stride, hu / 2, wu / 2) {
                return None;
            }
            let image = yuv::YuvPlanarImage {
                y_plane: &data[..u_start],
                y_stride: stride as u32,
                u_plane: &data[u_start..v_start],
                u_stride: c_stride as u32,
                v_plane: &data[v_start..],
                v_stride: c_stride as u32,
                width: w,
                height: h,
            };
            yuv::yuv420_to_rgba(&image, &mut rgba, full_w * 4, colors.range, colors.matrix).is_ok()
        }
        Layout::Nv12 | Layout::Nv21 => {
            if data.len() < needed(y_len, stride, hu / 2, wu) {
                return None;
            }
            let image = yuv::YuvBiPlanarImage {
                y_plane: &data[..y_len],
                y_stride: stride as u32,
                uv_plane: &data[y_len..],
                uv_stride: stride as u32,
                width: w,
                height: h,
            };
            let mode = yuv::YuvConversionMode::default();
            if layout == Layout::Nv12 {
                yuv::yuv_nv12_to_rgba(&image, &mut rgba, full_w * 4, colors.range, colors.matrix, mode).is_ok()
            } else {
                yuv::yuv_nv21_to_rgba(&image, &mut rgba, full_w * 4, colors.range, colors.matrix, mode).is_ok()
            }
        }
    };
    if !ok {
        return None;
    }
    if full_w != w {
        for line in rgba.chunks_exact_mut(row).take(hu) {
            line.copy_within(row - 8..row - 4, row - 4);
        }
    }
    if full_h != h {
        let last = row * (hu - 1);
        rgba.copy_within(last..last + row, last + row);
    }
    Some(DecodedFrame::new(rgba, full_w, full_h))
}

/// Whether two decodes of the same frame look the same: the average
/// difference over a grid of samples, within what two correct decoders'
/// rounding can account for.
pub(crate) fn similar(a: &DecodedFrame, b: &DecodedFrame) -> bool {
    let (w, h) = (a.width().min(b.width()), a.height().min(b.height()));
    if w < 16 || h < 16 {
        return false;
    }
    let (ad, bd) = (a.data(), b.data());
    let (aw, bw) = (a.width() as usize * 4, b.width() as usize * 4);
    let mut total = 0u64;
    let mut count = 0u64;
    for gy in 0..32u32 {
        for gx in 0..48u32 {
            let x = (gx * (w - 1) / 47) as usize;
            let y = (gy * (h - 1) / 31) as usize;
            for c in 0..3 {
                let pa = ad[y * aw + x * 4 + c];
                let pb = bd[y * bw + x * 4 + c];
                total += u64::from(pa.abs_diff(pb));
                count += 1;
            }
        }
    }
    total / count.max(1) <= 6
}

/// Agreeing frames needed before the hardware takes over, and misses
/// (late, missing or different pictures) that rule it out.
const AGREE_TO_SWITCH: u32 = 6;
const MISSES_TO_GIVE_UP: u32 = 3;

enum Mode {
    Software(SwDecoder),
    Probing {
        sw: SwDecoder,
        hw: Box<dyn HwDecoder>,
        layout: Option<Layout>,
        agreed: u32,
        missed: u32,
    },
    Hardware {
        hw: Box<dyn HwDecoder>,
        layout: Layout,
        missed: u32,
    },
}

pub struct AnyFramingDecoder {
    mode: Mode,
    frame: i64,
    annex_b: Vec<u8>,
    counters: Option<Arc<LinkCounters>>,
    timing: Timing,
    /// The last hardware picture, to show again when a frame fails.
    last_picture: Option<HwPicture>,
    last_size: Option<(u32, u32)>,
    /// Frames in a row that didn't decode.
    failures: u32,
    /// How its pictures turn into RGB (RDP's, or the agent's).
    colors: Colors,
}

/// Where each frame's time goes, logged now and then for Diagnostics.
#[derive(Default)]
struct Timing {
    frames: u32,
    decode: std::time::Duration,
    convert: std::time::Duration,
    /// When the first of these frames arrived.
    since: Option<std::time::Instant>,
}

impl Timing {
    const EVERY: u32 = 240;

    fn add(&mut self, how: &str, decode: std::time::Duration, convert: std::time::Duration) {
        let since = *self.since.get_or_insert_with(std::time::Instant::now);
        self.frames += 1;
        self.decode += decode;
        self.convert += convert;
        if self.frames >= Self::EVERY {
            let per = |d: std::time::Duration| d.as_secs_f64() * 1000.0 / f64::from(self.frames);
            let secs = since.elapsed().as_secs_f64();
            tracing::info!(
                "H.264 {how}: {} frames in {secs:.1} s ({:.1} a second), decode {:.1} ms, convert {:.1} ms on average",
                self.frames,
                f64::from(self.frames) / secs.max(0.001),
                per(self.decode),
                per(self.convert)
            );
            *self = Self::default();
        }
    }
}

impl AnyFramingDecoder {
    /// OpenH264 alone, for RDP.
    pub fn new() -> DecoderResult<Self> {
        Self::alone(Colors::RDP)
    }

    /// OpenH264 alone, its pictures read with [colors].
    fn alone(colors: Colors) -> DecoderResult<Self> {
        Ok(Self {
            colors,
            mode: Mode::Software(SwDecoder::new(colors)?),
            frame: 0,
            annex_b: Vec::new(),
            counters: None,
            timing: Timing::default(),
            last_picture: None,
            last_size: None,
            failures: 0,
        })
    }

    /// For other protocols that carry H.264 (Periscope's own agent): the
    /// device's hardware decoder on trial where [hardware] allows it, as for
    /// RDP.
    pub fn for_stream(hardware: bool) -> DecoderResult<Self> {
        Self::build(hardware, Arc::default(), Colors::AGENT)
    }

    /// Decodes one access unit, in either framing, to RGBA: the pixels,
    /// width and height, or None when it made no picture.
    pub fn decode_rgba(&mut self, data: &[u8]) -> Option<(Vec<u8>, u32, u32)> {
        let frame = H264Decoder::decode(self, data).ok()?;
        let (w, h) = (frame.width(), frame.height());
        (w > 0 && h > 0).then(|| (frame.into_data(), w, h))
    }

    /// Once the hardware decoder has passed its trial: [data]'s picture kept
    /// on the graphics card (see video_hw::FfmpegDecoder::decode_on_card).
    /// None while it isn't on hardware that can (decode_rgba then).
    #[cfg(any(target_os = "linux", windows))]
    pub fn decode_on_card(&mut self, data: &[u8]) -> Option<Result<Option<crate::video_hw::CardPicture>, String>> {
        let Mode::Hardware { hw, .. } = &mut self.mode else { return None };
        let ff = hw.on_card()?;
        let pts = self.frame;
        self.frame += 1;
        if is_annex_b(data) {
            self.annex_b.clear();
            self.annex_b.extend_from_slice(data);
        } else {
            avc_to_annex_b_into(data, &mut self.annex_b);
        }
        Some(ff.decode_on_card(&self.annex_b, pts))
    }

    /// With the device's hardware decoder on trial, when it has one and
    /// [hardware] allows it.
    pub(crate) fn with_hardware(
        hardware: bool,
        counters: Arc<LinkCounters>,
    ) -> DecoderResult<Self> {
        Self::build(hardware, counters, Colors::RDP)
    }

    fn build(hardware: bool, counters: Arc<LinkCounters>, colors: Colors) -> DecoderResult<Self> {
        let mut decoder = Self::alone(colors)?;
        decoder.counters = Some(counters);
        if hardware
            && let Some(hw) = platform_decoder()
            && let Mode::Software(sw) =
                std::mem::replace(&mut decoder.mode, Mode::Software(SwDecoder::new(colors)?))
        {
            tracing::info!("H.264: trying hardware decoder {}", hw.name());
            decoder.mode = Mode::Probing {
                sw,
                hw,
                layout: None,
                agreed: 0,
                missed: 0,
            };
        }
        Ok(decoder)
    }

    #[cfg(test)]
    fn with_decoder(hw: Box<dyn HwDecoder>) -> DecoderResult<Self> {
        Ok(Self {
            mode: Mode::Probing {
                sw: SwDecoder::new(Colors::RDP)?,
                hw,
                layout: None,
                agreed: 0,
                missed: 0,
            },
            colors: Colors::RDP,
            frame: 0,
            annex_b: Vec::new(),
            counters: None,
            timing: Timing::default(),
            last_picture: None,
            last_size: None,
            failures: 0,
        })
    }

    /// Whether the hardware has taken over.
    pub fn on_hardware(&self) -> bool {
        matches!(self.mode, Mode::Hardware { .. })
    }

    fn set_hardware(&self, on: bool) {
        if let Some(c) = &self.counters {
            c.set_hardware(on);
        }
    }
}

impl H264Decoder for AnyFramingDecoder {
    /// Never fails: IronRDP ends the session on a decode error, and a
    /// stream can start on, or lose, a frame that others refer to (krdp
    /// does when a monitor is reconnected to quickly). Until the next key
    /// frame puts it right, the last picture (or black) stands in.
    fn decode(&mut self, data: &[u8]) -> DecoderResult<DecodedFrame> {
        match self.decode_inner(data) {
            Ok(frame) => {
                self.last_size = Some((frame.width(), frame.height()));
                self.failures = 0;
                Ok(frame)
            }
            Err(e) => {
                self.failures += 1;
                // Only a key frame puts the stream right; the session asks
                // the server for one.
                if let Some(c) = &self.counters {
                    c.want_key_frame();
                }
                if self.failures == 1 || self.failures.is_multiple_of(120) {
                    tracing::warn!(
                        "H.264: frame not decoded ({} in a row): {e}; showing the last picture",
                        self.failures
                    );
                }
                Ok(self.stand_in())
            }
        }
    }

    fn reset(&mut self) {
        // A new stream: whatever decoders are in use start over.
        match &mut self.mode {
            Mode::Software(sw) => sw.reset(),
            Mode::Probing { sw, hw, .. } => {
                sw.reset();
                hw.reset();
            }
            Mode::Hardware { hw, .. } => hw.reset(),
        }
        self.last_picture = None;
    }
}

impl AnyFramingDecoder {
    /// What to show for a frame that didn't decode.
    fn stand_in(&self) -> DecodedFrame {
        let layout = match &self.mode {
            Mode::Hardware { layout, .. } => Some(*layout),
            Mode::Probing { layout, .. } => *layout,
            Mode::Software(_) => None,
        };
        if let (Some(pic), Some(layout)) = (&self.last_picture, layout)
            && let Some(frame) = to_rgba(pic, layout, self.colors)
        {
            return frame;
        }
        // At least as big as anything it may stand in for: the last
        // picture, and every surface the server has made (on a fresh
        // connection there is no last picture).
        let surface = self.counters.as_ref().and_then(|c| c.surface());
        let (w, h) = match (self.last_size, surface) {
            (Some((w, h)), Some((sw, sh))) => (w.max(sw), h.max(sh)),
            (Some(size), None) | (None, Some(size)) => size,
            (None, None) => (16, 16),
        };
        let mut rgba = vec![0u8; (w * h * 4) as usize];
        for px in rgba.as_chunks_mut::<4>().0 {
            px[3] = 255;
        }
        DecodedFrame::new(rgba, w, h)
    }

    fn decode_inner(&mut self, data: &[u8]) -> DecoderResult<DecodedFrame> {
        let colors = self.colors;
        let pts = self.frame;
        self.frame += 1;
        // OpenH264 takes the length-prefixed form; hardware, start codes.
        let avc_owned;
        let avc: &[u8] = if is_annex_b(data) {
            avc_owned = annex_b_to_avc(data);
            &avc_owned
        } else {
            data
        };
        let needs_annex_b = !matches!(self.mode, Mode::Software(_));
        if needs_annex_b {
            if is_annex_b(data) {
                self.annex_b.clear();
                self.annex_b.extend_from_slice(data);
            } else {
                avc_to_annex_b_into(data, &mut self.annex_b);
            }
        }

        let mode = std::mem::replace(
            &mut self.mode,
            Mode::Hardware {
                hw: Box::new(NoDecoder),
                layout: Layout::I420,
                missed: 0,
            },
        );
        let (mode, result) = match mode {
            Mode::Software(mut sw) => {
                let started = std::time::Instant::now();
                let r = sw.decode(avc);
                // OpenH264 converts as it decodes; the whole of it counts.
                self.timing
                    .add("software", started.elapsed(), std::time::Duration::ZERO);
                (Mode::Software(sw), r)
            }
            Mode::Probing {
                mut sw,
                mut hw,
                mut layout,
                mut agreed,
                mut missed,
            } => {
                let reference = sw.decode(avc);
                // The hardware sees every frame, whatever OpenH264 made of
                // it, or it would lose its place in the stream.
                let picture = hw.decode(&self.annex_b, pts);
                let mut reference = reference;
                if reference.is_err()
                    && let Some(pic) = &picture
                {
                    // OpenH264 lost its place; the hardware may not have.
                    let l = layout.unwrap_or(pic.format.candidates()[0]);
                    if let Some(frame) = to_rgba(pic, l, colors) {
                        reference = Ok(frame);
                    }
                    self.last_picture = picture;
                } else if let Ok(frame) = &reference {
                    match picture {
                        Some(pic) => {
                            let found = pic
                                .format
                                .candidates()
                                .iter()
                                .copied()
                                .filter(|l| layout.is_none_or(|known| known == *l))
                                .find(|l| to_rgba(&pic, *l, colors).is_some_and(|f| similar(&f, frame)));
                            match found {
                                Some(l) => {
                                    layout = Some(l);
                                    agreed += 1;
                                }
                                None => {
                                    missed += 1;
                                    tracing::info!(
                                        "H.264: hardware picture {pts} differs from OpenH264's ({:?})",
                                        pic.format
                                    );
                                }
                            }
                            self.last_picture = Some(pic);
                        }
                        None => {
                            missed += 1;
                            tracing::info!("H.264: hardware picture {pts} came late or not at all");
                        }
                    }
                }
                let next = if missed >= MISSES_TO_GIVE_UP {
                    tracing::info!(
                        "H.264: staying on OpenH264; {} isn't reliable here",
                        hw.name()
                    );
                    Mode::Software(sw)
                } else if agreed >= AGREE_TO_SWITCH {
                    let layout = layout.unwrap_or(Layout::I420);
                    tracing::info!("H.264: hardware decoder {} in use ({layout:?})", hw.name());
                    self.set_hardware(true);
                    Mode::Hardware {
                        hw,
                        layout,
                        missed: 0,
                    }
                } else {
                    Mode::Probing {
                        sw,
                        hw,
                        layout,
                        agreed,
                        missed,
                    }
                };
                (next, reference)
            }
            Mode::Hardware {
                mut hw,
                layout,
                mut missed,
            } => {
                let started = std::time::Instant::now();
                let picture = hw.decode(&self.annex_b, pts);
                let decoded = started.elapsed();
                let frame = picture.as_ref().and_then(|p| to_rgba(p, layout, colors));
                if picture.is_some() {
                    self.last_picture = picture;
                }
                self.timing
                    .add("hardware", decoded, started.elapsed() - decoded);
                match frame {
                    Some(frame) => (
                        Mode::Hardware {
                            hw,
                            layout,
                            missed: 0,
                        },
                        Ok(frame),
                    ),
                    None => {
                        missed += 1;
                        let error = Err(DecoderError::msg("hardware decoder returned no picture"));
                        if missed >= MISSES_TO_GIVE_UP {
                            // Back to the CPU. It joins mid-stream, so the
                            // picture may be wrong until the next key frame.
                            tracing::warn!(
                                "H.264: {} stopped answering; back to OpenH264",
                                hw.name()
                            );
                            self.set_hardware(false);
                            match SwDecoder::new(self.colors) {
                                Ok(sw) => (Mode::Software(sw), error),
                                Err(e) => (Mode::Hardware { hw, layout, missed }, Err(e)),
                            }
                        } else {
                            (Mode::Hardware { hw, layout, missed }, error)
                        }
                    }
                }
            }
        };
        self.mode = mode;
        result
    }
}

/// Stands in while a decode swaps modes; never decodes anything.
struct NoDecoder;

impl HwDecoder for NoDecoder {
    fn name(&self) -> &str {
        "none"
    }

    fn decode(&mut self, _: &[u8], _: i64) -> Option<HwPicture> {
        None
    }
}

#[cfg(target_os = "android")]
fn platform_decoder() -> Option<Box<dyn HwDecoder>> {
    match crate::h264_android::MediaCodecDecoder::new() {
        Ok(d) => Some(Box::new(d)),
        Err(e) => {
            tracing::info!("H.264: no hardware decoder: {e}");
            None
        }
    }
}

#[cfg(any(target_os = "linux", windows))]
fn platform_decoder() -> Option<Box<dyn HwDecoder>> {
    crate::video_hw::h264_decoder()
}

#[cfg(not(any(target_os = "android", target_os = "linux", windows)))]
fn platform_decoder() -> Option<Box<dyn HwDecoder>> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Color patches through the agent's own encoders (VA-API and
    /// OpenH264, one frame each), with the RGB they were made from: the
    /// agent's stream decodes to its colors, read as RDP's it doesn't.
    #[test]
    fn the_agents_colors_come_out_as_it_made_them() {
        const SOURCE: [[u8; 3]; 8] = [[236, 32, 32], [32, 236, 32], [32, 32, 236], [200, 200, 200], [128, 128, 128], [40, 40, 40], [250, 180, 20], [20, 160, 220]];
        let worst = |frame: &DecodedFrame| {
            let (w, data) = (frame.width() as usize, frame.data());
            SOURCE
                .iter()
                .enumerate()
                .map(|(i, c)| {
                    let at = (240 * w + i * 80 + 40) * 4;
                    (0..3).map(|k| (data[at + k] as i32 - c[k] as i32).abs()).max().unwrap()
                })
                .max()
                .unwrap()
        };
        for file in ["agent-patches-vaapi.h264", "agent-patches-openh264.h264"] {
            let stream = std::fs::read(format!("{}/tests/fixtures/{file}", env!("CARGO_MANIFEST_DIR"))).unwrap();
            let mut agent = AnyFramingDecoder::for_stream(false).unwrap();
            let (rgba, w, h) = agent.decode_rgba(&stream).expect("decodes");
            let as_agent = worst(&DecodedFrame::new(rgba, w, h));
            assert!(as_agent <= 4, "{file}: {as_agent} off as the agent's");
            let mut rdp = AnyFramingDecoder::new().unwrap();
            let as_rdp = worst(&H264Decoder::decode(&mut rdp, &stream).unwrap());
            assert!(as_rdp > 20, "{file}: only {as_rdp} off as RDP's (the fixture isn't telling them apart)");
        }
    }
    use ironrdp_egfx::encode::{EncodeFrame, H264Encoder, OpenH264Encoder};

    /// A moving pattern, so frames differ.
    fn picture(i: u32, w: u32, h: u32) -> Vec<u8> {
        let mut rgba = vec![0u8; (w * h * 4) as usize];
        for y in 0..h {
            for x in 0..w {
                let o = ((y * w + x) * 4) as usize;
                rgba[o] = ((x + i * 7) % 256) as u8;
                rgba[o + 1] = ((y * 2 + i * 3) % 256) as u8;
                rgba[o + 2] = (((x / 16 + y / 16 + i) % 2) * 200) as u8;
                rgba[o + 3] = 255;
            }
        }
        rgba
    }

    fn stream(frames: u32) -> Vec<Vec<u8>> {
        let mut enc = OpenH264Encoder::new().unwrap();
        (0..frames)
            .map(|i| {
                let data = picture(i, 320, 240);
                enc.encode(EncodeFrame {
                    data: &data,
                    width: 320,
                    height: 240,
                })
                .unwrap()
            })
            .collect()
    }

    /// Decodes with OpenH264 and hands out the YUV as a hardware decoder
    /// would: in [layout], [late] frames behind.
    struct Fake {
        sw: openh264::decoder::Decoder,
        layout: Layout,
        format: HwFormat,
        late: usize,
        queue: std::collections::VecDeque<(i64, HwPicture)>,
        resets: Arc<std::sync::atomic::AtomicU32>,
    }

    impl Fake {
        fn new(layout: Layout, format: HwFormat, late: usize) -> Self {
            Self {
                sw: openh264::decoder::Decoder::new().unwrap(),
                layout,
                format,
                late,
                queue: Default::default(),
                resets: Default::default(),
            }
        }
    }

    impl HwDecoder for Fake {
        fn name(&self) -> &str {
            "fake"
        }

        fn reset(&mut self) {
            self.resets
                .fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            self.sw = openh264::decoder::Decoder::new().unwrap();
            self.queue.clear();
        }

        fn decode(&mut self, annex_b: &[u8], pts: i64) -> Option<HwPicture> {
            use openh264::formats::YUVSource;
            let yuv = self.sw.decode(annex_b).ok()??;
            let (w, h) = yuv.dimensions();
            let (ys, us, vs) = yuv.strides();
            let mut data = Vec::new();
            for r in 0..h {
                data.extend_from_slice(&yuv.y()[r * ys..r * ys + w]);
            }
            match self.layout {
                Layout::I420 => {
                    for r in 0..h / 2 {
                        data.extend_from_slice(&yuv.u()[r * us..r * us + w / 2]);
                    }
                    for r in 0..h / 2 {
                        data.extend_from_slice(&yuv.v()[r * vs..r * vs + w / 2]);
                    }
                }
                Layout::Nv12 | Layout::Nv21 => {
                    for r in 0..h / 2 {
                        for c in 0..w / 2 {
                            let (u, v) = (yuv.u()[r * us + c], yuv.v()[r * vs + c]);
                            if self.layout == Layout::Nv12 {
                                data.extend_from_slice(&[u, v]);
                            } else {
                                data.extend_from_slice(&[v, u]);
                            }
                        }
                    }
                }
            }
            self.queue.push_back((
                pts,
                HwPicture {
                    data,
                    width: w as u32,
                    height: h as u32,
                    stride: w as u32,
                    slice_height: h as u32,
                    format: self.format,
                },
            ));
            if self.queue.len() > self.late {
                let (p, pic) = self.queue.pop_front()?;
                (p == pts).then_some(pic)
            } else {
                None
            }
        }
    }

    #[test]
    fn a_hardware_decoder_that_keeps_up_takes_over() {
        for layout in [Layout::Nv12, Layout::I420, Layout::Nv21] {
            let mut d =
                AnyFramingDecoder::with_decoder(Box::new(Fake::new(layout, HwFormat::Flexible, 0)))
                    .unwrap();
            for unit in stream(12) {
                let frame = d.decode(&unit).unwrap();
                assert_eq!((frame.width(), frame.height()), (320, 240));
            }
            assert!(d.on_hardware(), "{layout:?}");
            if let Mode::Hardware { layout: found, .. } = &d.mode {
                assert_eq!(*found, layout);
            }
        }
    }

    #[test]
    fn a_decoder_that_holds_frames_back_is_not_used() {
        let mut d = AnyFramingDecoder::with_decoder(Box::new(Fake::new(
            Layout::Nv12,
            HwFormat::SemiPlanar,
            1,
        )))
        .unwrap();
        for unit in stream(12) {
            d.decode(&unit).unwrap();
        }
        assert!(!d.on_hardware());
        assert!(matches!(d.mode, Mode::Software(_)));
    }

    #[test]
    fn a_decoder_whose_pictures_differ_is_not_used() {
        // Says semi-planar, delivers planar: the colors come out wrong.
        let mut d = AnyFramingDecoder::with_decoder(Box::new(Fake::new(
            Layout::I420,
            HwFormat::SemiPlanar,
            0,
        )))
        .unwrap();
        for unit in stream(12) {
            d.decode(&unit).unwrap();
        }
        assert!(matches!(d.mode, Mode::Software(_)));
    }

    #[test]
    fn a_stream_missing_its_key_frame_does_not_end_the_session() {
        // What krdp sent after a quick reconnect: frames that refer to one
        // this client never got. OpenH264 fails every one of them.
        let mut units = stream(8).into_iter().skip(1);
        let mut d = AnyFramingDecoder::new().unwrap();
        for unit in units.by_ref() {
            let frame = d.decode(&unit).expect("a stand-in, never an error");
            assert!(frame.width() > 0);
        }
        // A fresh key frame puts it right.
        let mut d2 = AnyFramingDecoder::new().unwrap();
        let first = stream(1).remove(0);
        assert_eq!(d2.decode(&first).unwrap().width(), 320);
    }

    // IronRDP refuses a picture smaller than the area it covers, and ends
    // the session; on a fresh connection there's no last picture to size
    // the stand-in by, only the surface the server made.
    #[test]
    fn a_frame_that_fails_first_stands_in_at_the_surface_size_and_asks_for_a_key_frame() {
        let counters = Arc::new(LinkCounters::default());
        counters.saw_surface(320, 240);
        let mut d = AnyFramingDecoder::with_hardware(false, counters.clone()).unwrap();
        let broken = stream(3).remove(1);
        let frame = d.decode(&broken).unwrap();
        assert_eq!((frame.width(), frame.height()), (320, 240));
        assert!(counters.take_key_frame_request());
        assert!(!counters.take_key_frame_request(), "asked once, taken once");
    }

    // A new stream (ResetGraphics) must reach the hardware decoder too, or
    // its old state spoils the new stream's first pictures.
    #[test]
    fn a_new_stream_resets_the_hardware_decoder_too() {
        let fake = Fake::new(Layout::Nv12, HwFormat::SemiPlanar, 0);
        let resets = fake.resets.clone();
        let mut d = AnyFramingDecoder::with_decoder(Box::new(fake)).unwrap();
        for unit in stream(AGREE_TO_SWITCH + 1) {
            d.decode(&unit).unwrap();
        }
        assert!(d.on_hardware());
        d.reset();
        assert_eq!(resets.load(std::sync::atomic::Ordering::Relaxed), 1);
        // And the new stream decodes on it from its key frame.
        let first = stream(1).remove(0);
        assert_eq!(d.decode(&first).unwrap().width(), 320);
        assert!(d.on_hardware());
    }

    // 4:2:0 converts in pairs; an odd size must still come out whole.
    #[test]
    fn an_odd_sized_picture_converts_to_its_full_size() {
        let (w, h) = (5u32, 3u32);
        // Gray, with a lighter column and row at the even edge.
        let (stride, slice) = (6usize, 4usize);
        let mut data = vec![128u8; stride * slice + stride * (slice / 2)];
        for y in 0..slice {
            data[y * stride + 3] = 200;
        }
        let pic = HwPicture {
            data,
            width: w,
            height: h,
            stride: stride as u32,
            slice_height: slice as u32,
            format: HwFormat::SemiPlanar,
        };
        let frame = to_rgba(&pic, Layout::Nv12, Colors::RDP).unwrap();
        assert_eq!((frame.width(), frame.height()), (w, h));
        let px = |x: usize, y: usize| {
            let i = (y * w as usize + x) * 4;
            frame.data()[i..i + 4].to_vec()
        };
        for y in 0..h as usize {
            assert_eq!(px(4, y), px(3, y), "last column repeats row {y}");
        }
        for x in 0..w as usize {
            assert_eq!(px(x, 2), px(x, 1), "last row repeats column {x}");
        }
        assert_eq!(px(0, 0)[3], 255);
    }

    #[test]
    fn hardware_pictures_convert_like_openh264s() {
        let units = stream(1);
        let mut sw = AnyFramingDecoder::new().unwrap();
        let reference = sw.decode(&units[0]).unwrap();
        let mut fake = Fake::new(Layout::Nv12, HwFormat::SemiPlanar, 0);
        let pic = fake.decode(&units[0], 0).unwrap();
        let frame = to_rgba(&pic, Layout::Nv12, Colors::RDP).unwrap();
        assert!(similar(&frame, &reference));
        assert!(!similar(&to_rgba(&pic, Layout::Nv21, Colors::RDP).unwrap(), &reference));
    }
}
