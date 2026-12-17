//! Files for a Get Help session: the agent's protocol (see the agent's
//! files.rs, which the viewers already speak), kept to what the person
//! here shares ([Scope]): Periscope's own folder, where [RECEIVED] holds
//! what the helper sends and [SHARED] what the person picked; or the
//! phone's storage, read only or to change too. Nothing outside the root
//! can be named, read or written.
//!
//! The viewer asks in JSON with an id of its choosing, answered with the
//! same id: home, list, mkdir, rename, delete, read (then the file in
//! binary messages: the id, 4 bytes big-endian, and up to [CHUNK] bytes),
//! write (then the viewer's binary messages and "end"), and cancel. A file
//! is written beside its place and moved there once whole. The person here
//! sees each file on its way ([Shelf::transfers]) and can stop it
//! ([Shelf::stop]): the helper is told, as for any file that fails.

use std::collections::{HashMap, HashSet, VecDeque};
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::UNIX_EPOCH;

use serde::Deserialize;
use serde_json::{Value, json};

/// The most file bytes in one message, as the agent's.
pub const CHUNK: usize = 60 * 1024;

/// Where the helper's files land.
pub const RECEIVED: &str = "Received";
/// What the person here shares.
pub const SHARED: &str = "Shared";

/// What a helper made where the rest is read only (files sent, folders
/// made), theirs to change; and their folders sent whole that landed beside
/// one of the person's by the same name. Kept by the session across the
/// helper's connections.
///
/// Also where the person's own numbers for files on their way come from
/// ([Transfer::id]): one count for the session, as the helper's own ids
/// start again with each connection.
#[derive(Default)]
pub struct Made {
    paths: HashSet<PathBuf>,
    landed: HashMap<PathBuf, PathBuf>,
    transfers: u32,
}

/// [Made], shared with the session that keeps it.
pub type Remembered = Arc<Mutex<Made>>;

/// Said when the helper may look, not change.
const LOOK_ONLY: &str = "They can look here, not change anything";
/// Said to the helper of a file the person here stopped, with
/// `"stopped": true` so a viewer can show it as stopped, not failed.
pub const STOPPED: &str = "They stopped this transfer";

/// A file on its way, for the person here to see and stop.
#[derive(Clone, Debug, PartialEq)]
pub struct Transfer {
    /// Its number in this session (not the helper's id, which a new
    /// connection uses again), which [Shelf::stop] takes.
    pub id: u32,
    pub path: PathBuf,
    /// The helper sending it here (else fetching it from here).
    pub incoming: bool,
    pub done: u64,
    pub size: Option<u64>,
}

/// What goes back to the viewer.
#[derive(Debug, PartialEq)]
pub enum Out {
    Text(String),
    Binary(Vec<u8>),
}

#[derive(Deserialize)]
struct Request {
    op: String,
    id: u32,
    path: Option<String>,
    from: Option<String>,
    to: Option<String>,
    size: Option<u64>,
}

/// What the helper may reach.
#[derive(Clone, Debug, PartialEq)]
pub struct Scope {
    /// Everything reachable is under it.
    pub root: PathBuf,
    /// Where files sent (and dropped on the picture) go. Read only, the
    /// helper may still make files and folders here, and change only what
    /// they made: what was already there stays as it was.
    pub received: PathBuf,
    /// The person's picked files, if they're in a folder of their own.
    pub shared: Option<PathBuf>,
    /// Whether anything outside [received] may be changed (written,
    /// renamed, deleted, folders made).
    pub writable: bool,
}

impl Scope {
    /// Periscope's own folder [dir]: its Received and Shared.
    pub fn own(dir: PathBuf) -> Self {
        Self { received: dir.join(RECEIVED), shared: Some(dir.join(SHARED)), root: dir, writable: false }
    }
}

struct Reading {
    id: u32,
    /// Its number for the person ([Transfer::id]).
    key: u32,
    file: File,
    path: PathBuf,
    size: u64,
    sent: u64,
}

struct Writing {
    key: u32,
    to: PathBuf,
    part: PathBuf,
    file: File,
    written: u64,
    size: Option<u64>,
}

/// One viewer's files: its reads and writes under way.
pub struct Shelf {
    root: PathBuf,
    drop_to: PathBuf,
    shared: Option<PathBuf>,
    writable: bool,
    /// Reads under way, sent in turn as there's room.
    reading: VecDeque<Reading>,
    writing: HashMap<u32, Writing>,
    /// Files the helper finished sending, and started fetching (by
    /// [Transfer::id]), not yet told.
    received: Vec<PathBuf>,
    fetched: Vec<(u32, PathBuf)>,
    /// What the helper made in [drop_to] this session, kept across their
    /// connections (see [Made]).
    made: Remembered,
    /// The rest of an answer too long for one message, sent before any
    /// file's next piece.
    more: VecDeque<Out>,
}

impl Shelf {
    /// What [scope] lets the helper reach, its folders made if need be.
    pub fn new(scope: &Scope) -> std::io::Result<Self> {
        std::fs::create_dir_all(&scope.received)?;
        if let Some(shared) = &scope.shared {
            std::fs::create_dir_all(shared)?;
        }
        let root = scope.root.canonicalize()?;
        let drop_to = scope.received.canonicalize()?;
        let shared = scope.shared.as_ref().map(|s| s.canonicalize()).transpose()?;
        if !drop_to.starts_with(&root) || shared.as_ref().is_some_and(|s| !s.starts_with(&root)) {
            return Err(std::io::Error::other("the folders aren't inside the root"));
        }
        Ok(Self {
            root,
            drop_to,
            shared,
            writable: scope.writable,
            reading: VecDeque::new(),
            writing: HashMap::new(),
            received: Vec::new(),
            fetched: Vec::new(),
            made: Remembered::default(),
            more: VecDeque::new(),
        })
    }

    /// As [new], with what the helper made kept from before (a connection
    /// made again, the scope changed): theirs still.
    pub fn sharing(scope: &Scope, made: Remembered) -> std::io::Result<Self> {
        let mut shelf = Self::new(scope)?;
        shelf.made = made;
        Ok(shelf)
    }

    fn made(&self) -> MutexGuard<'_, Made> {
        self.made.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    /// Whether [path] may be changed (renamed, deleted, written over):
    /// anything when it's writable, else only what the helper made.
    fn changeable(&self, path: &Path) -> Result<(), String> {
        if self.writable || self.theirs(path) {
            Ok(())
        } else {
            Err(LOOK_ONLY.into())
        }
    }

    /// Whether [path], not there yet, may be made: anywhere when it's
    /// writable, else in [drop_to] or in something the helper made there.
    fn makeable(&self, path: &Path) -> Result<(), String> {
        if self.writable {
            return Ok(());
        }
        for at in path.ancestors().skip(1) {
            if !at.starts_with(&self.drop_to) {
                break;
            }
            if at == self.drop_to || self.made().paths.contains(at) {
                return Ok(());
            }
            // The person's own folder: theirs, not the helper's.
            if at.symlink_metadata().is_ok() {
                break;
            }
        }
        Err(LOOK_ONLY.into())
    }

    /// Whether the helper made [path], or the folder it's in.
    fn theirs(&self, path: &Path) -> bool {
        let made = self.made();
        path.starts_with(&self.drop_to) && path != self.drop_to && path.ancestors().any(|a| made.paths.contains(a))
    }

    /// [path] and everything under it no longer the helper's (gone).
    fn forget(&mut self, path: &Path) {
        let mut made = self.made();
        made.paths.retain(|m| !m.starts_with(path));
        made.landed.retain(|_, to| !to.starts_with(path));
    }

    /// The root and its own folders, which stay, whatever the case of
    /// their names (a phone's storage ignores it).
    fn kept(&self, path: &Path) -> bool {
        let same = |a: &Path| a.to_string_lossy().eq_ignore_ascii_case(&path.to_string_lossy());
        same(&self.root) || same(&self.drop_to) || self.shared.as_deref().is_some_and(same)
    }

    /// A file of a folder sent whole, the folder named as one of the
    /// person's own in [drop_to]: the helper's lands beside it ("Documents
    /// (2)"), every file of it there, rather than in theirs.
    fn beside(&self, to: PathBuf) -> PathBuf {
        let Ok(rest) = to.strip_prefix(&self.drop_to) else { return to };
        let mut parts = rest.components();
        let (Some(Component::Normal(top)), Some(_)) = (parts.next(), parts.clone().next()) else { return to };
        let folder = self.drop_to.join(top);
        let landed = {
            let mut made = self.made();
            if let Some(at) = made.landed.get(&folder) {
                at.clone()
            } else if folder.symlink_metadata().is_err() || made.paths.contains(&folder) {
                return to;
            } else {
                let name = top.to_string_lossy().into_owned();
                let at = (2..).map(|n| self.drop_to.join(format!("{name} ({n})"))).find(|p| p.symlink_metadata().is_err()).unwrap_or(folder.clone());
                made.landed.insert(folder.clone(), at.clone());
                at
            }
        };
        landed.join(parts.as_path())
    }

    /// Where a file sent to [to] goes: there, or beside it ("name (2).ext")
    /// when the person's own file has that name and isn't the helper's to
    /// replace.
    fn landing(&self, to: PathBuf) -> PathBuf {
        if self.writable {
            return to;
        }
        let to = self.beside(to);
        if to.symlink_metadata().is_err() || self.theirs(&to) {
            return to;
        }
        let (Some(dir), Some(stem)) = (to.parent(), to.file_stem().map(|s| s.to_string_lossy().into_owned())) else { return to };
        let ext = to.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
        (2..)
            .map(|n| dir.join(format!("{stem} ({n}){ext}")))
            .find(|p| p.symlink_metadata().is_err())
            .unwrap_or(to)
    }

    /// A request from the viewer; what to answer (nothing for a cancel).
    pub fn text(&mut self, text: &str) -> Option<Out> {
        let r: Request = serde_json::from_str(text).ok()?;
        let id = r.id;
        let reply = match r.op.as_str() {
            "home" => Ok(json!({
                "path": self.root.display().to_string(),
                "downloads": self.drop_to.display().to_string(),
            })),
            "list" => self.inside(&r.path).and_then(|p| list(&p)),
            "mkdir" => match self.inside(&r.path) {
                Ok(p) => self.makeable(&p).and_then(|()| std::fs::create_dir(&p).map_err(|e| said(&e))).map(|()| {
                    self.made().paths.insert(p);
                    ok(())
                }),
                Err(e) => Err(e),
            },
            "rename" => match (self.inside(&r.from), self.inside(&r.to)) {
                (Ok(from), Ok(_)) if self.kept(&from) => Err("That folder stays".into()),
                (Ok(from), Ok(to)) => self.changeable(&from).and(self.makeable(&to)).and_then(|()| rename(&from, &to)).map(|()| {
                    // Still theirs, by its new name.
                    if !self.writable {
                        let moved: Vec<PathBuf> = self.made().paths.iter().filter(|m| m.starts_with(&from)).cloned().collect();
                        self.forget(&from);
                        let mut made = self.made();
                        made.paths.extend(moved.iter().filter_map(|m| m.strip_prefix(&from).ok().map(|rest| to.join(rest))));
                        made.paths.insert(to);
                    }
                    ok(())
                }),
                (Err(e), _) | (_, Err(e)) => Err(e),
            },
            "delete" => match self.inside(&r.path) {
                Ok(p) if self.kept(&p) => Err("That folder stays".into()),
                Ok(p) => self.changeable(&p).and_then(|()| delete(&p)).map(|()| {
                    self.forget(&p);
                    ok(())
                }),
                Err(e) => Err(e),
            },
            "read" => match self.inside(&r.path).and_then(|p| open(&p).map(|(f, size)| (f, size, p))) {
                Ok((file, size, path)) => {
                    // Told as it starts, so the person sees it whether or
                    // not it's finished.
                    let key = self.next_key();
                    self.fetched.push((key, path.clone()));
                    self.reading.push_back(Reading { id, key, file, path, size, sent: 0 });
                    Ok(json!({ "size": size }))
                }
                Err(e) => Err(e),
            },
            "write" => match self.inside(&r.path) {
                Ok(p) if self.kept(&p) => Err("That folder stays".into()),
                Ok(p) => {
                    let p = self.landing(p);
                    let allowed = if p.symlink_metadata().is_ok() { self.changeable(&p) } else { self.makeable(&p) };
                    allowed.and_then(|()| start_writing(&p, r.size)).map(|(mut w, folders)| {
                        w.key = self.next_key();
                        if !self.writable {
                            self.made().paths.extend(folders);
                        }
                        self.writing.insert(id, w);
                        json!({ "ready": true })
                    })
                }
                Err(e) => Err(e),
            },
            "end" => match self.writing.remove(&id) {
                Some(w) => {
                    let to = w.to.clone();
                    finish(w).map(|()| {
                        if !self.writable {
                            self.made().paths.insert(to.clone());
                        }
                        self.received.push(to);
                        json!({ "done": true })
                    })
                }
                None => Err("nothing is being written".into()),
            },
            "cancel" => {
                self.reading.retain(|r| r.id != id);
                if let Some(w) = self.writing.remove(&id) {
                    drop(w.file);
                    let _ = std::fs::remove_file(&w.part);
                }
                return None;
            }
            // Asked of a computer's clipboard (a phone's isn't shared), or
            // its printer (a phone has none).
            "clipboard-images" | "clipboard-files" | "printing" => return None,
            _ => Err("That isn't something a phone does".into()),
        };
        // A folder too long for one message goes in several.
        let mut parts = match reply {
            Ok(mut v) => {
                v["id"] = json!(id);
                crate::files::answer_parts(v).into_iter().map(Out::Text).collect::<VecDeque<_>>()
            }
            Err(e) => VecDeque::from([answer(id, Err(e))]),
        };
        let first = parts.pop_front();
        self.more.extend(parts);
        first
    }

    /// A piece of a file the viewer sends; an answer if it went wrong.
    pub fn binary(&mut self, data: &[u8]) -> Option<Out> {
        if data.len() < 4 {
            return None;
        }
        let id = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
        let w = self.writing.get_mut(&id)?;
        let result = w.file.write_all(&data[4..]);
        w.written += (data.len() - 4) as u64;
        let failed = match result {
            Err(e) => Some(said(&e)),
            Ok(()) if w.size.is_some_and(|s| w.written > s) => Some("more than the size said".to_owned()),
            Ok(()) => None,
        };
        let why = failed?;
        let w = self.writing.remove(&id)?;
        drop(w.file);
        let _ = std::fs::remove_file(&w.part);
        Some(answer(id, Err(why)))
    }

    /// The next piece of a file being read (each read in turn), its end,
    /// or nothing while none is.
    pub fn next_chunk(&mut self) -> Option<Out> {
        if let Some(out) = self.more.pop_front() {
            return Some(out);
        }
        let mut r = self.reading.pop_front()?;
        let mut buf = vec![0u8; 4 + CHUNK];
        buf[..4].copy_from_slice(&r.id.to_be_bytes());
        match r.file.read(&mut buf[4..]) {
            Ok(0) => Some(answer(r.id, Ok(json!({ "done": true })))),
            Ok(n) => {
                buf.truncate(4 + n);
                r.sent += n as u64;
                // The next read gets the next turn.
                self.reading.push_back(r);
                Some(Out::Binary(buf))
            }
            Err(e) => Some(answer(r.id, Err(said(&e)))),
        }
    }

    /// The files on their way now, in the order the helper started them.
    pub fn transfers(&self) -> Vec<Transfer> {
        let mut all: Vec<Transfer> = self
            .reading
            .iter()
            .map(|r| Transfer { id: r.key, path: r.path.clone(), incoming: false, done: r.sent, size: Some(r.size) })
            .chain(self.writing.values().map(|w| Transfer { id: w.key, path: w.to.clone(), incoming: true, done: w.written, size: w.size }))
            .collect();
        all.sort_by_key(|t| t.id);
        all
    }

    /// The person here stops [key] ([Transfer::id]): nothing more of it is
    /// read, what came of it is gone; what to tell the helper (nothing when
    /// it had already ended).
    pub fn stop(&mut self, key: u32) -> Option<Out> {
        let id = if let Some(at) = self.reading.iter().position(|r| r.key == key) {
            self.reading.remove(at)?.id
        } else {
            let id = *self.writing.iter().find(|(_, w)| w.key == key)?.0;
            let w = self.writing.remove(&id)?;
            drop(w.file);
            let _ = std::fs::remove_file(&w.part);
            id
        };
        Some(Out::Text(json!({ "id": id, "error": STOPPED, "stopped": true }).to_string()))
    }

    fn next_key(&self) -> u32 {
        let mut made = self.made();
        made.transfers += 1;
        made.transfers
    }

    /// Whether a file is being read, or an answer's rest is to send.
    pub fn reading(&self) -> bool {
        !self.reading.is_empty() || !self.more.is_empty()
    }

    /// Files the helper finished sending since last asked.
    pub fn take_received(&mut self) -> Vec<PathBuf> {
        std::mem::take(&mut self.received)
    }

    /// Files the helper started fetching since last asked, by
    /// [Transfer::id].
    pub fn take_fetched(&mut self) -> Vec<(u32, PathBuf)> {
        std::mem::take(&mut self.fetched)
    }

    /// [path] as one inside the folder: whole, with no way out of it.
    fn inside(&self, path: &Option<String>) -> Result<PathBuf, String> {
        let p = path.as_deref().map(Path::new).filter(|p| p.is_absolute()).ok_or("a full path is needed")?;
        let mut clean = PathBuf::new();
        for c in p.components() {
            match c {
                Component::RootDir | Component::Prefix(_) => clean.push(c.as_os_str()),
                Component::Normal(n) => clean.push(n),
                Component::CurDir => {}
                Component::ParentDir => return Err("That isn't here".into()),
            }
        }
        if !clean.starts_with(&self.root) {
            return Err("That isn't here".into());
        }
        Ok(clean)
    }
}

impl Drop for Shelf {
    /// The viewer's gone: nothing's left half-written.
    fn drop(&mut self) {
        for (_, w) in self.writing.drain() {
            drop(w.file);
            let _ = std::fs::remove_file(&w.part);
        }
    }
}

fn answer(id: u32, reply: Result<Value, String>) -> Out {
    let mut v = match reply {
        Ok(v) => v,
        Err(e) => json!({ "error": e }),
    };
    v["id"] = json!(id);
    Out::Text(v.to_string())
}

fn ok(_: ()) -> Value {
    json!({ "ok": true })
}

/// An error as someone reads it, without the "(os error 2)".
fn said(e: &std::io::Error) -> String {
    let s = e.to_string();
    match s.find(" (os error") {
        Some(i) => s[..i].to_owned(),
        None => s,
    }
}

/// The one name a file on its way is written under, beside its place, on
/// every side (the agent, a phone being helped, SFTP from the app and the
/// web console): hidden where a leading dot hides it, and left out of every
/// listing ([is_part]).
pub fn part_name(name: &str) -> String {
    format!(".{name}.periscope-part")
}

/// Whether [name] is a file still on its way ([part_name]; the app's SFTP
/// once wrote them without the dot).
pub fn is_part(name: &str) -> bool {
    name.ends_with(".periscope-part")
}

fn list(path: &Path) -> Result<Value, String> {
    let mut entries = Vec::new();
    for e in std::fs::read_dir(path).map_err(|e| said(&e))?.flatten() {
        let Ok(meta) = e.metadata() else { continue };
        let name = e.file_name().to_string_lossy().into_owned();
        // A file still coming in isn't one yet.
        if is_part(&name) {
            continue;
        }
        let modified = meta.modified().ok().and_then(|t| t.duration_since(UNIX_EPOCH).ok()).map(|d| d.as_secs());
        entries.push(json!({
            "name": name,
            "dir": meta.is_dir(),
            "link": meta.file_type().is_symlink(),
            "size": if meta.is_dir() { None } else { Some(meta.len()) },
            "modified": modified,
        }));
    }
    Ok(json!({ "entries": entries }))
}

fn rename(from: &Path, to: &Path) -> Result<(), String> {
    if to.symlink_metadata().is_ok() {
        return Err("Something by that name is already there".into());
    }
    std::fs::rename(from, to).map_err(|e| said(&e))
}

fn delete(path: &Path) -> Result<(), String> {
    let meta = std::fs::symlink_metadata(path).map_err(|e| said(&e))?;
    if meta.is_dir() { std::fs::remove_dir_all(path) } else { std::fs::remove_file(path) }.map_err(|e| said(&e))
}

fn open(path: &Path) -> Result<(File, u64), String> {
    let file = File::open(path).map_err(|e| said(&e))?;
    let meta = file.metadata().map_err(|e| said(&e))?;
    if meta.is_dir() {
        return Err("That's a folder".into());
    }
    Ok((file, meta.len()))
}

/// A file started at [to], and the folders made for it.
fn start_writing(to: &Path, size: Option<u64>) -> Result<(Writing, Vec<PathBuf>), String> {
    let dir = to.parent().ok_or("a full path is needed")?;
    // A folder sent whole: its folders made as they come.
    let folders: Vec<PathBuf> = dir.ancestors().take_while(|a| a.symlink_metadata().is_err()).map(Path::to_path_buf).collect();
    std::fs::create_dir_all(dir).map_err(|e| said(&e))?;
    let name = to.file_name().ok_or("a file name is needed")?.to_string_lossy();
    if to.is_dir() {
        return Err("A folder by that name is already there".into());
    }
    let part = dir.join(part_name(&name));
    let file = File::create(&part).map_err(|e| said(&e))?;
    Ok((Writing { key: 0, to: to.to_owned(), part, file, written: 0, size }, folders))
}

fn finish(mut w: Writing) -> Result<(), String> {
    let result = match w.size.filter(|s| *s != w.written) {
        Some(size) => Err(format!("Only {} of {size} bytes came", w.written)),
        None => w.file.flush().and_then(|()| w.file.sync_all()).map_err(|e| said(&e)),
    };
    drop(w.file);
    match result {
        Ok(()) => std::fs::rename(&w.part, &w.to).map_err(|e| {
            let _ = std::fs::remove_file(&w.part);
            said(&e)
        }),
        Err(e) => {
            let _ = std::fs::remove_file(&w.part);
            Err(e)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn shelf() -> (Shelf, PathBuf) {
        let dir = std::env::temp_dir().join(format!("periscope-shelf-{}-{}", std::process::id(), rand_suffix()));
        let s = Shelf::new(&Scope::own(dir.clone())).unwrap();
        let root = dir.canonicalize().unwrap();
        (s, root)
    }

    fn rand_suffix() -> u64 {
        use std::sync::atomic::{AtomicU64, Ordering};
        static N: AtomicU64 = AtomicU64::new(0);
        N.fetch_add(1, Ordering::Relaxed)
    }

    fn reply(o: Option<Out>) -> Value {
        match o {
            Some(Out::Text(t)) => serde_json::from_str(&t).unwrap(),
            other => panic!("not an answer: {other:?}"),
        }
    }

    fn chunk(id: u32, bytes: &[u8]) -> Vec<u8> {
        let mut m = id.to_be_bytes().to_vec();
        m.extend_from_slice(bytes);
        m
    }

    #[test]
    fn home_is_the_folder_and_files_dropped_go_to_received() {
        let (mut s, root) = shelf();
        let r = reply(s.text(r#"{"op":"home","id":1}"#));
        assert_eq!(r["id"], 1);
        assert_eq!(r["path"], root.display().to_string());
        assert_eq!(r["downloads"], root.join(RECEIVED).display().to_string());
        let names: Vec<String> = reply(s.text(&format!(r#"{{"op":"list","id":2,"path":"{}"}}"#, root.display())))["entries"]
            .as_array()
            .unwrap()
            .iter()
            .map(|e| e["name"].as_str().unwrap().to_owned())
            .collect();
        assert!(names.contains(&RECEIVED.to_owned()) && names.contains(&SHARED.to_owned()));
    }

    #[test]
    fn a_file_sent_lands_whole_and_is_told() {
        let (mut s, root) = shelf();
        let to = root.join(RECEIVED).join("note.txt");
        let r = reply(s.text(&format!(r#"{{"op":"write","id":7,"path":"{}","size":5}}"#, to.display())));
        assert_eq!(r["ready"], true);
        assert_eq!(s.binary(&chunk(7, b"hel")), None);
        assert_eq!(s.binary(&chunk(7, b"lo")), None);
        // Not there until it's whole.
        assert!(!to.exists());
        let r = reply(s.text(r#"{"op":"end","id":7}"#));
        assert_eq!(r["done"], true);
        assert_eq!(std::fs::read(&to).unwrap(), b"hello");
        assert_eq!(s.take_received(), vec![to]);
        assert!(s.take_received().is_empty());
    }

    #[test]
    fn a_file_cut_short_or_too_long_leaves_nothing() {
        let (mut s, root) = shelf();
        let to = root.join(RECEIVED).join("a.bin");
        reply(s.text(&format!(r#"{{"op":"write","id":1,"path":"{}","size":10}}"#, to.display())));
        s.binary(&chunk(1, b"abc"));
        let r = reply(s.text(r#"{"op":"end","id":1}"#));
        assert!(r["error"].as_str().unwrap().contains("Only 3 of 10"));
        reply(s.text(&format!(r#"{{"op":"write","id":2,"path":"{}","size":2}}"#, to.display())));
        let r = reply(s.binary(&chunk(2, b"abc")));
        assert!(r["error"].is_string());
        assert!(!to.exists());
        assert_eq!(std::fs::read_dir(root.join(RECEIVED)).unwrap().count(), 0);
    }

    #[test]
    fn a_shared_file_is_read_in_pieces_then_done() {
        let (mut s, root) = shelf();
        let from = root.join(SHARED).join("big.bin");
        let data: Vec<u8> = (0..(CHUNK + 10)).map(|i| i as u8).collect();
        std::fs::write(&from, &data).unwrap();
        let r = reply(s.text(&format!(r#"{{"op":"read","id":3,"path":"{}"}}"#, from.display())));
        assert_eq!(r["size"], CHUNK as u64 + 10);
        let mut got = Vec::new();
        while let Some(o) = s.next_chunk() {
            match o {
                Out::Binary(b) => {
                    assert_eq!(&b[..4], &3u32.to_be_bytes());
                    got.extend_from_slice(&b[4..]);
                }
                Out::Text(t) => {
                    assert_eq!(serde_json::from_str::<Value>(&t).unwrap()["done"], true);
                    break;
                }
            }
        }
        assert_eq!(got, data);
        assert!(!s.reading());
    }

    #[test]
    fn nothing_outside_the_folder_can_be_named() {
        let (mut s, root) = shelf();
        for path in ["/etc/passwd", &format!("{}/../outside", root.display()), "relative/path"] {
            let r = reply(s.text(&format!(r#"{{"op":"read","id":1,"path":"{path}"}}"#)));
            assert!(r["error"].is_string(), "{path}");
            let r = reply(s.text(&format!(r#"{{"op":"write","id":2,"path":"{path}"}}"#)));
            assert!(r["error"].is_string(), "{path}");
        }
        // Its own two folders stay.
        let r = reply(s.text(&format!(r#"{{"op":"delete","id":4,"path":"{}"}}"#, root.join(SHARED).display())));
        assert!(r["error"].is_string());
        assert!(root.join(SHARED).is_dir());
    }

    #[test]
    fn a_cancel_stops_a_read_and_a_write() {
        let (mut s, root) = shelf();
        std::fs::write(root.join(SHARED).join("x"), b"data").unwrap();
        reply(s.text(&format!(r#"{{"op":"read","id":5,"path":"{}"}}"#, root.join(SHARED).join("x").display())));
        assert_eq!(s.text(r#"{"op":"cancel","id":5}"#), None);
        assert_eq!(s.next_chunk(), None);
        let to = root.join(RECEIVED).join("y");
        reply(s.text(&format!(r#"{{"op":"write","id":6,"path":"{}"}}"#, to.display())));
        s.binary(&chunk(6, b"part"));
        s.text(r#"{"op":"cancel","id":6}"#);
        assert_eq!(std::fs::read_dir(root.join(RECEIVED)).unwrap().count(), 0);
    }

    /// The phone's storage, as the person shares it: [writable] or not.
    fn storage(writable: bool) -> (Shelf, PathBuf) {
        let dir = std::env::temp_dir().join(format!("periscope-storage-{}-{}", std::process::id(), rand_suffix()));
        std::fs::create_dir_all(dir.join("Download")).unwrap();
        std::fs::create_dir_all(dir.join("DCIM")).unwrap();
        std::fs::write(dir.join("DCIM").join("photo.jpg"), b"jpeg").unwrap();
        let scope = Scope { root: dir.clone(), received: dir.join("Download"), shared: None, writable };
        let s = Shelf::new(&scope).unwrap();
        (s, dir.canonicalize().unwrap())
    }

    #[test]
    fn storage_read_only_can_be_browsed_and_fetched_not_changed() {
        let (mut s, root) = storage(false);
        let photo = root.join("DCIM").join("photo.jpg");
        let r = reply(s.text(&format!(r#"{{"op":"read","id":1,"path":"{}"}}"#, photo.display())));
        assert_eq!(r["size"], 4);
        while s.next_chunk().is_some() {}
        // The person is told what was fetched.
        assert_eq!(s.take_fetched(), vec![(1, photo.clone())]);
        for op in [
            format!(r#"{{"op":"delete","id":2,"path":"{}"}}"#, photo.display()),
            format!(r#"{{"op":"rename","id":3,"from":"{}","to":"{}/x.jpg"}}"#, photo.display(), root.display()),
            format!(r#"{{"op":"write","id":4,"path":"{}/DCIM/new.txt"}}"#, root.display()),
            format!(r#"{{"op":"mkdir","id":5,"path":"{}/New"}}"#, root.display()),
        ] {
            assert!(reply(s.text(&op))["error"].is_string(), "{op}");
        }
        assert!(photo.exists());
        // What they send still lands in Download.
        let to = root.join("Download").join("a.txt");
        assert_eq!(reply(s.text(&format!(r#"{{"op":"write","id":6,"path":"{}","size":1}}"#, to.display())))["ready"], true);
        s.binary(&chunk(6, b"a"));
        assert_eq!(reply(s.text(r#"{"op":"end","id":6}"#))["done"], true);
        assert!(to.exists());
        // Home is the storage; files dropped go to Download.
        let r = reply(s.text(r#"{"op":"home","id":7}"#));
        assert_eq!(r["path"], root.display().to_string());
        assert_eq!(r["downloads"], root.join("Download").display().to_string());
    }

    #[test]
    fn storage_to_change_can_change_but_its_own_folders_stay() {
        let (mut s, root) = storage(true);
        let photo = root.join("DCIM").join("photo.jpg");
        let r = reply(s.text(&format!(r#"{{"op":"rename","id":1,"from":"{}","to":"{}/DCIM/renamed.jpg"}}"#, photo.display(), root.display())));
        assert_eq!(r["ok"], true);
        let r = reply(s.text(&format!(r#"{{"op":"delete","id":2,"path":"{}/DCIM/renamed.jpg"}}"#, root.display())));
        assert_eq!(r["ok"], true);
        for kept in [root.clone(), root.join("Download")] {
            let r = reply(s.text(&format!(r#"{{"op":"delete","id":3,"path":"{}"}}"#, kept.display())));
            assert!(r["error"].is_string());
            let r = reply(s.text(&format!(r#"{{"op":"rename","id":4,"from":"{}","to":"{}/Moved"}}"#, kept.display(), root.display())));
            assert!(r["error"].is_string());
        }
    }

    fn send(s: &mut Shelf, id: u32, to: &Path, bytes: &[u8]) -> Value {
        let r = reply(s.text(&format!(r#"{{"op":"write","id":{id},"path":"{}","size":{}}}"#, to.display(), bytes.len())));
        if r["error"].is_string() {
            return r;
        }
        assert!(s.binary(&chunk(id, bytes)).is_none());
        reply(s.text(&format!(r#"{{"op":"end","id":{id}}}"#)))
    }

    #[test]
    fn to_look_at_the_downloads_already_there_stay_as_they_are() {
        let (mut s, root) = storage(false);
        let download = root.join("Download");
        let theirs = download.join("invoice.pdf");
        std::fs::write(&theirs, b"the person's").unwrap();
        std::fs::create_dir_all(download.join("Holiday")).unwrap();
        for op in [
            format!(r#"{{"op":"delete","id":1,"path":"{}"}}"#, theirs.display()),
            format!(r#"{{"op":"delete","id":2,"path":"{}/Holiday"}}"#, download.display()),
            format!(r#"{{"op":"rename","id":3,"from":"{}","to":"{}/x.pdf"}}"#, theirs.display(), download.display()),
            format!(r#"{{"op":"mkdir","id":4,"path":"{}/Holiday/New"}}"#, download.display()),
        ] {
            assert!(reply(s.text(&op))["error"].is_string(), "{op}");
        }
        // Sent by the same name: kept beside it, never over it.
        assert_eq!(send(&mut s, 5, &theirs, b"helper's")["done"], true);
        assert_eq!(std::fs::read(&theirs).unwrap(), b"the person's");
        assert_eq!(std::fs::read(download.join("invoice (2).pdf")).unwrap(), b"helper's");
        assert_eq!(s.take_received(), vec![download.join("invoice (2).pdf")]);
        assert!(download.join("Holiday").is_dir());
    }

    #[test]
    fn to_look_at_what_the_helper_sent_is_theirs_to_change() {
        let (mut s, root) = storage(false);
        let download = root.join("Download");
        assert_eq!(send(&mut s, 1, &download.join("notes.txt"), b"one")["done"], true);
        // Sent again: theirs, so replaced.
        assert_eq!(send(&mut s, 2, &download.join("notes.txt"), b"two")["done"], true);
        assert_eq!(std::fs::read(download.join("notes.txt")).unwrap(), b"two");
        let r = reply(s.text(&format!(r#"{{"op":"rename","id":3,"from":"{0}/notes.txt","to":"{0}/kept.txt"}}"#, download.display())));
        assert_eq!(r["ok"], true);
        let r = reply(s.text(&format!(r#"{{"op":"mkdir","id":4,"path":"{}/Folder"}}"#, download.display())));
        assert_eq!(r["ok"], true);
        // A folder sent whole: its folders made are theirs too.
        assert_eq!(send(&mut s, 5, &download.join("Sent").join("Inner").join("a.txt"), b"a")["done"], true);
        for path in ["kept.txt", "Folder", "Sent"] {
            let r = reply(s.text(&format!(r#"{{"op":"delete","id":6,"path":"{}/{path}"}}"#, download.display())));
            assert_eq!(r["ok"], true, "{path}");
        }
        // Gone, it isn't theirs any more: the name the person reuses stays the person's.
        std::fs::write(download.join("kept.txt"), b"person").unwrap();
        let r = reply(s.text(&format!(r#"{{"op":"delete","id":7,"path":"{}/kept.txt"}}"#, download.display())));
        assert!(r["error"].is_string());
    }

    #[test]
    fn the_downloads_folder_stays_whatever_its_case() {
        let (mut s, root) = storage(true);
        let r = reply(s.text(&format!(r#"{{"op":"delete","id":1,"path":"{}/download"}}"#, root.display())));
        assert_eq!(r["error"], "That folder stays");
        assert!(root.join("Download").is_dir());
    }

    #[test]
    fn the_person_sees_each_file_on_its_way_and_can_stop_it() {
        let (mut s, root) = shelf();
        let from = root.join(SHARED).join("big.bin");
        std::fs::write(&from, vec![7u8; CHUNK + 10]).unwrap();
        reply(s.text(&format!(r#"{{"op":"read","id":3,"path":"{}"}}"#, from.display())));
        let to = root.join(RECEIVED).join("note.txt");
        reply(s.text(&format!(r#"{{"op":"write","id":4,"path":"{}","size":10}}"#, to.display())));
        assert!(s.binary(&chunk(4, b"abcd")).is_none());
        assert!(matches!(s.next_chunk(), Some(Out::Binary(_))));
        assert_eq!(
            s.transfers(),
            vec![
                Transfer { id: 1, path: from.clone(), incoming: false, done: CHUNK as u64, size: Some(CHUNK as u64 + 10) },
                Transfer { id: 2, path: to.clone(), incoming: true, done: 4, size: Some(10) },
            ]
        );

        // Stopped here (by the person's numbers): the helper is told why,
        // by their id, and nothing more goes.
        let r = reply(s.stop(1));
        assert_eq!((r["id"].as_u64(), r["error"].as_str(), r["stopped"].as_bool()), (Some(3), Some(STOPPED), Some(true)));
        assert_eq!(s.next_chunk(), None);
        let r = reply(s.stop(2));
        assert_eq!((r["id"].as_u64(), r["error"].as_str()), (Some(4), Some(STOPPED)));
        // What came of the file is gone; the rest of it goes nowhere.
        assert_eq!(std::fs::read_dir(root.join(RECEIVED)).unwrap().count(), 0);
        assert!(s.binary(&chunk(4, b"efgh")).is_none());
        assert!(reply(s.text(r#"{"op":"end","id":4}"#))["error"].is_string());
        assert!(!to.exists());
        assert!(s.transfers().is_empty());
        // Already over: nothing to tell.
        assert!(s.stop(1).is_none());
        assert!(s.stop(99).is_none());
    }

    #[test]
    fn the_persons_numbers_go_on_across_the_helpers_connections() {
        let dir = std::env::temp_dir().join(format!("periscope-shelf-keys-{}-{}", std::process::id(), rand_suffix()));
        let made = Remembered::default();
        let file = dir.join(SHARED).join("a.txt");
        let mut ids = Vec::new();
        // Each connection starts its ids at 1 again; the person's go on.
        for _ in 0..2 {
            let mut s = Shelf::sharing(&Scope::own(dir.clone()), made.clone()).unwrap();
            std::fs::write(&file, b"data").unwrap();
            let file = file.canonicalize().unwrap();
            reply(s.text(&format!(r#"{{"op":"read","id":1,"path":"{}"}}"#, file.display())));
            ids.push(s.transfers()[0].id);
            assert_eq!(s.take_fetched(), vec![(ids[ids.len() - 1], file)]);
        }
        assert_eq!(ids, vec![1, 2]);
    }

    /// The helper's own files client (the app's), wired to the shelf.
    fn pump(s: &mut Shelf, link: &crate::files::FilesLink, out: Option<Out>) {
        match out {
            Some(Out::Text(t)) => assert!(link.incoming(false, t.as_bytes()).is_none()),
            Some(Out::Binary(b)) => assert!(link.incoming(true, &b).is_none()),
            None => {}
        }
        while let Some((binary, data)) = link.next_out() {
            let out = if binary { s.binary(&data) } else { s.text(std::str::from_utf8(&data).unwrap()) };
            pump(s, link, out);
        }
    }

    #[test]
    fn the_helpers_app_hears_a_stop_as_the_persons_not_a_failure() {
        use std::sync::Arc;
        let (mut s, root) = shelf();
        let from = root.join(SHARED).join("big.bin");
        std::fs::write(&from, vec![1u8; CHUNK * 3]).unwrap();
        let link = Arc::new(crate::files::FilesLink::default());
        fn until(mut done: impl FnMut() -> bool) {
            let at = std::time::Instant::now();
            while !done() {
                assert!(at.elapsed() < std::time::Duration::from_secs(5));
                std::thread::sleep(std::time::Duration::from_millis(1));
            }
        }

        // A fetch: its first piece comes, then the person stops it.
        let reading = {
            let (link, path) = (link.clone(), from.display().to_string());
            std::thread::spawn(move || {
                let (id, _) = link.start_read(&path)?;
                while link.read_chunk(id)?.is_some() {}
                Ok::<_, String>(())
            })
        };
        until(|| {
            pump(&mut s, &link, None);
            !s.transfers().is_empty()
        });
        let id = s.transfers()[0].id;
        let piece = s.next_chunk();
        pump(&mut s, &link, piece);
        let stop = s.stop(id);
        pump(&mut s, &link, stop);
        assert_eq!(reading.join().unwrap(), Err(STOPPED.to_owned()));

        // A send: stopped part way, it fails with the same words, and
        // nothing of it stays.
        let sending = {
            let (link, path) = (link.clone(), root.join(RECEIVED).join("up.bin").display().to_string());
            std::thread::spawn(move || {
                let id = link.start_write(&path, Some(CHUNK as u64 * 8))?;
                for _ in 0..8 {
                    link.write_chunk(id, &vec![2u8; CHUNK])?;
                }
                link.end_write(id)
            })
        };
        until(|| {
            pump(&mut s, &link, None);
            !s.transfers().is_empty()
        });
        let id = s.transfers()[0].id;
        let stop = s.stop(id);
        pump(&mut s, &link, stop);
        until(|| {
            pump(&mut s, &link, None);
            sending.is_finished()
        });
        assert_eq!(sending.join().unwrap(), Err(STOPPED.to_owned()));
        assert_eq!(std::fs::read_dir(root.join(RECEIVED)).unwrap().count(), 0);
    }

    #[test]
    fn a_fetch_is_told_when_it_starts_cancelled_or_not() {
        let (mut s, root) = storage(false);
        let photo = root.join("DCIM").join("photo.jpg");
        let r = reply(s.text(&format!(r#"{{"op":"read","id":1,"path":"{}"}}"#, photo.display())));
        assert_eq!(r["size"], 4);
        assert!(s.text(r#"{"op":"cancel","id":1}"#).is_none());
        assert_eq!(s.take_fetched(), vec![(1, photo)]);
    }

    #[test]
    fn a_folder_too_long_for_one_message_comes_in_parts() {
        let (mut s, root) = storage(false);
        let big = root.join("DCIM").join("Camera");
        std::fs::create_dir_all(&big).unwrap();
        for i in 0..4000 {
            std::fs::write(big.join(format!("PXL_20261012_{i:06}_with_a_longish_name.jpg")), b"").unwrap();
        }
        let mut parts = vec![reply(s.text(&format!(r#"{{"op":"list","id":9,"path":"{}"}}"#, big.display())))];
        while let Some(out) = s.next_chunk() {
            parts.push(reply(Some(out)));
        }
        assert!(parts.len() > 1, "{} part(s)", parts.len());
        let mut names = 0;
        for (i, part) in parts.iter().enumerate() {
            assert_eq!(part["id"], 9);
            assert_eq!(part["more"].as_bool() == Some(true), i + 1 < parts.len());
            assert!(part.to_string().len() <= crate::files::ANSWER_MOST);
            names += part["entries"].as_array().unwrap().len();
        }
        assert_eq!(names, 4000);
    }

    #[test]
    fn a_folder_sent_by_a_name_the_person_uses_lands_beside_theirs() {
        let (mut s, root) = storage(false);
        let download = root.join("Download");
        std::fs::create_dir_all(download.join("Documents")).unwrap();
        std::fs::write(download.join("Documents").join("tax.pdf"), b"theirs").unwrap();
        // The helper sends their own "Documents" folder, file by file.
        assert_eq!(send(&mut s, 1, &download.join("Documents").join("a.txt"), b"a")["done"], true);
        assert_eq!(send(&mut s, 2, &download.join("Documents").join("Inner").join("b.txt"), b"b")["done"], true);
        assert_eq!(std::fs::read(download.join("Documents (2)").join("a.txt")).unwrap(), b"a");
        assert_eq!(std::fs::read(download.join("Documents (2)").join("Inner").join("b.txt")).unwrap(), b"b");
        // Theirs untouched, and nothing of the helper's in it.
        assert_eq!(std::fs::read(download.join("Documents").join("tax.pdf")).unwrap(), b"theirs");
        assert!(!download.join("Documents").join("a.txt").exists());
    }

    #[test]
    fn what_the_helper_sent_is_still_theirs_after_they_connect_again() {
        let (s0, root) = storage(false);
        let scope = Scope { root: root.clone(), received: root.join("Download"), shared: None, writable: false };
        drop(s0);
        let made = Remembered::default();
        let download = root.join("Download");
        let mut s = Shelf::sharing(&scope, made.clone()).unwrap();
        assert_eq!(send(&mut s, 1, &download.join("notes.txt"), b"one")["done"], true);
        drop(s);
        // A new connection, a new shelf, the same session.
        let mut s = Shelf::sharing(&scope, made).unwrap();
        assert_eq!(send(&mut s, 2, &download.join("notes.txt"), b"two")["done"], true);
        assert_eq!(std::fs::read(download.join("notes.txt")).unwrap(), b"two");
        let r = reply(s.text(&format!(r#"{{"op":"delete","id":3,"path":"{}/notes.txt"}}"#, download.display())));
        assert_eq!(r["ok"], true);
    }
}
