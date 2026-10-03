//! A microphone that isn't on this machine: the audio comes from somewhere
//! else (a browser, through the server) and goes to the remote computer over
//! the AUDIO_INPUT channel (MS-RDPEAI), where the device-backed capture would
//! read this machine's own microphone.
//!
//! The remote decides when the channel opens and in which PCM format. A
//! [`MicFeed`] tells its owner (`on_state`), so it can start or stop sending
//! audio in that format, and turns what is pushed into the packets the
//! channel wants.

use std::sync::{Arc, Mutex};

use ironrdp_rdpeai::client::{AudioPacketSink, RdpeaiCaptureHandler};
use ironrdp_rdpeai::pdu::{MAX_DATA_PACKET_SIZE, OpenReplyPdu, pcm_format};
use ironrdp_rdpsnd::pdu::{AudioFormat, WaveFormat};

/// What the remote asked for: sample rate and channel count, or None when it
/// closed the channel.
pub type MicState = Option<(u32, u16)>;

struct Inner {
    sink: Option<AudioPacketSink>,
    packet: usize,
    rate: u32,
    channels: u16,
    pending: Vec<u8>,
    on_state: Box<dyn FnMut(MicState) + Send>,
}

/// The audio a remote computer's microphone channel is fed from.
#[derive(Clone)]
pub struct MicFeed {
    inner: Arc<Mutex<Inner>>,
}

impl MicFeed {
    /// `on_state` hears when the remote opens the channel (with the format it
    /// wants, mono 16-bit PCM at that rate being what [`push`](Self::push)
    /// takes) and when it closes it.
    pub fn new(on_state: impl FnMut(MicState) + Send + 'static) -> Self {
        Self {
            inner: Arc::new(Mutex::new(Inner {
                sink: None,
                packet: 0,
                rate: 0,
                channels: 1,
                pending: Vec::new(),
                on_state: Box::new(on_state),
            })),
        }
    }

    /// Mono 16-bit little-endian PCM at the rate the remote asked for. Whole
    /// packets go out as they fill; nothing is kept while the channel is
    /// closed, and no more than a second waits (a late word is worse than a
    /// missing one).
    pub fn push(&self, mono: &[u8]) {
        let mut g = self.inner.lock().unwrap();
        if g.sink.is_none() || g.packet == 0 {
            return;
        }
        let stereo = g.channels == 2;
        for s in mono.chunks_exact(2) {
            g.pending.extend_from_slice(s);
            if stereo {
                g.pending.extend_from_slice(s);
            }
        }
        let second = g.rate as usize * usize::from(g.channels) * 2;
        if g.pending.len() > second.max(g.packet) {
            let drop = g.pending.len() - second.max(g.packet);
            // Whole frames only, so channels stay in step.
            let drop = drop - drop % (usize::from(g.channels) * 2);
            g.pending.drain(..drop);
        }
        let packet = g.packet;
        let mut out = Vec::new();
        while g.pending.len() >= packet {
            let rest = g.pending.split_off(packet);
            out.push(std::mem::replace(&mut g.pending, rest));
        }
        if let Some(sink) = g.sink.as_mut() {
            for p in out {
                sink(p);
            }
        }
    }

    fn opened(&self, rate: u32, channels: u16, packet: usize, sink: AudioPacketSink) {
        let mut g = self.inner.lock().unwrap();
        g.sink = Some(sink);
        g.packet = packet;
        g.rate = rate;
        g.channels = channels;
        g.pending.clear();
        (g.on_state)(Some((rate, channels)));
    }

    fn retuned(&self, rate: u32, channels: u16) {
        let mut g = self.inner.lock().unwrap();
        g.rate = rate;
        g.channels = channels;
        g.pending.clear();
        (g.on_state)(Some((rate, channels)));
    }

    fn closed(&self) {
        let mut g = self.inner.lock().unwrap();
        let was_open = g.sink.take().is_some();
        g.pending.clear();
        g.packet = 0;
        if was_open {
            (g.on_state)(None);
        }
    }
}

/// The capture handler the AUDIO_INPUT channel is given, reading from a
/// [`MicFeed`].
pub struct FeedMic {
    formats: Vec<AudioFormat>,
    feed: MicFeed,
    open: Option<AudioFormat>,
}

impl FeedMic {
    pub fn new(feed: MicFeed) -> Self {
        Self {
            // Mono first, at the rates browsers and Windows both like.
            formats: vec![
                pcm_format(1, 48000, 16),
                pcm_format(1, 44100, 16),
                pcm_format(1, 22050, 16),
                pcm_format(1, 16000, 16),
                pcm_format(1, 8000, 16),
                pcm_format(2, 48000, 16),
                pcm_format(2, 44100, 16),
                pcm_format(2, 16000, 16),
            ],
            feed,
            open: None,
        }
    }
}

fn plain_pcm(f: &AudioFormat) -> bool {
    f.format == WaveFormat::PCM && f.bits_per_sample == 16 && (1..=2).contains(&f.n_channels)
}

fn same_pcm(a: &AudioFormat, b: &AudioFormat) -> bool {
    plain_pcm(a) && plain_pcm(b) && a.n_channels == b.n_channels && a.n_samples_per_sec == b.n_samples_per_sec
}

impl RdpeaiCaptureHandler for FeedMic {
    fn supported_formats(&self) -> &[AudioFormat] {
        &self.formats
    }

    fn open(&mut self, capture_format: &AudioFormat, encode_format: &AudioFormat, packet_size: usize, sink: AudioPacketSink) -> i32 {
        // PCM only: what is sent has to be decodable as asked for.
        if !same_pcm(capture_format, encode_format) || packet_size == 0 || packet_size > MAX_DATA_PACKET_SIZE {
            return OpenReplyPdu::E_FAIL;
        }
        self.feed.opened(capture_format.n_samples_per_sec, capture_format.n_channels, packet_size, sink);
        self.open = Some(capture_format.clone());
        OpenReplyPdu::S_OK
    }

    fn set_format(&mut self, encode_format: &AudioFormat, _packet_size: usize) -> bool {
        if self.open.is_none() || !plain_pcm(encode_format) {
            return false;
        }
        if self.open.as_ref().is_some_and(|o| !same_pcm(o, encode_format)) {
            self.feed.retuned(encode_format.n_samples_per_sec, encode_format.n_channels);
            self.open = Some(encode_format.clone());
        }
        true
    }

    fn close(&mut self) {
        self.feed.closed();
        self.open = None;
    }
}

impl Drop for FeedMic {
    fn drop(&mut self) {
        self.feed.closed();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn feed() -> (MicFeed, Arc<Mutex<Vec<MicState>>>, Arc<Mutex<Vec<Vec<u8>>>>) {
        let states = Arc::new(Mutex::new(Vec::new()));
        let s = states.clone();
        (MicFeed::new(move |st| s.lock().unwrap().push(st)), states, Arc::new(Mutex::new(Vec::new())))
    }

    fn sink(out: &Arc<Mutex<Vec<Vec<u8>>>>) -> AudioPacketSink {
        let o = out.clone();
        Box::new(move |p| o.lock().unwrap().push(p))
    }

    #[test]
    fn whole_packets_go_out_and_the_rest_waits() {
        let (feed, states, out) = feed();
        let mut mic = FeedMic::new(feed.clone());
        let f = pcm_format(1, 48000, 16);
        assert_eq!(mic.open(&f, &f, 8, sink(&out)), OpenReplyPdu::S_OK);
        assert_eq!(*states.lock().unwrap(), vec![Some((48000, 1))]);
        feed.push(&[1, 0, 2, 0, 3, 0]);
        assert!(out.lock().unwrap().is_empty());
        feed.push(&[4, 0, 5, 0]);
        assert_eq!(out.lock().unwrap().as_slice(), &[vec![1, 0, 2, 0, 3, 0, 4, 0]]);
        feed.push(&[6, 0, 7, 0, 8, 0]);
        assert_eq!(out.lock().unwrap().len(), 2);
        assert_eq!(out.lock().unwrap()[1], vec![5, 0, 6, 0, 7, 0, 8, 0]);
    }

    #[test]
    fn a_stereo_ask_gets_each_sample_twice() {
        let (feed, _, out) = feed();
        let mut mic = FeedMic::new(feed.clone());
        let f = pcm_format(2, 44100, 16);
        assert_eq!(mic.open(&f, &f, 8, sink(&out)), OpenReplyPdu::S_OK);
        feed.push(&[1, 0, 2, 0]);
        assert_eq!(out.lock().unwrap().as_slice(), &[vec![1, 0, 1, 0, 2, 0, 2, 0]]);
    }

    #[test]
    fn nothing_is_kept_while_closed_and_the_owner_is_told() {
        let (feed, states, out) = feed();
        let mut mic = FeedMic::new(feed.clone());
        feed.push(&[1, 0, 2, 0]);
        let f = pcm_format(1, 16000, 16);
        mic.open(&f, &f, 4, sink(&out));
        mic.close();
        feed.push(&[1, 0, 2, 0]);
        assert!(out.lock().unwrap().is_empty());
        assert_eq!(*states.lock().unwrap(), vec![Some((16000, 1)), None]);
    }

    #[test]
    fn a_format_change_retunes_and_a_bad_open_is_refused() {
        let (feed, states, out) = feed();
        let mut mic = FeedMic::new(feed);
        let a = pcm_format(1, 48000, 16);
        let b = pcm_format(1, 16000, 16);
        // Capture and encode differ: refused.
        assert_eq!(mic.open(&a, &b, 8, sink(&out)), OpenReplyPdu::E_FAIL);
        // Not 16-bit: refused.
        let eight = pcm_format(1, 8000, 8);
        assert_eq!(mic.open(&eight, &eight, 8, sink(&out)), OpenReplyPdu::E_FAIL);
        assert_eq!(mic.open(&a, &a, 8, sink(&out)), OpenReplyPdu::S_OK);
        assert!(mic.set_format(&b, 8));
        assert_eq!(*states.lock().unwrap(), vec![Some((48000, 1)), Some((16000, 1))]);
    }

    #[test]
    fn a_backlog_is_cut_so_audio_is_never_late() {
        let (feed, _, out) = feed();
        let mut mic = FeedMic::new(feed.clone());
        let f = pcm_format(1, 8000, 16);
        // A second is 16,000 bytes here; packets are bigger, so one is the most kept.
        mic.open(&f, &f, 30_000, sink(&out));
        feed.push(&vec![7u8; 100_000]);
        let sent = out.lock().unwrap();
        assert_eq!(sent.len(), 1);
        assert_eq!(sent[0].len(), 30_000);
        assert!(feed.inner.lock().unwrap().pending.is_empty());
    }
}
