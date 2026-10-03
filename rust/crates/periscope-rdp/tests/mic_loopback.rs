//! The browser-fed microphone against IronRDP's own AUDIO_INPUT server: the
//! version and format exchange, the server opening capture, and what the
//! client then sends when audio is pushed.

use std::sync::{Arc, Mutex, mpsc};

use ironrdp_core::encode_vec;
use ironrdp_dvc::{DvcMessage, DvcProcessor};
use ironrdp_rdpeai::client::RdpeaiClient;
use ironrdp_rdpeai::pdu::pcm_format;
use ironrdp_rdpeai::server::{RdpeaiServer, RdpeaiServerBackend};
use ironrdp_rdpsnd::pdu::AudioFormat;
use periscope_rdp::{FeedMic, MicFeed};

struct Remote {
    formats: Vec<AudioFormat>,
    opened: Arc<Mutex<Vec<i32>>>,
}

impl RdpeaiServerBackend for Remote {
    fn supported_formats(&self) -> &[AudioFormat] {
        &self.formats
    }
    fn on_open_reply(&mut self, result: i32) {
        self.opened.lock().unwrap().push(result);
    }
    fn on_audio_data(&mut self, _format: &AudioFormat, _data: &[u8]) {}
}

/// Hands each message to `to` as it would arrive, and collects what it answers.
fn deliver(messages: Vec<DvcMessage>, to: &mut dyn DvcProcessor) -> Vec<DvcMessage> {
    let mut answers = Vec::new();
    for m in messages {
        let bytes = encode_vec(m.as_ref()).unwrap();
        answers.extend(to.process(1, &bytes).unwrap());
    }
    answers
}

#[test]
fn the_remote_opens_capture_and_pushed_audio_goes_up() {
    let states = Arc::new(Mutex::new(Vec::new()));
    let seen = states.clone();
    let feed = MicFeed::new(move |s| seen.lock().unwrap().push(s));
    let (tx, rx) = mpsc::channel();
    let mut client = RdpeaiClient::new(
        Box::new(FeedMic::new(feed.clone())),
        Box::new(move |_id, messages| tx.send(messages).map_err(|_| ironrdp_pdu::pdu_other_err!("ended"))),
    );
    let opened = Arc::new(Mutex::new(Vec::new()));
    let mut server = RdpeaiServer::new(Box::new(Remote {
        // What a Windows host offers, in its own order.
        formats: vec![pcm_format(2, 44100, 16), pcm_format(1, 44100, 16), pcm_format(1, 22050, 16)],
        opened: opened.clone(),
    }));

    // Version, then formats, both ways.
    let first = server.start(1).unwrap();
    client.start(1).unwrap();
    let mut to_server = deliver(first, &mut client);
    for _ in 0..4 {
        let to_client = deliver(to_server, &mut server);
        to_server = deliver(to_client, &mut client);
    }
    // The client keeps its own order among what both have: mono 44.1 kHz first.
    assert_eq!(server.negotiated_formats()[0].n_channels, 1);
    assert_eq!(server.negotiated_formats()[0].n_samples_per_sec, 44100);

    // The remote starts listening at 44.1 kHz mono: 20 ms is 882 frames.
    let open = server.open(882, 0, pcm_format(1, 44100, 16)).unwrap();
    let mut back = deliver(open, &mut client);
    for _ in 0..4 {
        let to_client = deliver(back, &mut server);
        back = deliver(to_client, &mut client);
    }
    assert_eq!(*opened.lock().unwrap(), vec![0], "the open was accepted");
    assert_eq!(*states.lock().unwrap(), vec![Some((44100, 1))], "the page is told what rate to send");

    // Audio pushed from the page goes up as whole packets.
    while rx.try_recv().is_ok() {}
    feed.push(&vec![0u8; 882 * 2 * 3]);
    let mut packets = 0;
    while rx.try_recv().is_ok() {
        packets += 1;
    }
    assert_eq!(packets, 3);
}
