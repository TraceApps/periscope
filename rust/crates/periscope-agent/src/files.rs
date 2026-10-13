//! Files, either way, for someone let in: this computer's folders listed,
//! and files sent to it or fetched from it, over a data channel of their
//! own ("files") so a big file never holds up the pointer and keys.
//!
//! The viewer asks in JSON, each request with an id of its choosing, and
//! is answered with the same id:
//! * {"op":"home"}: {"path", "downloads"}, where to start, and where
//!   files dropped on the picture go;
//! * {"op":"list","path"}: {"entries":[{"name","dir","link","size","modified"}]};
//! * {"op":"mkdir","path"}, {"op":"rename","from","to"},
//!   {"op":"delete","path"} (a folder with all in it): {"ok":true};
//! * {"op":"read","path"}: {"size"}, the file in binary messages (the id,
//!   4 bytes big-endian, then up to [CHUNK] bytes), then {"done":true};
//! * {"op":"write","path","size"} (the size when it's known):
//!   {"ready":true}, then the viewer sends
//!   the file the same way and {"op":"end","id"}: {"done":true}. It's
//!   written beside its place and moved there once whole, so a transfer cut
//!   short leaves nothing half-written behind;
//! * {"op":"cancel","id"} stops a read or a write.
//!
//! And a picture copied, either way, as a write is sent: {"op":"clipboard",
//! "id","type":"image/png","size"}, the picture in binary messages, then
//! {"op":"end","id"} from the viewer (who's answered {"ready"} and then
//! {"done"}), or {"id","done":true} from the agent, whose ids for these
//! start at [PUSHED] so they never meet the viewer's. Pictures copied here
//! go only to a viewer that asked for them, with {"op":"clipboard-images"}.
//!
//! Files copied, either way: a viewer that asked ({"op":"clipboard-files"},
//! no answer) is told of files copied here, {"op":"copied","id","files":
//! [{"path","name","dir","size"}]}, and fetches what it wants with reads.
//! Files from the viewer go to a folder of their own first ({"op":"temp"}:
//! {"path"}, written to as any other), then onto this computer's clipboard
//! as a file manager's copy: {"op":"paste","paths":[...]}: {"ok":true}.
//!
//! Anything that fails is answered {"error"}. Files are read and written as
//! the agent's user, as someone at the keyboard would.

use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, Sender, SyncSender, TryRecvError, channel, sync_channel};
use std::sync::Arc;
use std::time::UNIX_EPOCH;

use serde::Deserialize;

use crate::clipboard::{Clip, MOST_IMAGE};
use serde_json::{Value, json};

/// The most file bytes in one message: under the 64 KB every WebRTC end
/// takes.
pub const CHUNK: usize = 60 * 1024;

/// The first id of what the agent sends unasked.
const PUSHED: u32 = 0x8000_0000;

/// What goes out to the viewer.
pub enum Out {
    Text(String),
    Binary(Vec<u8>),
}

/// A viewer's file requests, worked through on threads of their own.
pub struct Files {
    requests: Sender<In>,
    pushed: u32,
    /// The viewer takes pictures copied here, and hears of files copied.
    images: Arc<AtomicBool>,
    copied: Arc<AtomicBool>,
    /// Answers and file data, for the viewer: a few at a time, so a file
    /// is read no faster than the network takes it.
    pub out: Receiver<Out>,
}

enum In {
    Text(String),
    Binary(Vec<u8>),
    /// A picture copied here, for the viewer.
    Image(u32, Vec<u8>),
    /// Files copied here, for the viewer to hear of.
    Copied(u32, Vec<String>),
}

#[derive(Deserialize)]
struct Request {
    op: String,
    #[serde(default)]
    id: u32,
    path: Option<String>,
    from: Option<String>,
    to: Option<String>,
    size: Option<u64>,
    #[serde(rename = "type")]
    kind: Option<String>,
    paths: Option<Vec<String>>,
}

/// A file being written: where it goes, and the part written so far.
struct Writing {
    to: PathBuf,
    part: PathBuf,
    file: File,
    written: u64,
    /// As the viewer said, when it knew.
    size: Option<u64>,
}

impl Files {
    /// With [clip], pictures copied at the viewer go on this computer's
    /// clipboard.
    pub fn start(clip: Option<Sender<Clip>>) -> Self {
        let (requests, rx) = channel();
        let (out, out_rx) = sync_channel(32);
        let images = Arc::new(AtomicBool::new(false));
        let copied = Arc::new(AtomicBool::new(false));
        let wants = (images.clone(), copied.clone());
        std::thread::Builder::new()
            .name("files".into())
            .spawn(move || work(rx, out, clip, &wants.0, &wants.1))
            .expect("a thread for files");
        Self { requests, pushed: PUSHED, images, copied, out: out_rx }
    }

    /// Whether the viewer hears of files copied here.
    pub fn wants_copied(&self) -> bool {
        self.copied.load(Ordering::Relaxed)
    }

    /// Files copied on this computer, for the viewer to hear of.
    pub fn push_copied(&mut self, paths: Vec<String>) {
        self.pushed = self.pushed.wrapping_add(1).max(PUSHED);
        let _ = self.requests.send(In::Copied(self.pushed, paths));
    }

    /// Whether the viewer takes pictures copied here.
    pub fn wants_images(&self) -> bool {
        self.images.load(Ordering::Relaxed)
    }

    /// A picture copied on this computer, for the viewer's clipboard.
    pub fn push_image(&mut self, png: Vec<u8>) {
        self.pushed = self.pushed.wrapping_add(1).max(PUSHED);
        let _ = self.requests.send(In::Image(self.pushed, png));
    }

    pub fn text(&self, msg: &str) {
        let _ = self.requests.send(In::Text(msg.to_owned()));
    }

    pub fn binary(&self, data: &[u8]) {
        let _ = self.requests.send(In::Binary(data.to_vec()));
    }

    /// The next thing for the viewer, if one's ready.
    pub fn next(&self) -> Option<Out> {
        match self.out.try_recv() {
            Ok(o) => Some(o),
            Err(TryRecvError::Empty | TryRecvError::Disconnected) => None,
        }
    }
}

fn work(
    requests: Receiver<In>,
    out: SyncSender<Out>,
    clip: Option<Sender<Clip>>,
    images: &AtomicBool,
    copied: &AtomicBool,
) {
    // Files are the person's at the computer, never SYSTEM's (see os.rs).
    let person = crate::os::act_as_person();
    let mut writing: HashMap<u32, Writing> = HashMap::new();
    // Pictures copied at the viewer, as they come.
    let mut clipping: HashMap<u32, Vec<u8>> = HashMap::new();
    let mut reading: HashMap<u32, Arc<AtomicBool>> = HashMap::new();
    let answer = |id: u32, mut v: Value| {
        v["id"] = json!(id);
        // A folder too long for one message goes in several.
        periscope_stream::files::answer_parts(v).into_iter().all(|part| give(&out, Out::Text(part)).is_ok())
    };
    while let Ok(msg) = requests.recv() {
        match msg {
            In::Image(id, png) => {
                let sent = answer(id, json!({ "op": "clipboard", "type": "image/png", "size": png.len() }))
                    && png.chunks(CHUNK).all(|part| {
                        let mut msg = Vec::with_capacity(4 + part.len());
                        msg.extend_from_slice(&id.to_be_bytes());
                        msg.extend_from_slice(part);
                        give(&out, Out::Binary(msg)).is_ok()
                    })
                    && answer(id, json!({ "done": true }));
                if !sent {
                    break;
                }
            }
            In::Copied(id, paths) => {
                let files: Vec<Value> = paths
                    .iter()
                    .filter_map(|p| {
                        let meta = std::fs::metadata(p).ok()?;
                        Some(json!({
                            "path": p,
                            "name": Path::new(p).file_name()?.to_string_lossy(),
                            "dir": meta.is_dir(),
                            "size": if meta.is_dir() { None } else { Some(meta.len()) },
                        }))
                    })
                    .collect();
                if !files.is_empty() && !answer(id, json!({ "op": "copied", "files": files })) {
                    break;
                }
            }
            In::Binary(data) => {
                if data.len() < 4 {
                    continue;
                }
                let id = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
                if let Some(picture) = clipping.get_mut(&id) {
                    picture.extend_from_slice(&data[4..]);
                    if picture.len() > MOST_IMAGE {
                        clipping.remove(&id);
                        answer(id, json!({ "error": "The picture is too big" }));
                    }
                    continue;
                }
                let Some(w) = writing.get_mut(&id) else { continue };
                let result = w.file.write_all(&data[4..]);
                w.written += (data.len() - 4) as u64;
                if let Err(e) = result.and_then(|()| {
                    if w.size.is_some_and(|s| w.written > s) {
                        Err(std::io::Error::other("more than the size said"))
                    } else {
                        Ok(())
                    }
                }) {
                    let w = writing.remove(&id).unwrap();
                    let _ = std::fs::remove_file(&w.part);
                    answer(id, json!({ "error": said(&e) }));
                }
            }
            In::Text(text) => {
                let Ok(r) = serde_json::from_str::<Request>(&text) else { continue };
                reading.retain(|_, stop| Arc::strong_count(stop) > 1);
                let id = r.id;
                if let Err(why) = &person {
                    answer(id, json!({ "error": why }));
                    continue;
                }
                let reply = match r.op.as_str() {
                    "home" => Ok(json!({
                        "path": home().display().to_string(),
                        "downloads": downloads().display().to_string(),
                    })),
                    "list" => need(&r.path).and_then(list),
                    "mkdir" => need(&r.path).and_then(|p| std::fs::create_dir(p).map_err(|e| said(&e))).map(ok),
                    "rename" => match (&r.from, &r.to) {
                        (Some(from), Some(to)) => rename(from, to).map(ok),
                        _ => Err("from and to are needed".into()),
                    },
                    "delete" => need(&r.path).and_then(delete).map(ok),
                    "read" => match need(&r.path).and_then(|p| open(p)) {
                        Ok((file, size)) => {
                            let stop = Arc::new(AtomicBool::new(false));
                            reading.insert(id, stop.clone());
                            if !answer(id, json!({ "size": size })) {
                                return;
                            }
                            let out = out.clone();
                            std::thread::spawn(move || send_file(id, file, out, &stop));
                            continue;
                        }
                        Err(e) => Err(e),
                    },
                    "write" => need(&r.path).and_then(|p| start_writing(p, r.size)).map(|w| {
                        writing.insert(id, w);
                        json!({ "ready": true })
                    }),
                    "clipboard" if r.kind.as_deref() == Some("image/png") => match &clip {
                        Some(_) if r.size.is_none_or(|s| s <= MOST_IMAGE as u64) => {
                            clipping.insert(id, Vec::new());
                            Ok(json!({ "ready": true }))
                        }
                        Some(_) => Err("The picture is too big".into()),
                        None => Err("This computer's clipboard can't be reached".into()),
                    },
                    "end" => match (clipping.remove(&id), writing.remove(&id)) {
                        (Some(png), _) => {
                            if let Some(c) = &clip {
                                let _ = c.send(Clip::Image(png));
                            }
                            Ok(json!({ "done": true }))
                        }
                        (None, Some(w)) => finish(w).map(|()| json!({ "done": true })),
                        (None, None) => Err("nothing is being written".into()),
                    },
                    "clipboard-images" => {
                        images.store(true, Ordering::Relaxed);
                        continue;
                    }
                    "clipboard-files" => {
                        copied.store(true, Ordering::Relaxed);
                        continue;
                    }
                    "temp" => temp_folder().map(|p| json!({ "path": p.display().to_string() })),
                    "paste" => match (&clip, r.paths.as_deref()) {
                        (Some(c), Some(paths))
                            if !paths.is_empty() && paths.iter().all(|p| Path::new(p).is_absolute() && Path::new(p).exists()) =>
                        {
                            let _ = c.send(Clip::Files(paths.to_vec()));
                            Ok(json!({ "ok": true }))
                        }
                        (None, _) => Err("This computer's clipboard can't be reached".into()),
                        _ => Err("Those files aren't there".into()),
                    },
                    "cancel" => {
                        if let Some(stop) = reading.remove(&id) {
                            stop.store(true, Ordering::Relaxed);
                        }
                        if let Some(w) = writing.remove(&id) {
                            drop(w.file);
                            let _ = std::fs::remove_file(&w.part);
                        }
                        clipping.remove(&id);
                        continue;
                    }
                    _ => continue,
                };
                let sent = match reply {
                    Ok(v) => answer(id, v),
                    Err(e) => answer(id, json!({ "error": e })),
                };
                if !sent {
                    break;
                }
            }
        }
    }
    // The viewer's gone: nothing's left half-written.
    for (_, w) in writing {
        drop(w.file);
        let _ = std::fs::remove_file(&w.part);
    }
    for (_, stop) in reading {
        stop.store(true, Ordering::Relaxed);
    }
}

fn ok(_: ()) -> Value {
    json!({ "ok": true })
}

fn need(path: &Option<String>) -> Result<&str, String> {
    path.as_deref().filter(|p| Path::new(p).is_absolute()).ok_or_else(|| "a full path is needed".into())
}

/// An error as someone reads it: "No such file or directory", without
/// the "(os error 2)".
fn said(e: &std::io::Error) -> String {
    let s = e.to_string();
    match s.find(" (os error") {
        Some(i) => s[..i].to_owned(),
        None => s,
    }
}

pub use crate::os::{downloads, home};

fn list(path: &str) -> Result<Value, String> {
    let mut entries = Vec::new();
    for e in std::fs::read_dir(path).map_err(|e| said(&e))?.flatten() {
        let Ok(meta) = e.metadata() else { continue };
        let link = meta.file_type().is_symlink();
        // A link to a folder opens as one; one to nothing stays a file.
        let target = if link { std::fs::metadata(e.path()).ok() } else { None };
        let shown = target.as_ref().unwrap_or(&meta);
        let modified = shown
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_secs());
        entries.push(json!({
            "name": e.file_name().to_string_lossy(),
            "dir": shown.is_dir(),
            "link": link,
            "size": if shown.is_dir() { None } else { Some(shown.len()) },
            "modified": modified,
        }));
    }
    Ok(json!({ "entries": entries }))
}

fn rename(from: &str, to: &str) -> Result<(), String> {
    if !Path::new(from).is_absolute() || !Path::new(to).is_absolute() {
        return Err("a full path is needed".into());
    }
    if Path::new(to).symlink_metadata().is_ok() {
        return Err("Something by that name is already there".into());
    }
    std::fs::rename(from, to).map_err(|e| said(&e))
}

fn delete(path: &str) -> Result<(), String> {
    let meta = std::fs::symlink_metadata(path).map_err(|e| said(&e))?;
    // A link goes, never what it points at.
    if meta.is_dir() {
        std::fs::remove_dir_all(path)
    } else {
        std::fs::remove_file(path)
    }
    .map_err(|e| said(&e))
}

fn open(path: &str) -> Result<(File, u64), String> {
    let file = File::open(path).map_err(|e| said(&e))?;
    let meta = file.metadata().map_err(|e| said(&e))?;
    if meta.is_dir() {
        return Err("That's a folder".into());
    }
    Ok((file, meta.len()))
}

fn send_file(id: u32, mut file: File, out: SyncSender<Out>, stop: &AtomicBool) {
    let mut buf = vec![0u8; CHUNK];
    loop {
        if stop.load(Ordering::Relaxed) {
            return;
        }
        match file.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                let mut msg = Vec::with_capacity(4 + n);
                msg.extend_from_slice(&id.to_be_bytes());
                msg.extend_from_slice(&buf[..n]);
                if give(&out, Out::Binary(msg)).is_err() {
                    return;
                }
            }
            Err(e) => {
                let _ = give(&out, Out::Text(json!({ "id": id, "error": said(&e) }).to_string()));
                return;
            }
        }
    }
    let _ = give(&out, Out::Text(json!({ "id": id, "done": true }).to_string()));
}

/// A new folder for files sent to paste, in the agent's cache; ones from
/// more than a day ago go (they're pasted long since).
fn temp_folder() -> Result<PathBuf, String> {
    let base = crate::os::cache_dir().join("sent");
    if let Ok(old) = std::fs::read_dir(&base) {
        for e in old.flatten() {
            let stale = e
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age.as_secs() > 86_400);
            if stale {
                let _ = std::fs::remove_dir_all(e.path());
            }
        }
    }
    let mut id = [0u8; 6];
    let _ = getrandom::getrandom(&mut id);
    let name: String = id.iter().map(|b| format!("{b:02x}")).collect();
    let dir = base.join(name);
    std::fs::create_dir_all(&dir).map_err(|e| said(&e))?;
    Ok(dir)
}

fn start_writing(path: &str, size: Option<u64>) -> Result<Writing, String> {
    let to = PathBuf::from(path);
    let dir = to.parent().ok_or("a full path is needed")?;
    // A folder sent whole: its folders made as they come.
    std::fs::create_dir_all(dir).map_err(|e| said(&e))?;
    let name = to.file_name().ok_or("a file name is needed")?.to_string_lossy();
    if to.is_dir() {
        return Err("A folder by that name is already there".into());
    }
    let part = dir.join(format!(".{name}.periscope-part"));
    let file = File::create(&part).map_err(|e| said(&e))?;
    Ok(Writing { to, part, file, written: 0, size })
}

fn finish(mut w: Writing) -> Result<(), String> {
    let result = if let Some(size) = w.size.filter(|s| *s != w.written) {
        Err(format!("Only {} of {size} bytes came", w.written))
    } else {
        w.file.flush().and_then(|()| w.file.sync_all()).map_err(|e| said(&e))
    };
    drop(w.file);
    match result.and_then(|()| std::fs::rename(&w.part, &w.to).map_err(|e| said(&e))) {
        Ok(()) => Ok(()),
        Err(e) => {
            let _ = std::fs::remove_file(&w.part);
            Err(e)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    fn wait(files: &Files) -> Out {
        let until = Instant::now() + Duration::from_secs(5);
        loop {
            if let Some(o) = files.next() {
                return o;
            }
            assert!(Instant::now() < until, "no answer");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    fn answer(files: &Files) -> Value {
        match wait(files) {
            Out::Text(t) => serde_json::from_str(&t).unwrap(),
            Out::Binary(_) => panic!("binary where an answer was due"),
        }
    }

    #[test]
    fn a_folder_too_long_for_one_message_comes_in_parts() {
        let dir = std::env::temp_dir().join(format!("periscope-files-big-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        for i in 0..4000 {
            std::fs::write(dir.join(format!("IMG_{i:06}_a_longish_photo_name.jpg")), b"").unwrap();
        }
        let files = Files::start(None);
        files.text(&json!({"op":"list","id":3,"path":dir}).to_string());
        let mut names = 0;
        loop {
            let part = answer(&files);
            assert_eq!(part["id"], 3);
            assert!(part.to_string().len() <= periscope_stream::files::ANSWER_MOST);
            names += part["entries"].as_array().unwrap().len();
            if part["more"] != true {
                break;
            }
        }
        assert_eq!(names, 4000);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_file_goes_there_and_back() {
        let dir = std::env::temp_dir().join(format!("periscope-files-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let (clip, clipped) = channel();
        let mut files = Files::start(Some(clip));
        let path = dir.join("hello.bin");
        let data: Vec<u8> = (0..150_000u32).map(|i| (i % 251) as u8).collect();

        files.text(&json!({"op":"write","id":7,"path":path,"size":data.len()}).to_string());
        assert_eq!(answer(&files), json!({"id":7,"ready":true}));
        for chunk in data.chunks(CHUNK) {
            let mut msg = 7u32.to_be_bytes().to_vec();
            msg.extend_from_slice(chunk);
            files.binary(&msg);
        }
        // Not there under its name until it's whole.
        assert!(!path.exists());
        files.text(r#"{"op":"end","id":7}"#);
        assert_eq!(answer(&files), json!({"id":7,"done":true}));
        assert_eq!(std::fs::read(&path).unwrap(), data);

        files.text(&json!({"op":"list","id":8,"path":dir}).to_string());
        let list = answer(&files);
        assert_eq!(list["entries"][0]["name"], "hello.bin");
        assert_eq!(list["entries"][0]["size"], 150_000);

        files.text(&json!({"op":"read","id":9,"path":path}).to_string());
        assert_eq!(answer(&files), json!({"id":9,"size":150_000}));
        let mut back = Vec::new();
        loop {
            match wait(&files) {
                Out::Binary(b) => {
                    assert_eq!(&b[..4], &9u32.to_be_bytes());
                    back.extend_from_slice(&b[4..]);
                }
                Out::Text(t) => {
                    assert_eq!(serde_json::from_str::<Value>(&t).unwrap(), json!({"id":9,"done":true}));
                    break;
                }
            }
        }
        assert_eq!(back, data);

        // A write cut short leaves nothing behind.
        let other = dir.join("cut.bin");
        files.text(&json!({"op":"write","id":10,"path":other,"size":10}).to_string());
        answer(&files);
        files.binary(&[0, 0, 0, 10, 1, 2, 3]);
        files.text(r#"{"op":"end","id":10}"#);
        assert!(answer(&files)["error"].as_str().unwrap().contains("Only 3 of 10"));
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1);

        files.text(&json!({"op":"rename","id":11,"from":path,"to":dir.join("renamed.bin")}).to_string());
        assert_eq!(answer(&files), json!({"id":11,"ok":true}));
        files.text(&json!({"op":"delete","id":12,"path":dir}).to_string());
        assert_eq!(answer(&files), json!({"id":12,"ok":true}));
        assert!(!dir.exists());
        files.text(r#"{"op":"list","id":13,"path":"relative/path"}"#);
        assert!(answer(&files)["error"].is_string());

        // A picture copied at the viewer, onto this computer's clipboard.
        let png: Vec<u8> = (0..100_000u32).map(|i| (i % 7) as u8).collect();
        files.text(&json!({"op":"clipboard","id":14,"type":"image/png","size":png.len()}).to_string());
        assert_eq!(answer(&files), json!({"id":14,"ready":true}));
        for part in png.chunks(CHUNK) {
            let mut msg = 14u32.to_be_bytes().to_vec();
            msg.extend_from_slice(part);
            files.binary(&msg);
        }
        files.text(r#"{"op":"end","id":14}"#);
        assert_eq!(answer(&files), json!({"id":14,"done":true}));
        assert_eq!(clipped.recv_timeout(Duration::from_secs(1)).unwrap(), Clip::Image(png.clone()));

        // And one copied here, to a viewer that takes them.
        assert!(!files.wants_images());
        files.text(r#"{"op":"clipboard-images"}"#);
        files.text(r#"{"op":"home","id":15}"#);
        answer(&files);
        assert!(files.wants_images());
        files.push_image(png.clone());
        let first = answer(&files);
        assert_eq!(first["op"], "clipboard");
        assert!(first["id"].as_u64().unwrap() > u64::from(PUSHED));
        let mut back = Vec::new();
        loop {
            match wait(&files) {
                Out::Binary(b) => back.extend_from_slice(&b[4..]),
                Out::Text(t) => {
                    assert_eq!(serde_json::from_str::<Value>(&t).unwrap()["done"], true);
                    break;
                }
            }
        }
        assert_eq!(back, png);

        // Files sent to paste: a folder of their own, written to (folders
        // made as they come), then onto the clipboard.
        files.text(r#"{"op":"temp","id":16}"#);
        let temp = answer(&files)["path"].as_str().unwrap().to_owned();
        let inner = format!("{temp}/Folder/inside.txt");
        files.text(&json!({"op":"write","id":17,"path":inner,"size":2}).to_string());
        answer(&files);
        files.binary(&[0, 0, 0, 17, b'h', b'i']);
        files.text(r#"{"op":"end","id":17}"#);
        assert_eq!(answer(&files)["done"], true);
        files.text(&json!({"op":"paste","id":18,"paths":[format!("{temp}/Folder")]}).to_string());
        assert_eq!(answer(&files)["ok"], true);
        assert_eq!(clipped.recv_timeout(Duration::from_secs(1)).unwrap(), Clip::Files(vec![format!("{temp}/Folder")]));
        files.text(r#"{"op":"paste","id":19,"paths":["/no/such/file"]}"#);
        assert!(answer(&files)["error"].is_string());

        // Files copied here, told to a viewer that asked.
        assert!(!files.wants_copied());
        files.text(r#"{"op":"clipboard-files"}"#);
        files.text(r#"{"op":"home","id":20}"#);
        answer(&files);
        files.push_copied(vec![inner.clone(), format!("{temp}/Folder")]);
        let told = answer(&files);
        assert_eq!(told["op"], "copied");
        assert_eq!(told["files"][0]["name"], "inside.txt");
        assert_eq!(told["files"][0]["size"], 2);
        assert_eq!(told["files"][1]["dir"], true);
        let _ = std::fs::remove_dir_all(&temp);
    }
}

/// Out to the viewer, and the loop sending it woken (a request waits on
/// each answer).
fn give(out: &SyncSender<Out>, o: Out) -> Result<(), std::sync::mpsc::SendError<Out>> {
    let sent = out.send(o);
    crate::serve::ring();
    sent
}
