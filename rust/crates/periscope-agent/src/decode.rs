//! H.264 decoding for the loopback benchmark, standing in for a client:
//! FFmpeg's software decoder with nothing held back, as a real-time client
//! would run it.

use std::ptr;

use anyhow::{Result, bail};
use ffmpeg_next::ffi::*;

pub struct Decoder {
    ctx: *mut AVCodecContext,
    pkt: *mut AVPacket,
    frame: *mut AVFrame,
}

unsafe impl Send for Decoder {}

impl Decoder {
    pub fn new() -> Result<Self> {
        unsafe {
            let codec = avcodec_find_decoder(AVCodecID::AV_CODEC_ID_H264);
            if codec.is_null() {
                bail!("FFmpeg has no H.264 decoder");
            }
            let ctx = avcodec_alloc_context3(codec);
            (*ctx).flags |= AV_CODEC_FLAG_LOW_DELAY as i32;
            // Slices in parallel, never frames: frame threads hold frames back.
            (*ctx).thread_type = FF_THREAD_SLICE as i32;
            (*ctx).thread_count = 0;
            if avcodec_open2(ctx, codec, ptr::null_mut()) < 0 {
                bail!("couldn't open the H.264 decoder");
            }
            Ok(Self {
                ctx,
                pkt: av_packet_alloc(),
                frame: av_frame_alloc(),
            })
        }
    }

    /// Decodes one access unit; true once a picture came out of it.
    pub fn decode(&mut self, data: &[u8]) -> Result<bool> {
        unsafe {
            (*self.pkt).data = data.as_ptr() as *mut u8;
            (*self.pkt).size = data.len() as i32;
            let sent = avcodec_send_packet(self.ctx, self.pkt);
            (*self.pkt).data = ptr::null_mut();
            (*self.pkt).size = 0;
            if sent < 0 {
                bail!("the decoder refused a frame ({sent})");
            }
            let mut got = false;
            while avcodec_receive_frame(self.ctx, self.frame) >= 0 {
                got = true;
                av_frame_unref(self.frame);
            }
            Ok(got)
        }
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        unsafe {
            avcodec_free_context(&mut self.ctx);
            av_packet_free(&mut self.pkt);
            av_frame_free(&mut self.frame);
        }
    }
}
