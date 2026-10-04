//! The computer's clipboard, text and pictures, kept in step with the
//! viewer's.
//!
//! On Linux this is Wayland's data-control protocol (ext-data-control-v1),
//! which KDE Plasma and the wlroots desktops (Sway, Hyprland) offer for
//! clipboard managers: it sees every copy and can set the clipboard without
//! a window of its own, and asks nothing of the user. GNOME doesn't offer
//! it; there the Remote Desktop portal's clipboard is the way, for later.
//! Other systems get a module of their own beside this one.

use std::io::{Read as _, Write as _};
use std::os::fd::AsRawFd as _;
use std::sync::mpsc::{Receiver, Sender, TryRecvError, channel};
use std::sync::{Arc, Mutex};

use anyhow::{Context, Result};
use wayland_client::globals::{GlobalListContents, registry_queue_init};
use wayland_client::protocol::{wl_registry, wl_seat};
use wayland_client::{Connection, Dispatch, Proxy as _, QueueHandle, event_created_child};
use wayland_protocols::ext::data_control::v1::client::{
    ext_data_control_device_v1::{self, ExtDataControlDeviceV1},
    ext_data_control_manager_v1::ExtDataControlManagerV1,
    ext_data_control_offer_v1::{self, ExtDataControlOfferV1},
    ext_data_control_source_v1::{self, ExtDataControlSourceV1},
};

/// The most text passed either way: a data channel message's worth.
pub const MOST: usize = 200_000;

/// The biggest picture passed either way (a 4K screenshot is a few MB).
pub const MOST_IMAGE: usize = 32 << 20;

/// What's copied: text, a picture as PNG, or files (their full paths), as
/// a file manager copies them.
#[derive(Clone, PartialEq, Debug)]
pub enum Clip {
    Text(String),
    Image(Vec<u8>),
    Files(Vec<String>),
}

impl Clip {
    /// As [mime] asks for it.
    fn bytes(&self, mime: &str) -> Vec<u8> {
        match self {
            Clip::Text(t) => t.as_bytes().to_vec(),
            Clip::Image(png) => png.clone(),
            Clip::Files(paths) => {
                let uris: Vec<String> = paths.iter().map(|p| file_uri(p)).collect();
                match mime {
                    URI_LIST => uris.iter().map(|u| format!("{u}\r\n")).collect::<String>().into_bytes(),
                    GNOME_FILES => format!("copy\n{}", uris.join("\n")).into_bytes(),
                    _ => paths.join("\n").into_bytes(),
                }
            }
        }
    }
}

const PNG: &str = "image/png";
/// Files, as every file manager copies and pastes them; GNOME's own too.
const URI_LIST: &str = "text/uri-list";
const GNOME_FILES: &str = "x-special/gnome-copied-files";

/// A path as a file:// URI, with what isn't plain percent-encoded.
fn file_uri(path: &str) -> String {
    let mut out = String::from("file://");
    for b in path.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'/' | b'-' | b'.' | b'_' | b'~' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

/// The files in a text/uri-list, when every line is a local file's.
fn files_in(list: &str) -> Option<Vec<String>> {
    let mut paths = Vec::new();
    for line in list.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#')) {
        let rest = line.strip_prefix("file://")?;
        // "file:///home/..." or "file://localhost/home/...".
        let path = rest.strip_prefix("localhost").unwrap_or(rest);
        let mut bytes = Vec::new();
        let raw = path.as_bytes();
        let mut i = 0;
        while i < raw.len() {
            if raw[i] == b'%' && i + 2 < raw.len() {
                let hex = std::str::from_utf8(&raw[i + 1..i + 3]).ok()?;
                bytes.push(u8::from_str_radix(hex, 16).ok()?);
                i += 3;
            } else {
                bytes.push(raw[i]);
                i += 1;
            }
        }
        paths.push(String::from_utf8(bytes).ok()?);
    }
    (!paths.is_empty()).then_some(paths)
}

/// Text types, best first: what's offered when setting the clipboard, and
/// what's looked for in what others copy.
const TEXT: [&str; 5] = [
    "text/plain;charset=utf-8",
    "UTF8_STRING",
    "text/plain",
    "TEXT",
    "STRING",
];

/// The clipboard: set it with [Clipboard::set], and hear of every copy made
/// on the computer from [Clipboard::changes].
pub struct Clipboard {
    set: Sender<Clip>,
    pub changes: Receiver<Clip>,
}

impl Clipboard {
    pub fn set(&self, clip: Clip) {
        let _ = self.set.send(clip);
    }

    /// As [set]: here the clipboard is offered at once.
    pub fn set_now(&self, clip: Clip) {
        self.set(clip);
    }

    /// For setting it from another thread.
    pub fn setter(&self) -> Sender<Clip> {
        self.set.clone()
    }
}

pub fn start() -> Result<Clipboard> {
    let conn = Connection::connect_to_env().context("no Wayland display")?;
    let (globals, queue) = registry_queue_init::<State>(&conn)?;
    let qh = queue.handle();
    let seat: wl_seat::WlSeat = globals.bind(&qh, 1..=8, ()).context("no seat")?;
    let manager: ExtDataControlManagerV1 = globals
        .bind(&qh, 1..=1, ())
        .context("the desktop doesn't offer clipboard access (ext-data-control)")?;
    let device = manager.get_data_device(&seat, &qh, ());
    let (set_tx, set_rx) = channel();
    let (changes_tx, changes) = channel();
    let state = State {
        changes: changes_tx,
        mine: Arc::default(),
        source: None,
        offer: None,
    };
    std::thread::Builder::new()
        .name("clipboard".into())
        .spawn(move || {
            if let Err(e) = run(conn, queue, state, manager, device, set_rx) {
                logln!("clipboard stopped: {e:#}");
            }
        })?;
    Ok(Clipboard {
        set: set_tx,
        changes,
    })
}

struct State {
    changes: Sender<Clip>,
    /// What was last set from the viewer: the copy it makes on the computer
    /// isn't news to send back.
    mine: Arc<Mutex<Option<Clip>>>,
    /// What this has put on the clipboard, until something else replaces it.
    source: Option<ExtDataControlSourceV1>,
    /// The clipboard's current contents, as offered.
    offer: Option<ExtDataControlOfferV1>,
}

fn run(
    // Kept open for as long as this runs.
    _conn: Connection,
    mut queue: wayland_client::EventQueue<State>,
    mut state: State,
    manager: ExtDataControlManagerV1,
    device: ExtDataControlDeviceV1,
    set: Receiver<Clip>,
) -> Result<()> {
    let qh = queue.handle();
    loop {
        loop {
            match set.try_recv() {
                Ok(clip) => {
                    let source = manager.create_data_source(&qh, Arc::new(clip.clone()));
                    match &clip {
                        Clip::Text(_) => {
                            for mime in TEXT {
                                source.offer(mime.to_owned());
                            }
                        }
                        Clip::Image(_) => source.offer(PNG.to_owned()),
                        Clip::Files(_) => {
                            for mime in [URI_LIST, GNOME_FILES].into_iter().chain(TEXT) {
                                source.offer(mime.to_owned());
                            }
                        }
                    }
                    device.set_selection(Some(&source));
                    *state.mine.lock().unwrap() = Some(clip);
                    if let Some(old) = state.source.replace(source) {
                        old.destroy();
                    }
                }
                Err(TryRecvError::Empty) => break,
                // The agent is gone.
                Err(TryRecvError::Disconnected) => return Ok(()),
            }
        }
        queue.dispatch_pending(&mut state)?;
        queue.flush()?;
        // Wait for the desktop a little at a time, to see to the agent's
        // requests between.
        if let Some(guard) = queue.prepare_read() {
            let mut fd = libc::pollfd {
                fd: guard.connection_fd().as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            };
            // SAFETY: one valid pollfd.
            let ready = unsafe { libc::poll(&mut fd, 1, 100) };
            if ready > 0 {
                guard.read()?;
            }
        }
        queue.dispatch_pending(&mut state)?;
    }
}

impl State {
    /// Something new is on the clipboard: files when a file manager
    /// copied some, else its text, or its picture when there's no text,
    /// read on a thread of its own (the program that copied it writes it
    /// when it gets to it), goes to the viewer.
    fn read(&mut self, offer: &ExtDataControlOfferV1) {
        let mimes = offer
            .data::<Mutex<Vec<String>>>()
            .map(|m| m.lock().unwrap().clone())
            .unwrap_or_default();
        let ask = |mime: &str| {
            let (reader, writer) = std::io::pipe().ok()?;
            offer.receive(mime.to_owned(), std::os::fd::AsFd::as_fd(&writer));
            Some(reader)
        };
        // Both asked for now (only this thread may): the list is read
        // first, and the text only when the list isn't of files (a link
        // copied in a browser is a uri-list too).
        let list = mimes.iter().any(|m| m == URI_LIST).then(|| ask(URI_LIST)).flatten();
        let text = TEXT.iter().find(|t| mimes.iter().any(|m| m == *t));
        let other = match text.or_else(|| mimes.iter().any(|m| m == PNG).then_some(&PNG)) {
            Some(mime) => ask(mime).map(|r| (r, *mime == PNG)),
            None => None,
        };
        if list.is_none() && other.is_none() {
            return;
        }
        let (changes, mine) = (self.changes.clone(), self.mine.clone());
        let _ = std::thread::Builder::new()
            .name("clipboard-read".into())
            .spawn(move || {
                let read = |mut reader: std::io::PipeReader, most: usize| {
                    let mut bytes = Vec::new();
                    let ok = (&mut reader).take(most as u64 + 1).read_to_end(&mut bytes).is_ok()
                        && bytes.len() <= most
                        && !bytes.is_empty();
                    ok.then_some(bytes)
                };
                let files = list
                    .and_then(|r| read(r, MOST))
                    .and_then(|b| files_in(&String::from_utf8_lossy(&b)));
                let clip = match (files, other) {
                    (Some(paths), _) => Clip::Files(paths),
                    (None, Some((reader, true))) => match read(reader, MOST_IMAGE) {
                        Some(png) => Clip::Image(png),
                        None => return,
                    },
                    (None, Some((reader, false))) => match read(reader, MOST) {
                        Some(text) => Clip::Text(String::from_utf8_lossy(&text).into_owned()),
                        None => return,
                    },
                    (None, None) => return,
                };
                if mine.lock().unwrap().as_ref() == Some(&clip) {
                    return;
                }
                let _ = changes.send(clip);
                crate::serve::ring();
            });
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for State {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for State {
    fn event(
        _: &mut Self,
        _: &wl_seat::WlSeat,
        _: wl_seat::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ExtDataControlManagerV1, ()> for State {
    fn event(
        _: &mut Self,
        _: &ExtDataControlManagerV1,
        _: <ExtDataControlManagerV1 as wayland_client::Proxy>::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ExtDataControlDeviceV1, ()> for State {
    fn event(
        state: &mut Self,
        _: &ExtDataControlDeviceV1,
        event: ext_data_control_device_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            ext_data_control_device_v1::Event::Selection { id } => {
                if let Some(old) = state.offer.take() {
                    old.destroy();
                }
                if let Some(offer) = id {
                    state.read(&offer);
                    state.offer = Some(offer);
                }
            }
            // The other clipboard (middle-click paste) isn't shared.
            ext_data_control_device_v1::Event::PrimarySelection { id: Some(offer) } => {
                offer.destroy();
            }
            _ => {}
        }
    }

    event_created_child!(State, ExtDataControlDeviceV1, [
        ext_data_control_device_v1::EVT_DATA_OFFER_OPCODE => (ExtDataControlOfferV1, Mutex::new(Vec::new())),
    ]);
}

impl Dispatch<ExtDataControlOfferV1, Mutex<Vec<String>>> for State {
    fn event(
        _: &mut Self,
        _: &ExtDataControlOfferV1,
        event: ext_data_control_offer_v1::Event,
        mimes: &Mutex<Vec<String>>,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let ext_data_control_offer_v1::Event::Offer { mime_type } = event {
            mimes.lock().unwrap().push(mime_type);
        }
    }
}

impl Dispatch<ExtDataControlSourceV1, Arc<Clip>> for State {
    fn event(
        state: &mut Self,
        source: &ExtDataControlSourceV1,
        event: ext_data_control_source_v1::Event,
        clip: &Arc<Clip>,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            // A program pasting: what was copied, written on a thread of
            // its own so a slow reader holds nothing up.
            ext_data_control_source_v1::Event::Send { fd, mime_type } => {
                let bytes = clip.bytes(&mime_type);
                let _ = std::thread::Builder::new()
                    .name("clipboard-write".into())
                    .spawn(move || {
                        let mut file = std::fs::File::from(fd);
                        let _ = file.write_all(&bytes);
                    });
            }
            // Something else was copied since.
            ext_data_control_source_v1::Event::Cancelled => {
                source.destroy();
                if state.source.as_ref() == Some(source) {
                    state.source = None;
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copied_files_read_and_write_as_file_managers_have_them() {
        let paths = vec!["/home/me/My Photos/beach 1.jpg".to_owned(), "/tmp/a%b.txt".to_owned()];
        let clip = Clip::Files(paths.clone());
        let list = String::from_utf8(clip.bytes(URI_LIST)).unwrap();
        assert_eq!(list, "file:///home/me/My%20Photos/beach%201.jpg\r\nfile:///tmp/a%25b.txt\r\n");
        assert_eq!(files_in(&list), Some(paths));
        assert!(String::from_utf8(clip.bytes(GNOME_FILES)).unwrap().starts_with("copy\nfile:///home/"));
        assert_eq!(files_in("# a comment\nfile://localhost/etc/hosts\n"), Some(vec!["/etc/hosts".to_owned()]));
        // A link, not a file: text instead.
        assert_eq!(files_in("https://example.com/\n"), None);
    }
}
