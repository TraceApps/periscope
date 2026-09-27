//! The remote's copied files as a folder on this computer, read on demand
//! (Linux, through FUSE).
//!
//! A copy on the remote puts this folder's entries on the local clipboard
//! straight away, and nothing is transferred until something reads them:
//! pasting in a file manager copies from here, asking the remote for each
//! piece as it goes. Copying a big file on the remote to paste it somewhere
//! else on the remote costs nothing here.
//!
//! Each remote copy gets a numbered folder of its own, so a paste still
//! running when the remote copies something else keeps reading what it
//! started with, for as long as the remote keeps it (the clipboard lock
//! asks it to).
//!
//! The kernel's requests arrive on the FUSE thread and are answered later,
//! from the session loop: a read registers what it needs, the session asks
//! the server, and the answer completes the read. Nothing here blocks.

use std::collections::{HashMap, VecDeque};
use std::ffi::{OsStr, OsString};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use ironrdp_cliprdr::pdu::{
    ClipboardFileAttributes, FileContentsFlags, FileContentsRequest, FileDescriptor,
};

use crate::files::wire_path;

/// What is asked of the server at once, and what is cached.
const CHUNK: u64 = 1024 * 1024;

/// Chunks asked for past the one being read, so a file being copied
/// streams rather than waiting a round trip per piece.
const READ_AHEAD: u64 = 4;

/// Requests to the server at once.
const IN_FLIGHT: usize = 6;

/// Chunks kept, least recently used going first.
const CACHE_CHUNKS: usize = 24;

/// Remote copies kept readable: the newest and a couple before it.
const KEEP_COPIES: usize = 3;

/// Stream ids at and above this are this folder's; below, a download's.
pub(crate) const STREAM_BASE: u32 = 0x8000_0000;

const ROOT: u64 = 1;

/// Seconds between 1601-01-01 (FILETIME's epoch) and 1970-01-01.
const FILETIME_UNIX_OFFSET: u64 = 11_644_473_600;

/// A read waiting on the server: the kernel's reply, as FUSE hands it over.
pub(crate) trait Answer: Send + 'static {
    fn data(self, bytes: &[u8]);
    fn fail(self);
}

#[derive(Debug)]
enum Kind {
    Dir(Vec<u64>),
    File {
        index: i32,
        size: Option<u64>,
        data_id: Option<u32>,
    },
}

#[derive(Debug)]
struct Node {
    parent: u64,
    name: OsString,
    kind: Kind,
    modified: SystemTime,
}

/// Something to ask the server for.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Want {
    Size(u64),
    Chunk(u64, u64),
}

struct Waiter<R> {
    ino: u64,
    start: u64,
    end: u64,
    answer: R,
}

/// What a node is, for the kernel.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Attr {
    pub(crate) ino: u64,
    pub(crate) directory: bool,
    pub(crate) size: u64,
    pub(crate) modified: SystemTime,
}

/// The folder's contents, what reads are waiting for and what has been
/// fetched.
pub(crate) struct Tree<R> {
    mountpoint: PathBuf,
    nodes: HashMap<u64, Node>,
    next_ino: u64,
    /// Each remote copy's folder, oldest first.
    copies: VecDeque<u64>,
    next_copy: u64,
    /// The newest copy, until each of its files has a size: its top-level
    /// entries go on the clipboard then.
    sizing: Option<u64>,
    queue: VecDeque<Want>,
    in_flight: HashMap<u32, Want>,
    next_stream: u32,
    cache: HashMap<(u64, u64), (Vec<u8>, u64)>,
    tick: u64,
    waiters: Vec<Waiter<R>>,
}

impl<R: Answer> Tree<R> {
    pub(crate) fn new(mountpoint: &Path) -> Self {
        let mut nodes = HashMap::new();
        nodes.insert(
            ROOT,
            Node {
                parent: ROOT,
                name: OsString::new(),
                kind: Kind::Dir(Vec::new()),
                modified: SystemTime::now(),
            },
        );
        Self {
            mountpoint: mountpoint.to_owned(),
            nodes,
            next_ino: ROOT + 1,
            copies: VecDeque::new(),
            next_copy: 1,
            sizing: None,
            queue: VecDeque::new(),
            in_flight: HashMap::new(),
            next_stream: STREAM_BASE,
            cache: HashMap::new(),
            tick: 0,
            waiters: Vec::new(),
        }
    }

    fn add_node(&mut self, parent: u64, name: &str, kind: Kind, modified: SystemTime) -> u64 {
        let ino = self.next_ino;
        self.next_ino += 1;
        if let Some(Node {
            kind: Kind::Dir(children),
            ..
        }) = self.nodes.get_mut(&parent)
        {
            children.push(ino);
        }
        self.nodes.insert(
            ino,
            Node {
                parent,
                name: OsString::from(name),
                kind,
                modified,
            },
        );
        ino
    }

    fn child(&self, parent: u64, name: &OsStr) -> Option<u64> {
        match &self.nodes.get(&parent)?.kind {
            Kind::Dir(children) => children
                .iter()
                .copied()
                .find(|c| self.nodes.get(c).is_some_and(|n| n.name == name)),
            Kind::File { .. } => None,
        }
    }

    /// The folder `parts` names under `parent`, made where missing.
    fn folder(&mut self, parent: u64, parts: &[String], modified: SystemTime) -> u64 {
        let mut at = parent;
        for part in parts {
            at = match self.child(at, OsStr::new(part)) {
                Some(c) if matches!(self.nodes[&c].kind, Kind::Dir(_)) => c,
                _ => self.add_node(at, part, Kind::Dir(Vec::new()), modified),
            };
        }
        at
    }

    /// Adds what the remote just copied. Returns the paths to put on the
    /// clipboard, or None until every file's size is known (asked for
    /// first, where the list left it out).
    pub(crate) fn add_copy(
        &mut self,
        files: &[FileDescriptor],
        data_id: Option<u32>,
    ) -> Option<Vec<PathBuf>> {
        let now = SystemTime::now();
        let name = self.next_copy.to_string();
        self.next_copy += 1;
        let copy = self.add_node(ROOT, &name, Kind::Dir(Vec::new()), now);
        self.copies.push_back(copy);
        let mut sizing = false;
        for (i, d) in files.iter().enumerate() {
            let parts = wire_path(d);
            let Some((last, parents)) = parts.split_last() else {
                continue;
            };
            let modified = d.last_write_time.map_or(now, filetime);
            let directory = d
                .attributes
                .is_some_and(|a| a.contains(ClipboardFileAttributes::DIRECTORY));
            let parent = self.folder(copy, parents, now);
            if directory {
                let dir = self.folder(parent, std::slice::from_ref(last), modified);
                if let Some(n) = self.nodes.get_mut(&dir) {
                    n.modified = modified;
                }
                continue;
            }
            if self.child(parent, OsStr::new(last)).is_some() {
                continue;
            }
            let ino = self.add_node(
                parent,
                last,
                Kind::File {
                    index: i32::try_from(i).unwrap_or(i32::MAX),
                    size: d.file_size,
                    data_id,
                },
                modified,
            );
            if d.file_size.is_none() {
                sizing = true;
                self.queue.push_back(Want::Size(ino));
            }
        }
        while self.copies.len() > KEEP_COPIES {
            if let Some(old) = self.copies.pop_front() {
                self.remove(old);
            }
        }
        if sizing {
            self.sizing = Some(copy);
            None
        } else {
            self.sizing = None;
            Some(self.top_level(copy))
        }
    }

    fn top_level(&self, copy: u64) -> Vec<PathBuf> {
        let dir = self.mountpoint.join(&self.nodes[&copy].name);
        match &self.nodes[&copy].kind {
            Kind::Dir(children) => children
                .iter()
                .map(|c| dir.join(&self.nodes[c].name))
                .collect(),
            Kind::File { .. } => Vec::new(),
        }
    }

    /// Removes `ino` and everything under it; reads waiting on it fail.
    fn remove(&mut self, ino: u64) {
        let Some(node) = self.nodes.remove(&ino) else {
            return;
        };
        if let Some(Node {
            kind: Kind::Dir(children),
            ..
        }) = self.nodes.get_mut(&node.parent)
        {
            children.retain(|c| *c != ino);
        }
        if let Kind::Dir(children) = node.kind {
            for c in children {
                self.remove(c);
            }
            return;
        }
        self.queue
            .retain(|w| !matches!(*w, Want::Size(i) | Want::Chunk(i, _) if i == ino));
        self.cache.retain(|(i, _), _| *i != ino);
        let (gone, kept): (Vec<_>, Vec<_>) = std::mem::take(&mut self.waiters)
            .into_iter()
            .partition(|w| w.ino == ino);
        self.waiters = kept;
        for w in gone {
            w.answer.fail();
        }
    }

    pub(crate) fn attr(&self, ino: u64) -> Option<Attr> {
        let node = self.nodes.get(&ino)?;
        Some(Attr {
            ino,
            directory: matches!(node.kind, Kind::Dir(_)),
            size: match node.kind {
                Kind::File { size, .. } => size.unwrap_or(0),
                Kind::Dir(_) => 0,
            },
            modified: node.modified,
        })
    }

    /// Whether `ino` is a file that can be read: one whose size is known.
    pub(crate) fn readable(&self, ino: u64) -> bool {
        matches!(
            self.nodes.get(&ino),
            Some(Node {
                kind: Kind::File { size: Some(_), .. },
                ..
            })
        )
    }

    pub(crate) fn lookup(&self, parent: u64, name: &OsStr) -> Option<Attr> {
        self.attr(self.child(parent, name)?)
    }

    /// A folder's entries, `.` and `..` first; None if `ino` is no folder.
    pub(crate) fn entries(&self, ino: u64) -> Option<Vec<(u64, bool, OsString)>> {
        let node = self.nodes.get(&ino)?;
        let Kind::Dir(children) = &node.kind else {
            return None;
        };
        let mut out = vec![
            (ino, true, OsString::from(".")),
            (node.parent, true, OsString::from("..")),
        ];
        for c in children {
            let n = &self.nodes[c];
            out.push((*c, matches!(n.kind, Kind::Dir(_)), n.name.clone()));
        }
        Some(out)
    }

    fn wanted(&self, want: Want) -> bool {
        self.queue.contains(&want) || self.in_flight.values().any(|w| *w == want)
    }

    /// Reads `size` bytes at `offset`, now if they are here and otherwise
    /// once the server has sent them.
    pub(crate) fn read(&mut self, ino: u64, offset: u64, size: u32, answer: R) {
        let Some(Node {
            kind: Kind::File {
                size: Some(total), ..
            },
            ..
        }) = self.nodes.get(&ino)
        else {
            answer.fail();
            return;
        };
        let total = *total;
        if offset >= total || size == 0 {
            answer.data(&[]);
            return;
        }
        let end = offset.saturating_add(u64::from(size)).min(total);
        let (first, last) = (offset / CHUNK, (end - 1) / CHUNK);
        // Missing pieces go ahead of read-ahead in the queue.
        for c in (first..=last).rev() {
            let want = Want::Chunk(ino, c);
            if !self.cache.contains_key(&(ino, c)) && !self.wanted(want) {
                self.queue.push_front(want);
            }
        }
        for c in last + 1..=last + READ_AHEAD {
            let want = Want::Chunk(ino, c);
            if c * CHUNK >= total {
                break;
            }
            if !self.cache.contains_key(&(ino, c)) && !self.wanted(want) {
                self.queue.push_back(want);
            }
        }
        self.waiters.push(Waiter {
            ino,
            start: offset,
            end,
            answer,
        });
        self.complete();
    }

    /// Answers every waiting read whose pieces have all arrived.
    fn complete(&mut self) {
        let mut i = 0;
        while i < self.waiters.len() {
            let w = &self.waiters[i];
            let (first, last) = (w.start / CHUNK, (w.end - 1) / CHUNK);
            if !(first..=last).all(|c| self.cache.contains_key(&(w.ino, c))) {
                i += 1;
                continue;
            }
            let w = self.waiters.swap_remove(i);
            self.tick += 1;
            let mut out = Vec::with_capacity(usize::try_from(w.end - w.start).unwrap_or(0));
            for c in first..=last {
                let entry = self.cache.get_mut(&(w.ino, c)).expect("checked above");
                entry.1 = self.tick;
                let base = c * CHUNK;
                let from = usize::try_from(w.start.max(base) - base).unwrap_or(usize::MAX);
                let to = usize::try_from(w.end.min(base + CHUNK) - base).unwrap_or(usize::MAX);
                let data = &entry.0;
                out.extend_from_slice(&data[from.min(data.len())..to.min(data.len())]);
                if to > data.len() {
                    break;
                }
            }
            w.answer.data(&out);
        }
    }

    /// The requests to send now, up to [`IN_FLIGHT`] at once.
    pub(crate) fn next_requests(&mut self) -> Vec<FileContentsRequest> {
        let mut out = Vec::new();
        while self.in_flight.len() < IN_FLIGHT {
            let Some(want) = self.queue.pop_front() else {
                break;
            };
            let ino = match want {
                Want::Size(i) | Want::Chunk(i, _) => i,
            };
            let Some(Node {
                kind:
                    Kind::File {
                        index,
                        size,
                        data_id,
                    },
                ..
            }) = self.nodes.get(&ino)
            else {
                continue;
            };
            let stream_id = self.next_stream;
            self.next_stream = self.next_stream.wrapping_add(1).max(STREAM_BASE);
            let request = match (want, *size) {
                (Want::Size(_), None) => FileContentsRequest {
                    stream_id,
                    index: *index,
                    flags: FileContentsFlags::SIZE,
                    position: 0,
                    requested_size: 8,
                    data_id: *data_id,
                },
                (Want::Chunk(_, c), Some(total)) if c * CHUNK < total => {
                    if self.cache.contains_key(&(ino, c)) {
                        continue;
                    }
                    let position = c * CHUNK;
                    FileContentsRequest {
                        stream_id,
                        index: *index,
                        flags: FileContentsFlags::RANGE,
                        position,
                        requested_size: u32::try_from((total - position).min(CHUNK))
                            .unwrap_or(u32::MAX),
                        data_id: *data_id,
                    }
                }
                _ => continue,
            };
            self.in_flight.insert(stream_id, want);
            out.push(request);
        }
        out
    }

    /// Takes the server's answer to one of [`next_requests`]'. Returns the
    /// paths for the clipboard once the newest copy's sizes are all in.
    pub(crate) fn on_response(
        &mut self,
        stream_id: u32,
        error: bool,
        data: &[u8],
    ) -> Option<Vec<PathBuf>> {
        let want = self.in_flight.remove(&stream_id)?;
        match want {
            Want::Size(ino) => {
                // Unreadable, it stays without a size, which it can't be
                // opened without: a paste of it fails and says so, rather
                // than making an empty file.
                match <[u8; 8]>::try_from(data) {
                    Ok(b) if !error => {
                        if let Some(Node {
                            kind: Kind::File { size: s, .. },
                            ..
                        }) = self.nodes.get_mut(&ino)
                        {
                            *s = Some(u64::from_le_bytes(b));
                        }
                    }
                    _ => tracing::warn!("the remote didn't say how big a copied file is"),
                }
                let copy = self.sizing?;
                let waiting = self
                    .queue
                    .iter()
                    .chain(self.in_flight.values())
                    .any(|w| matches!(w, Want::Size(_)));
                if waiting {
                    return None;
                }
                self.sizing = None;
                self.nodes.contains_key(&copy).then(|| self.top_level(copy))
            }
            Want::Chunk(ino, c) => {
                if error || data.is_empty() {
                    tracing::warn!("the remote couldn't read part of a copied file");
                    self.fail_reads(ino, c);
                    return None;
                }
                let Some(Node {
                    kind:
                        Kind::File {
                            size: Some(total), ..
                        },
                    ..
                }) = self.nodes.get(&ino)
                else {
                    return None;
                };
                // Anything short of the whole piece would reach the reader
                // padded with zeros: a damaged file with no error. So a
                // short answer fails the read (the file may have shrunk on
                // the remote since it was copied), and a long one is cut.
                let expected = usize::try_from((total - c * CHUNK).min(CHUNK)).unwrap_or(0);
                if data.len() < expected {
                    tracing::warn!(
                        "the remote sent {} of {expected} bytes of a copied file",
                        data.len()
                    );
                    self.fail_reads(ino, c);
                    return None;
                }
                self.tick += 1;
                self.cache
                    .insert((ino, c), (data[..expected].to_vec(), self.tick));
                self.evict();
                self.complete();
                None
            }
        }
    }

    /// A request the session couldn't send: as if the server refused it.
    pub(crate) fn refused(&mut self, stream_id: u32) -> Option<Vec<PathBuf>> {
        self.on_response(stream_id, true, &[])
    }

    fn fail_reads(&mut self, ino: u64, chunk: u64) {
        let (gone, kept): (Vec<_>, Vec<_>) = std::mem::take(&mut self.waiters)
            .into_iter()
            .partition(|w| {
                w.ino == ino && (w.start / CHUNK..=(w.end - 1) / CHUNK).contains(&chunk)
            });
        self.waiters = kept;
        for w in gone {
            w.answer.fail();
        }
    }

    /// Drops the least recently used chunks past [`CACHE_CHUNKS`], keeping
    /// any a waiting read still needs.
    fn evict(&mut self) {
        while self.cache.len() > CACHE_CHUNKS {
            let needed = |ino: u64, c: u64| {
                self.waiters
                    .iter()
                    .any(|w| w.ino == ino && (w.start / CHUNK..=(w.end - 1) / CHUNK).contains(&c))
            };
            let Some(oldest) = self
                .cache
                .iter()
                .filter(|((i, c), _)| !needed(*i, *c))
                .min_by_key(|(_, (_, used))| *used)
                .map(|(k, _)| *k)
            else {
                break;
            };
            self.cache.remove(&oldest);
        }
    }

    /// Fails everything still waiting, as the session ends.
    pub(crate) fn close(&mut self) {
        for w in self.waiters.drain(..) {
            w.answer.fail();
        }
        self.queue.clear();
        self.in_flight.clear();
    }
}

fn filetime(t: u64) -> SystemTime {
    let secs = (t / 10_000_000).saturating_sub(FILETIME_UNIX_OFFSET);
    UNIX_EPOCH + Duration::new(secs, u32::try_from(t % 10_000_000 * 100).unwrap_or(0))
}

mod mount {
    use super::*;

    use fuser::{
        BackgroundSession, Config, Errno, FileAttr, FileHandle, FileType, Filesystem, FopenFlags,
        Generation, INodeNo, KernelConfig, LockOwner, MountOption, OpenFlags, ReplyAttr, ReplyData,
        ReplyDirectory, ReplyEntry, ReplyOpen, Request,
    };

    /// How long the kernel may keep names and attributes: they never change
    /// under an inode, which is never reused.
    const TTL: Duration = Duration::from_secs(60);

    impl Answer for ReplyData {
        fn data(self, bytes: &[u8]) {
            ReplyData::data(self, bytes);
        }

        fn fail(self) {
            self.error(Errno::EIO);
        }
    }

    type Shared = Arc<Mutex<Tree<ReplyData>>>;

    struct ClipFs {
        tree: Shared,
        uid: u32,
        gid: u32,
    }

    impl ClipFs {
        fn file_attr(&self, a: Attr) -> FileAttr {
            FileAttr {
                ino: INodeNo(a.ino),
                size: a.size,
                blocks: a.size.div_ceil(512),
                atime: a.modified,
                mtime: a.modified,
                ctime: a.modified,
                crtime: a.modified,
                kind: if a.directory {
                    FileType::Directory
                } else {
                    FileType::RegularFile
                },
                // Read-only in practice (the mount is), but writable bits so
                // a pasted copy isn't read-only where it lands.
                perm: if a.directory { 0o755 } else { 0o644 },
                nlink: if a.directory { 2 } else { 1 },
                uid: self.uid,
                gid: self.gid,
                rdev: 0,
                blksize: 128 * 1024,
                flags: 0,
            }
        }
    }

    impl Filesystem for ClipFs {
        fn init(&mut self, _req: &Request, config: &mut KernelConfig) -> std::io::Result<()> {
            let _ = config.set_max_readahead(1024 * 1024);
            Ok(())
        }

        fn lookup(&self, _req: &Request, parent: INodeNo, name: &OsStr, reply: ReplyEntry) {
            match self.tree.lock().unwrap().lookup(parent.0, name) {
                Some(a) => reply.entry(&TTL, &self.file_attr(a), Generation(0)),
                None => reply.error(Errno::ENOENT),
            }
        }

        fn getattr(&self, _req: &Request, ino: INodeNo, _fh: Option<FileHandle>, reply: ReplyAttr) {
            match self.tree.lock().unwrap().attr(ino.0) {
                Some(a) => reply.attr(&TTL, &self.file_attr(a)),
                None => reply.error(Errno::ENOENT),
            }
        }

        fn open(&self, _req: &Request, ino: INodeNo, _flags: OpenFlags, reply: ReplyOpen) {
            let tree = self.tree.lock().unwrap();
            match tree.attr(ino.0) {
                Some(a) if a.directory => reply.error(Errno::EISDIR),
                // A file the remote couldn't size can't be read right.
                Some(_) if !tree.readable(ino.0) => reply.error(Errno::EIO),
                Some(_) => reply.opened(FileHandle(0), FopenFlags::FOPEN_KEEP_CACHE),
                None => reply.error(Errno::ENOENT),
            }
        }

        fn read(
            &self,
            _req: &Request,
            ino: INodeNo,
            _fh: FileHandle,
            offset: u64,
            size: u32,
            _flags: OpenFlags,
            _lock_owner: Option<LockOwner>,
            reply: ReplyData,
        ) {
            self.tree.lock().unwrap().read(ino.0, offset, size, reply);
        }

        fn readdir(
            &self,
            _req: &Request,
            ino: INodeNo,
            _fh: FileHandle,
            offset: u64,
            mut reply: ReplyDirectory,
        ) {
            let Some(entries) = self.tree.lock().unwrap().entries(ino.0) else {
                reply.error(Errno::ENOTDIR);
                return;
            };
            let skip = usize::try_from(offset).unwrap_or(usize::MAX);
            for (i, (ino, directory, name)) in entries.into_iter().enumerate().skip(skip) {
                let kind = if directory {
                    FileType::Directory
                } else {
                    FileType::RegularFile
                };
                if reply.add(INodeNo(ino), (i + 1) as u64, kind, &name) {
                    break;
                }
            }
            reply.ok();
        }
    }

    static MOUNTS: AtomicU32 = AtomicU32::new(0);

    /// Where this process's folders go: the user's runtime directory, which
    /// only they can reach and which the system empties at logout.
    fn base() -> PathBuf {
        let runtime = std::env::var_os("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            .filter(|p| p.is_dir())
            .unwrap_or_else(|| {
                std::env::temp_dir().join(format!("periscope-{}", nix::unistd::getuid()))
            });
        runtime.join("periscope")
    }

    /// Unmounts folders left by a Periscope that didn't get to (it crashed,
    /// or was killed): their process is gone, and the folder only errors.
    fn sweep(base: &Path) {
        let Ok(entries) = std::fs::read_dir(base) else {
            return;
        };
        for e in entries.flatten() {
            let name = e.file_name();
            let Some(pid) = name
                .to_str()
                .and_then(|n| n.strip_prefix("clipboard-"))
                .and_then(|n| n.split('-').next())
            else {
                continue;
            };
            if pid.parse::<u32>().is_err() {
                continue;
            }
            let path = e.path();
            // Gone: its process has exited, or the mount no longer answers
            // (the process ID may since belong to something else).
            let disconnected = matches!(
                std::fs::metadata(&path),
                Err(e) if e.raw_os_error() == Some(nix::errno::Errno::ENOTCONN as i32)
            );
            if Path::new("/proc").join(pid).exists() && !disconnected {
                continue;
            }
            for bin in ["fusermount3", "fusermount"] {
                let unmounted = std::process::Command::new(bin)
                    .args(["-u", "-q", "-z", "--"])
                    .arg(&path)
                    .stdout(std::process::Stdio::null())
                    .stderr(std::process::Stdio::null())
                    .status()
                    .is_ok();
                if unmounted {
                    break;
                }
            }
            let _ = std::fs::remove_dir(&path);
        }
    }

    /// The mounted folder. Unmounted when dropped (lazily, so a file
    /// manager still looking at it doesn't keep it).
    pub(crate) struct ClipVfs {
        tree: Shared,
        session: Option<BackgroundSession>,
        mountpoint: PathBuf,
    }

    impl std::fmt::Debug for ClipVfs {
        fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            f.debug_struct("ClipVfs")
                .field("mountpoint", &self.mountpoint)
                .finish_non_exhaustive()
        }
    }

    impl ClipVfs {
        pub(crate) fn mount() -> std::io::Result<Self> {
            let base = base();
            std::fs::create_dir_all(&base)?;
            sweep(&base);
            let mountpoint = base.join(format!(
                "clipboard-{}-{}",
                std::process::id(),
                MOUNTS.fetch_add(1, Ordering::Relaxed)
            ));
            std::fs::create_dir_all(&mountpoint)?;
            let tree: Shared = Arc::new(Mutex::new(Tree::new(&mountpoint)));
            let fs = ClipFs {
                tree: tree.clone(),
                uid: nix::unistd::getuid().as_raw(),
                gid: nix::unistd::getgid().as_raw(),
            };
            let mut config = Config::default();
            config.mount_options = vec![
                MountOption::RO,
                MountOption::NoExec,
                MountOption::NoSuid,
                MountOption::NoDev,
                MountOption::NoAtime,
                MountOption::FSName("periscope".to_owned()),
                MountOption::Subtype("periscope".to_owned()),
            ];
            match fuser::spawn_mount(fs, &mountpoint, &config) {
                Ok(session) => Ok(Self {
                    tree,
                    session: Some(session),
                    mountpoint,
                }),
                Err(e) => {
                    let _ = std::fs::remove_dir(&mountpoint);
                    Err(e)
                }
            }
        }

        pub(crate) fn add_copy(
            &self,
            files: &[FileDescriptor],
            data_id: Option<u32>,
        ) -> Option<Vec<PathBuf>> {
            self.tree.lock().unwrap().add_copy(files, data_id)
        }

        pub(crate) fn next_requests(&self) -> Vec<FileContentsRequest> {
            self.tree.lock().unwrap().next_requests()
        }

        pub(crate) fn on_response(
            &self,
            stream_id: u32,
            error: bool,
            data: &[u8],
        ) -> Option<Vec<PathBuf>> {
            self.tree
                .lock()
                .unwrap()
                .on_response(stream_id, error, data)
        }

        pub(crate) fn refused(&self, stream_id: u32) -> Option<Vec<PathBuf>> {
            self.tree.lock().unwrap().refused(stream_id)
        }
    }

    impl Drop for ClipVfs {
        fn drop(&mut self) {
            self.tree.lock().unwrap().close();
            drop(self.session.take());
            let _ = std::fs::remove_dir(&self.mountpoint);
        }
    }
}

pub(crate) use mount::ClipVfs;

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc::{Receiver, Sender, channel};

    /// A read's outcome: its bytes, or None for an error.
    struct Probe(Sender<Option<Vec<u8>>>);

    impl Answer for Probe {
        fn data(self, bytes: &[u8]) {
            let _ = self.0.send(Some(bytes.to_vec()));
        }

        fn fail(self) {
            let _ = self.0.send(None);
        }
    }

    fn probe() -> (Probe, Receiver<Option<Vec<u8>>>) {
        let (tx, rx) = channel();
        (Probe(tx), rx)
    }

    fn file(name: &str, folder: Option<&str>, size: Option<u64>) -> FileDescriptor {
        let mut d = FileDescriptor::new(name);
        d.relative_path = folder.map(str::to_owned);
        d.file_size = size;
        d
    }

    fn dir(name: &str, folder: Option<&str>) -> FileDescriptor {
        let mut d = file(name, folder, None);
        d.attributes = Some(ClipboardFileAttributes::DIRECTORY);
        d
    }

    /// Byte `i` of the test files.
    fn byte(i: u64) -> u8 {
        (i % 251) as u8
    }

    /// Answers every request as a server holding files of `sizes` would.
    fn serve(tree: &mut Tree<Probe>, sizes: &[u64]) -> (usize, Option<Vec<PathBuf>>) {
        let mut asked = 0;
        let mut ready = None;
        loop {
            let requests = tree.next_requests();
            if requests.is_empty() {
                return (asked, ready);
            }
            for r in requests {
                asked += 1;
                let size = sizes[usize::try_from(r.index).unwrap()];
                let data: Vec<u8> = if r.flags.contains(FileContentsFlags::SIZE) {
                    size.to_le_bytes().to_vec()
                } else {
                    (r.position..r.position + u64::from(r.requested_size))
                        .map(byte)
                        .collect()
                };
                if let Some(p) = tree.on_response(r.stream_id, false, &data) {
                    ready = Some(p);
                }
            }
        }
    }

    #[test]
    fn a_copy_shows_as_a_folder_of_its_own() {
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        let paths = tree
            .add_copy(
                &[
                    file("a.txt", None, Some(3)),
                    dir("photos", None),
                    file("one.jpg", Some("photos"), Some(5)),
                    dir("deep", Some("photos")),
                    file("two.jpg", Some("photos\\deep"), Some(7)),
                ],
                Some(9),
            )
            .unwrap();
        assert_eq!(
            paths,
            vec![PathBuf::from("/m/1/a.txt"), PathBuf::from("/m/1/photos")]
        );
        let copy = tree.lookup(ROOT, OsStr::new("1")).unwrap();
        let photos = tree.lookup(copy.ino, OsStr::new("photos")).unwrap();
        assert!(photos.directory);
        let deep = tree.lookup(photos.ino, OsStr::new("deep")).unwrap();
        let two = tree.lookup(deep.ino, OsStr::new("two.jpg")).unwrap();
        assert_eq!((two.directory, two.size), (false, 7));
        let names: Vec<_> = tree
            .entries(photos.ino)
            .unwrap()
            .into_iter()
            .map(|(_, _, n)| n)
            .collect();
        assert_eq!(names, [".", "..", "one.jpg", "deep"]);
        // Nothing is asked of the server until something reads.
        assert!(tree.next_requests().is_empty());
    }

    #[test]
    fn reads_fetch_on_demand_and_read_ahead() {
        let size = 10 * CHUNK + 123;
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        tree.add_copy(&[file("big.bin", None, Some(size))], Some(1));
        let ino = tree
            .lookup(
                tree.lookup(ROOT, OsStr::new("1")).unwrap().ino,
                OsStr::new("big.bin"),
            )
            .unwrap()
            .ino;

        let (p, rx) = probe();
        tree.read(ino, 100, 4096, p);
        assert!(
            rx.try_recv().is_err(),
            "answered before the server was asked"
        );
        let requests = tree.next_requests();
        // The chunk being read first, then what follows it.
        assert_eq!(requests.len(), 1 + READ_AHEAD as usize);
        assert_eq!(requests[0].position, 0);
        assert_eq!(requests[1].position, CHUNK);
        for r in &requests {
            let data: Vec<u8> = (r.position..r.position + u64::from(r.requested_size))
                .map(byte)
                .collect();
            tree.on_response(r.stream_id, false, &data);
        }
        let got = rx.recv().unwrap().unwrap();
        assert_eq!(got, (100..4196).map(byte).collect::<Vec<_>>());

        // Across a chunk boundary, from cache.
        let (p, rx) = probe();
        tree.read(ino, CHUNK - 10, 20, p);
        assert_eq!(
            rx.recv().unwrap().unwrap(),
            (CHUNK - 10..CHUNK + 10).map(byte).collect::<Vec<_>>()
        );

        // The tail, which is short, and past the end.
        let (p, rx) = probe();
        tree.read(ino, size - 23, 4096, p);
        serve(&mut tree, &[size]);
        assert_eq!(
            rx.recv().unwrap().unwrap(),
            (size - 23..size).map(byte).collect::<Vec<_>>()
        );
        let (p, rx) = probe();
        tree.read(ino, size, 4096, p);
        assert_eq!(rx.recv().unwrap().unwrap(), Vec::<u8>::new());
    }

    #[test]
    fn a_whole_file_reads_back_intact_with_a_bounded_cache() {
        let size = 40 * CHUNK + 7;
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        tree.add_copy(&[file("x", None, Some(size))], None);
        let ino = tree
            .lookup(
                tree.lookup(ROOT, OsStr::new("1")).unwrap().ino,
                OsStr::new("x"),
            )
            .unwrap()
            .ino;
        let mut offset = 0;
        let mut asked = 0;
        while offset < size {
            let (p, rx) = probe();
            tree.read(ino, offset, 128 * 1024, p);
            asked += serve(&mut tree, &[size]).0;
            let got = rx.recv().unwrap().unwrap();
            assert_eq!(
                got,
                (offset..offset + got.len() as u64)
                    .map(byte)
                    .collect::<Vec<_>>()
            );
            offset += got.len() as u64;
            assert!(tree.cache.len() <= CACHE_CHUNKS);
        }
        // Each chunk once.
        assert_eq!(asked as u64, size.div_ceil(CHUNK));
    }

    #[test]
    fn sizes_left_out_are_asked_for_before_the_clipboard_gets_the_copy() {
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        let copy = [
            file("a", None, None),
            file("b", None, Some(4)),
            file("c", None, None),
        ];
        assert!(tree.add_copy(&copy, None).is_none());
        let (asked, ready) = serve(&mut tree, &[11, 4, 22]);
        assert_eq!(asked, 2);
        assert_eq!(
            ready.unwrap(),
            ["a", "b", "c"]
                .map(|n| PathBuf::from("/m/1").join(n))
                .to_vec()
        );
        let copy_ino = tree.lookup(ROOT, OsStr::new("1")).unwrap().ino;
        assert_eq!(tree.lookup(copy_ino, OsStr::new("c")).unwrap().size, 22);
    }

    #[test]
    fn a_refused_request_fails_the_read_and_older_copies_go() {
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        tree.add_copy(&[file("x", None, Some(10))], None);
        let ino = tree
            .lookup(
                tree.lookup(ROOT, OsStr::new("1")).unwrap().ino,
                OsStr::new("x"),
            )
            .unwrap()
            .ino;
        let (p, rx) = probe();
        tree.read(ino, 0, 10, p);
        let r = tree.next_requests().remove(0);
        tree.refused(r.stream_id);
        assert_eq!(rx.recv().unwrap(), None);

        // A read waiting on a copy that has been dropped fails too.
        let (p, rx) = probe();
        tree.read(ino, 0, 10, p);
        for _ in 0..KEEP_COPIES {
            tree.add_copy(&[file("y", None, Some(1))], None);
        }
        assert!(tree.lookup(ROOT, OsStr::new("1")).is_none());
        assert_eq!(rx.recv().unwrap(), None);
    }

    #[test]
    fn a_short_answer_fails_the_read_rather_than_padding_it() {
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        tree.add_copy(&[file("x", None, Some(3 * CHUNK))], None);
        let ino = tree
            .lookup(
                tree.lookup(ROOT, OsStr::new("1")).unwrap().ino,
                OsStr::new("x"),
            )
            .unwrap()
            .ino;
        let (p, rx) = probe();
        tree.read(ino, 0, 4096, p);
        let mut batch = tree.next_requests();
        let r = batch.remove(0);
        // Half a chunk, as from a file that shrank after it was copied.
        tree.on_response(r.stream_id, false, &vec![7u8; (CHUNK / 2) as usize]);
        assert_eq!(rx.recv().unwrap(), None);
        assert!(tree.cache.is_empty());

        // Too much is cut to the piece asked for.
        let (p, rx) = probe();
        tree.read(ino, CHUNK, 10, p);
        // Chunk 1 went out already, read ahead with the first.
        let r = batch.into_iter().find(|r| r.position == CHUNK).unwrap();
        tree.on_response(r.stream_id, false, &vec![1u8; (CHUNK + 99) as usize]);
        assert_eq!(rx.recv().unwrap().unwrap(), vec![1u8; 10]);
        assert_eq!(tree.cache[&(ino, 1)].0.len(), CHUNK as usize);
    }

    #[test]
    fn a_file_the_remote_cannot_size_cannot_be_read() {
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        let copy = [file("ok", None, None), file("broken", None, None)];
        assert!(tree.add_copy(&copy, None).is_none());
        let requests = tree.next_requests();
        tree.on_response(requests[0].stream_id, false, &5u64.to_le_bytes());
        // The other's size fails; the copy still reaches the clipboard.
        let ready = tree.on_response(requests[1].stream_id, true, &[]);
        assert_eq!(ready.unwrap().len(), 2);
        let dir = tree.lookup(ROOT, OsStr::new("1")).unwrap().ino;
        let ok = tree.lookup(dir, OsStr::new("ok")).unwrap().ino;
        let broken = tree.lookup(dir, OsStr::new("broken")).unwrap().ino;
        assert!(tree.readable(ok));
        assert!(!tree.readable(broken));
        let (p, rx) = probe();
        tree.read(broken, 0, 10, p);
        assert_eq!(rx.recv().unwrap(), None);
    }

    #[test]
    fn stream_ids_stay_clear_of_downloads() {
        let mut tree: Tree<Probe> = Tree::new(Path::new("/m"));
        tree.next_stream = u32::MAX;
        tree.add_copy(&[file("x", None, Some(3 * CHUNK))], None);
        let ino = tree
            .lookup(
                tree.lookup(ROOT, OsStr::new("1")).unwrap().ino,
                OsStr::new("x"),
            )
            .unwrap()
            .ino;
        let (p, _rx) = probe();
        tree.read(ino, 0, 1, p);
        assert!(
            tree.next_requests()
                .iter()
                .all(|r| r.stream_id >= STREAM_BASE)
        );
    }

    /// Mounts the folder for real and copies out of it as a file manager
    /// would, with a thread standing in for the server. Skipped where FUSE
    /// can't mount (no /dev/fuse, no fusermount3).
    #[test]
    fn a_mounted_copy_pastes_like_ordinary_files() {
        let vfs = match ClipVfs::mount() {
            Ok(v) => v,
            Err(e) => {
                eprintln!("skipped: can't mount FUSE here ({e})");
                return;
            }
        };
        let sizes = [3 * CHUNK + 17, 0, 5000];
        let paths = vfs
            .add_copy(
                &[
                    file("big.bin", None, Some(sizes[0])),
                    file("empty", None, Some(sizes[1])),
                    dir("folder", None),
                    file("inner.txt", Some("folder"), None),
                ],
                Some(3),
            )
            .unwrap_or_default();
        // inner.txt had no size, so the paths wait for it.
        assert!(paths.is_empty());

        let vfs = Arc::new(vfs);
        let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let (ready_tx, ready_rx) = channel();
        let server = {
            let (vfs, stop) = (vfs.clone(), stop.clone());
            std::thread::spawn(move || {
                let sizes = [sizes[0], sizes[1], 0, sizes[2]];
                while !stop.load(Ordering::Relaxed) {
                    for r in vfs.next_requests() {
                        let size = sizes[usize::try_from(r.index).unwrap()];
                        let data: Vec<u8> = if r.flags.contains(FileContentsFlags::SIZE) {
                            size.to_le_bytes().to_vec()
                        } else {
                            (r.position..r.position + u64::from(r.requested_size))
                                .map(byte)
                                .collect()
                        };
                        if let Some(p) = vfs.on_response(r.stream_id, false, &data) {
                            let _ = ready_tx.send(p);
                        }
                    }
                    std::thread::sleep(Duration::from_millis(2));
                }
            })
        };
        let paths = ready_rx.recv_timeout(Duration::from_secs(10)).unwrap();
        assert_eq!(paths.len(), 3);

        let out = std::env::temp_dir().join(format!("vfs-paste-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&out);
        std::fs::create_dir_all(out.join("folder")).unwrap();
        for p in &paths {
            let name = p.file_name().unwrap();
            if p.is_dir() {
                for e in std::fs::read_dir(p).unwrap() {
                    let e = e.unwrap();
                    std::fs::copy(e.path(), out.join(name).join(e.file_name())).unwrap();
                }
            } else {
                std::fs::copy(p, out.join(name)).unwrap();
            }
        }
        let expect = |n: u64| (0..n).map(byte).collect::<Vec<_>>();
        assert_eq!(
            std::fs::read(out.join("big.bin")).unwrap(),
            expect(sizes[0])
        );
        assert_eq!(std::fs::read(out.join("empty")).unwrap(), expect(0));
        assert_eq!(
            std::fs::read(out.join("folder/inner.txt")).unwrap(),
            expect(sizes[2])
        );
        // Read-only, and writable once pasted.
        assert!(std::fs::write(paths[0].with_file_name("new"), b"x").is_err());
        let mode = std::os::unix::fs::PermissionsExt::mode(
            &std::fs::metadata(out.join("big.bin"))
                .unwrap()
                .permissions(),
        );
        assert_eq!(mode & 0o200, 0o200);

        stop.store(true, Ordering::Relaxed);
        server.join().unwrap();
        let mountpoint = paths[0].parent().unwrap().parent().unwrap().to_owned();
        drop(Arc::into_inner(vfs).unwrap());
        assert!(!mountpoint.exists(), "left {mountpoint:?} behind");
        let _ = std::fs::remove_dir_all(&out);
    }
}
