//! Files over the RDP clipboard: saving what the remote copied, and serving
//! what this device offers.
//!
//! The protocol is receiver-driven. The side that wants a file asks for one
//! byte range at a time and the other answers with exactly that range, so a
//! download here is a sequence of range requests written straight to disk
//! (never the whole file in memory), and an upload is answering the server's
//! range requests from the files the user picked.

use std::collections::{HashMap, HashSet, VecDeque};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Component, Path, PathBuf};

use ironrdp_cliprdr::pdu::{
    ClipboardFileAttributes, FileContentsFlags, FileContentsRequest, FileContentsResponse,
    FileDescriptor,
};

/// How much to ask for at once. Big enough that round trips over a VPN do
/// not dominate, small enough to keep each response PDU reasonable.
const CHUNK: u32 = 1024 * 1024;

/// The most a single range answer may carry, whatever the server asks for.
const MAX_SERVE: u32 = 8 * 1024 * 1024;

/// Seconds between 1601-01-01 (FILETIME's epoch) and 1970-01-01.
const FILETIME_UNIX_OFFSET: u64 = 11_644_473_600;

/// A file or folder the remote has on its clipboard, for the UI.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RemoteFile {
    /// Its path within what was copied, `/`-separated.
    pub path: String,
    pub size: Option<u64>,
    pub directory: bool,
}

impl RemoteFile {
    pub(crate) fn from_descriptor(d: &FileDescriptor) -> Self {
        let directory = d
            .attributes
            .is_some_and(|a| a.contains(ClipboardFileAttributes::DIRECTORY));
        Self {
            path: wire_path(d).join("/"),
            size: if directory { None } else { d.file_size },
            directory,
        }
    }
}

/// How a transfer is going.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct TransferProgress {
    /// This device sending files to the remote, rather than saving its.
    pub upload: bool,
    pub done: u64,
    pub total: u64,
    pub files_done: u32,
    pub files_total: u32,
    pub finished: bool,
    pub error: Option<String>,
    /// Where a finished download went: the folder, and each saved file's
    /// path within it, `/`-separated.
    pub root: Option<String>,
    pub saved: Vec<String>,
}

/// A descriptor's path components: its relative folder (which uses `\`)
/// then its name, with anything that could leave the destination dropped.
pub(crate) fn wire_path(d: &FileDescriptor) -> Vec<String> {
    let mut parts = Vec::new();
    let joined = match &d.relative_path {
        Some(p) if !p.is_empty() => format!("{p}\\{}", d.name),
        _ => d.name.clone(),
    };
    for part in joined.split(['\\', '/']) {
        let part = part.trim();
        if part.is_empty() || part == "." || part == ".." || part.contains(':') {
            continue;
        }
        parts.push(part.to_owned());
    }
    parts
}

/// `name`, or `name (2)`, `name (3)`... whichever does not exist in `dir`
/// and has not been handed out already.
fn unique_name(dir: &Path, name: &str, taken: &HashSet<String>) -> String {
    let (stem, ext) = match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    };
    let mut n = 1;
    loop {
        let candidate = if n == 1 {
            name.to_owned()
        } else {
            format!("{stem} ({n}){ext}")
        };
        if !taken.contains(&candidate) && !dir.join(&candidate).exists() {
            return candidate;
        }
        n += 1;
    }
}

/// One file of a download, planned.
#[derive(Debug)]
struct Planned {
    index: i32,
    /// Path within the destination, as components.
    parts: Vec<String>,
    size: Option<u64>,
}

#[derive(Debug)]
struct Current {
    index: i32,
    path: PathBuf,
    relative: String,
    file: File,
    size: Option<u64>,
    offset: u64,
    /// The stream id of the request in flight, if any.
    waiting: Option<u32>,
}

/// Saves the remote's copied files into a folder.
#[derive(Debug)]
pub(crate) struct Download {
    root: PathBuf,
    queue: VecDeque<Planned>,
    current: Option<Current>,
    data_id: Option<u32>,
    next_stream: u32,
    pub(crate) progress: TransferProgress,
}

impl Download {
    /// Plans saving `files` into `root`: folders are made now, and a name
    /// already there gets a number rather than being overwritten.
    pub(crate) fn plan(
        root: &Path,
        files: &[FileDescriptor],
        data_id: Option<u32>,
    ) -> std::io::Result<Self> {
        std::fs::create_dir_all(root)?;
        // Each top-level name that is taken is renamed once, and everything
        // under it follows.
        let mut renamed: HashMap<String, String> = HashMap::new();
        let mut taken: HashSet<String> = HashSet::new();
        let mut queue = VecDeque::new();
        let mut total = 0u64;
        for (i, d) in files.iter().enumerate() {
            let mut parts = wire_path(d);
            let Some(top) = parts.first().cloned() else {
                continue;
            };
            let top = renamed
                .entry(top.clone())
                .or_insert_with(|| {
                    let name = unique_name(root, &top, &taken);
                    taken.insert(name.clone());
                    name
                })
                .clone();
            parts[0] = top;
            let directory = d
                .attributes
                .is_some_and(|a| a.contains(ClipboardFileAttributes::DIRECTORY));
            if directory {
                std::fs::create_dir_all(join(root, &parts))?;
                continue;
            }
            total = total.saturating_add(d.file_size.unwrap_or(0));
            queue.push_back(Planned {
                index: i32::try_from(i).unwrap_or(i32::MAX),
                parts,
                size: d.file_size,
            });
        }
        Ok(Self {
            root: root.to_owned(),
            progress: TransferProgress {
                total,
                files_total: u32::try_from(queue.len()).unwrap_or(u32::MAX),
                root: Some(root.to_string_lossy().into_owned()),
                ..TransferProgress::default()
            },
            queue,
            current: None,
            data_id,
            next_stream: 1,
        })
    }

    pub(crate) fn is_finished(&self) -> bool {
        self.progress.finished
    }

    /// The next request to send, or None while one is in flight or when
    /// there is nothing left.
    pub(crate) fn next_request(&mut self) -> std::io::Result<Option<FileContentsRequest>> {
        if self.progress.finished {
            return Ok(None);
        }
        loop {
            if self.current.is_none() {
                let Some(next) = self.queue.pop_front() else {
                    self.progress.finished = true;
                    return Ok(None);
                };
                let path = join(&self.root, &next.parts);
                if let Some(parent) = path.parent() {
                    std::fs::create_dir_all(parent)?;
                }
                let file = File::create(&path)?;
                self.current = Some(Current {
                    index: next.index,
                    path,
                    relative: next.parts.join("/"),
                    file,
                    size: next.size,
                    offset: 0,
                    waiting: None,
                });
            }
            let current = self.current.as_mut().expect("set above");
            if current.waiting.is_some() {
                return Ok(None);
            }
            let stream_id = self.next_stream;
            match current.size {
                None => {
                    self.next_stream = self.next_stream.wrapping_add(1).max(1);
                    current.waiting = Some(stream_id);
                    return Ok(Some(FileContentsRequest {
                        stream_id,
                        index: current.index,
                        flags: FileContentsFlags::SIZE,
                        position: 0,
                        requested_size: 8,
                        data_id: self.data_id,
                    }));
                }
                Some(size) if current.offset >= size => {
                    self.finish_current()?;
                    continue;
                }
                Some(size) => {
                    self.next_stream = self.next_stream.wrapping_add(1).max(1);
                    current.waiting = Some(stream_id);
                    let left = size - current.offset;
                    return Ok(Some(FileContentsRequest {
                        stream_id,
                        index: current.index,
                        flags: FileContentsFlags::RANGE,
                        position: current.offset,
                        requested_size: u32::try_from(left.min(u64::from(CHUNK))).unwrap_or(CHUNK),
                        data_id: self.data_id,
                    }));
                }
            }
        }
    }

    fn finish_current(&mut self) -> std::io::Result<()> {
        if let Some(mut c) = self.current.take() {
            c.file.flush()?;
            self.progress.files_done += 1;
            self.progress.saved.push(c.relative);
        }
        Ok(())
    }

    /// Takes the server's answer. An error stops the download and removes
    /// the file it was writing.
    pub(crate) fn on_response(
        &mut self,
        response: &FileContentsResponse<'_>,
    ) -> Result<(), String> {
        let Some(current) = self.current.as_mut() else {
            return Ok(());
        };
        if current.waiting != Some(response.stream_id()) {
            return Ok(());
        }
        current.waiting = None;
        if response.is_error() {
            return Err(self.fail("The remote couldn't read a file."));
        }
        match current.size {
            None => match response.data_as_size() {
                Ok(size) => {
                    current.size = Some(size);
                    self.progress.total = self.progress.total.saturating_add(size);
                    Ok(())
                }
                Err(_) => Err(self.fail("The remote sent a damaged reply.")),
            },
            Some(_) => {
                let data = response.data();
                if data.is_empty() {
                    return Err(self.fail("The remote stopped sending a file."));
                }
                if let Err(e) = current.file.write_all(data) {
                    return Err(self.fail(&format!("Couldn't save a file: {e}")));
                }
                current.offset += data.len() as u64;
                self.progress.done = self.progress.done.saturating_add(data.len() as u64);
                Ok(())
            }
        }
    }

    /// Stops, removing the file being written, and says why.
    pub(crate) fn fail(&mut self, why: &str) -> String {
        if let Some(c) = self.current.take() {
            drop(c.file);
            let _ = std::fs::remove_file(&c.path);
        }
        self.queue.clear();
        self.progress.finished = true;
        self.progress.error = Some(why.to_owned());
        why.to_owned()
    }
}

fn join(root: &Path, parts: &[String]) -> PathBuf {
    let mut p = root.to_owned();
    for part in parts {
        // wire_path already dropped anything unsafe; this is the backstop.
        if Path::new(part)
            .components()
            .all(|c| matches!(c, Component::Normal(_)))
        {
            p.push(part);
        }
    }
    p
}

/// Files this device put on the remote's clipboard, served on request.
#[derive(Debug)]
pub(crate) struct Upload {
    /// One per descriptor offered, in the same order: the file behind it,
    /// or None for a folder.
    files: Vec<Option<(PathBuf, u64)>>,
    served: Vec<u64>,
    pub(crate) progress: TransferProgress,
}

/// The most entries one offer carries, so copying a whole drive's worth by
/// mistake can't take the session with it.
const MAX_OFFERED: usize = 20_000;

/// The protocol's limit on a path within what was copied, in UTF-16 units
/// (260, with the terminator).
const MAX_WIRE_PATH: usize = 259;

impl Upload {
    /// Describes `paths` for the remote: files, and folders with everything
    /// in them (their own folders included, not following symlinks).
    /// Anything unreadable, or whose path is too long for the protocol, is
    /// left out.
    pub(crate) fn offer(paths: &[String]) -> (Self, Vec<FileDescriptor>) {
        let mut offer = Offer::default();
        let mut names: HashSet<String> = HashSet::new();
        for p in paths {
            let path = PathBuf::from(p);
            // What was picked or copied itself is followed if it's a link;
            // links inside a folder are not.
            let Ok(meta) = std::fs::metadata(&path) else {
                continue;
            };
            let Some(name) = path.file_name().map(|n| n.to_string_lossy().into_owned()) else {
                continue;
            };
            // Two picked files can share a name; the remote needs them apart.
            let name = unique_name(Path::new(""), &name, &names);
            names.insert(name.clone());
            if meta.is_dir() {
                offer.folder(&path, None, &name);
            } else if meta.is_file() {
                offer.file(&path, &meta, None, &name);
            }
        }
        let total = offer.files.iter().flatten().map(|(_, s)| *s).sum();
        let upload = Self {
            served: vec![0; offer.files.len()],
            progress: TransferProgress {
                upload: true,
                total,
                files_total: u32::try_from(offer.files.iter().flatten().count())
                    .unwrap_or(u32::MAX),
                ..TransferProgress::default()
            },
            files: offer.files,
        };
        (upload, offer.descriptors)
    }

    pub(crate) fn is_empty(&self) -> bool {
        self.files.is_empty()
    }

    /// Answers one of the server's requests.
    pub(crate) fn serve(&mut self, request: &FileContentsRequest) -> FileContentsResponse<'static> {
        let stream = request.stream_id;
        // A folder has no contents to ask for.
        let Some((path, size)) = usize::try_from(request.index)
            .ok()
            .and_then(|i| self.files.get(i))
            .cloned()
            .flatten()
        else {
            return FileContentsResponse::new_error(stream);
        };
        if request.flags.contains(FileContentsFlags::SIZE) {
            return FileContentsResponse::new_size_response(stream, size);
        }
        let want = request.requested_size.min(MAX_SERVE);
        let read = || -> std::io::Result<Vec<u8>> {
            let mut f = File::open(&path)?;
            f.seek(SeekFrom::Start(request.position))?;
            let mut buf = Vec::with_capacity(want as usize);
            f.take(u64::from(want)).read_to_end(&mut buf)?;
            Ok(buf)
        };
        match read() {
            Ok(data) => {
                let i = request.index as usize;
                let end = request.position + data.len() as u64;
                if end > self.served[i] {
                    self.served[i] = end;
                }
                self.progress.done = self.served.iter().sum();
                self.progress.files_done = u32::try_from(
                    self.served
                        .iter()
                        .zip(&self.files)
                        .filter(|(s, f)| f.as_ref().is_some_and(|(_, len)| **s >= *len))
                        .count(),
                )
                .unwrap_or(u32::MAX);
                self.progress.finished = self.progress.done >= self.progress.total;
                FileContentsResponse::new_data_response(stream, data)
            }
            Err(_) => FileContentsResponse::new_error(stream),
        }
    }
}

/// What [`Upload::offer`] builds up: descriptors, and the file behind each.
#[derive(Default)]
struct Offer {
    descriptors: Vec<FileDescriptor>,
    files: Vec<Option<(PathBuf, u64)>>,
}

impl Offer {
    fn full(&self) -> bool {
        self.descriptors.len() >= MAX_OFFERED
    }

    fn fits(folder: Option<&str>, name: &str) -> bool {
        let len = folder.map_or(0, |f| f.encode_utf16().count() + 1);
        len + name.encode_utf16().count() <= MAX_WIRE_PATH
    }

    fn describe(
        folder: Option<&str>,
        name: &str,
        attributes: ClipboardFileAttributes,
    ) -> FileDescriptor {
        let d = FileDescriptor::new(name).with_attributes(attributes);
        match folder {
            Some(f) => d.with_relative_path(f),
            None => d,
        }
    }

    fn file(&mut self, path: &Path, meta: &std::fs::Metadata, folder: Option<&str>, name: &str) {
        if self.full() || !Self::fits(folder, name) {
            return;
        }
        let mut d = Self::describe(folder, name, ClipboardFileAttributes::ARCHIVE)
            .with_file_size(meta.len());
        if let Some(t) = meta
            .modified()
            .ok()
            .and_then(|m| m.duration_since(std::time::UNIX_EPOCH).ok())
        {
            d = d.with_last_write_time(
                (t.as_secs() + FILETIME_UNIX_OFFSET) * 10_000_000
                    + u64::from(t.subsec_nanos() / 100),
            );
        }
        self.descriptors.push(d);
        self.files.push(Some((path.to_owned(), meta.len())));
    }

    /// The folder itself, then what is in it, as the remote recreates it.
    fn folder(&mut self, path: &Path, parent: Option<&str>, name: &str) {
        if self.full() || !Self::fits(parent, name) {
            return;
        }
        self.descriptors.push(Self::describe(
            parent,
            name,
            ClipboardFileAttributes::DIRECTORY,
        ));
        self.files.push(None);
        let here = match parent {
            Some(p) => format!("{p}\\{name}"),
            None => name.to_owned(),
        };
        let Ok(entries) = std::fs::read_dir(path) else {
            return;
        };
        let mut entries: Vec<_> = entries.flatten().collect();
        entries.sort_by_key(|e| e.file_name());
        for entry in entries {
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            let child = entry.file_name().to_string_lossy().into_owned();
            if kind.is_dir() {
                self.folder(&entry.path(), Some(&here), &child);
            } else if kind.is_file()
                && let Ok(meta) = entry.metadata()
            {
                self.file(&entry.path(), &meta, Some(&here), &child);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(tag: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("periscope-files-{}-{tag}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn answer(d: &mut Download, data: &[u8]) {
        let req = d.next_request().unwrap().expect("a request");
        let resp = if req.flags.contains(FileContentsFlags::SIZE) {
            FileContentsResponse::new_size_response(req.stream_id, data.len() as u64)
        } else {
            let start = req.position as usize;
            let end = start + req.requested_size as usize;
            FileContentsResponse::new_data_response(req.stream_id, data[start..end].to_vec())
        };
        d.on_response(&resp).unwrap();
    }

    #[test]
    fn saves_files_and_folders_without_overwriting() {
        let root = temp("save");
        std::fs::write(root.join("report.txt"), b"old").unwrap();
        let files = vec![
            FileDescriptor::new("report.txt").with_file_size(5),
            FileDescriptor::new("Photos").with_attributes(ClipboardFileAttributes::DIRECTORY),
            FileDescriptor::new("a.jpg")
                .with_relative_path("Photos")
                .with_file_size(3),
            FileDescriptor::new("empty.bin").with_file_size(0),
        ];
        let mut d = Download::plan(&root, &files, None).unwrap();
        answer(&mut d, b"hello");
        answer(&mut d, b"jpg");
        assert_eq!(d.next_request().unwrap(), None);
        assert!(d.is_finished());
        assert_eq!(std::fs::read(root.join("report.txt")).unwrap(), b"old");
        assert_eq!(
            std::fs::read(root.join("report (2).txt")).unwrap(),
            b"hello"
        );
        assert_eq!(std::fs::read(root.join("Photos/a.jpg")).unwrap(), b"jpg");
        assert_eq!(std::fs::read(root.join("empty.bin")).unwrap(), b"");
        assert_eq!(
            d.progress.saved,
            vec!["report (2).txt", "Photos/a.jpg", "empty.bin"]
        );
        assert_eq!(d.progress.done, 8);
    }

    #[test]
    fn asks_for_the_size_when_the_list_has_none() {
        let root = temp("size");
        let files = vec![FileDescriptor::new("x.bin")];
        let mut d = Download::plan(&root, &files, Some(7)).unwrap();
        let data = vec![9u8; (CHUNK as usize) + 10];
        let first = d.next_request().unwrap().unwrap();
        assert!(first.flags.contains(FileContentsFlags::SIZE));
        assert_eq!(first.data_id, Some(7));
        d.on_response(&FileContentsResponse::new_size_response(
            first.stream_id,
            data.len() as u64,
        ))
        .unwrap();
        answer(&mut d, &data);
        let last = d.next_request().unwrap().unwrap();
        assert_eq!(
            last.requested_size, 10,
            "the last range stays inside the file"
        );
        d.on_response(&FileContentsResponse::new_data_response(
            last.stream_id,
            data[CHUNK as usize..].to_vec(),
        ))
        .unwrap();
        assert_eq!(d.next_request().unwrap(), None);
        assert_eq!(std::fs::read(root.join("x.bin")).unwrap(), data);
    }

    #[test]
    fn a_failed_read_stops_and_removes_the_partial_file() {
        let root = temp("fail");
        let files = vec![
            FileDescriptor::new("a.bin").with_file_size(4),
            FileDescriptor::new("b.bin").with_file_size(4),
        ];
        let mut d = Download::plan(&root, &files, None).unwrap();
        let req = d.next_request().unwrap().unwrap();
        assert!(
            d.on_response(&FileContentsResponse::new_error(req.stream_id))
                .is_err()
        );
        assert!(d.is_finished());
        assert!(d.progress.error.is_some());
        assert!(!root.join("a.bin").exists());
        assert_eq!(d.next_request().unwrap(), None);
    }

    #[test]
    fn remote_names_cannot_leave_the_folder() {
        let d = FileDescriptor::new("evil.txt").with_relative_path("..\\..\\C:\\Windows");
        assert_eq!(wire_path(&d), vec!["Windows", "evil.txt"]);
        let d = FileDescriptor::new("..");
        assert!(wire_path(&d).is_empty());
    }

    #[test]
    fn offered_files_are_served_by_range() {
        let dir = temp("serve");
        let a = dir.join("a.txt");
        std::fs::write(&a, b"0123456789").unwrap();
        std::fs::create_dir_all(dir.join("folder")).unwrap();
        let (mut up, descriptors) = Upload::offer(&[
            a.to_string_lossy().into_owned(),
            dir.join("folder").to_string_lossy().into_owned(),
            dir.join("missing").to_string_lossy().into_owned(),
        ]);
        // The folder comes too (empty, it's just itself); what's missing
        // doesn't.
        assert_eq!(descriptors.len(), 2);
        assert_eq!(descriptors[0].name, "a.txt");
        assert_eq!(descriptors[0].file_size, Some(10));
        assert_eq!(descriptors[1].name, "folder");
        let size = up.serve(&FileContentsRequest {
            stream_id: 1,
            index: 0,
            flags: FileContentsFlags::SIZE,
            position: 0,
            requested_size: 8,
            data_id: None,
        });
        assert_eq!(size.data_as_size().unwrap(), 10);
        let range = up.serve(&FileContentsRequest {
            stream_id: 2,
            index: 0,
            flags: FileContentsFlags::RANGE,
            position: 4,
            requested_size: 100,
            data_id: None,
        });
        assert_eq!(range.data(), b"456789");
        assert_eq!(up.progress.done, 10);
        assert!(up.progress.finished);
        let bad = up.serve(&FileContentsRequest {
            stream_id: 3,
            index: 5,
            flags: FileContentsFlags::RANGE,
            position: 0,
            requested_size: 1,
            data_id: None,
        });
        assert!(bad.is_error());
    }

    /// Serves every request `download` makes from `upload`, as the two ends
    /// of a paste would.
    fn transfer(upload: &mut Upload, download: &mut Download) {
        for _ in 0..10_000 {
            let Some(req) = download.next_request().unwrap() else {
                if download.is_finished() {
                    return;
                }
                continue;
            };
            let resp = upload.serve(&req);
            download.on_response(&resp).unwrap();
        }
        panic!("the transfer never finished");
    }

    #[test]
    fn a_folder_is_offered_with_everything_in_it_and_arrives_whole() {
        let src = temp("offer-src");
        std::fs::create_dir_all(src.join("photos/2026/summer")).unwrap();
        std::fs::create_dir_all(src.join("photos/empty")).unwrap();
        std::fs::write(src.join("photos/a.jpg"), b"aaa").unwrap();
        std::fs::write(src.join("photos/2026/b.jpg"), vec![7u8; 3_000_000]).unwrap();
        std::fs::write(src.join("photos/2026/summer/c.txt"), b"sun").unwrap();
        std::fs::write(src.join("notes.txt"), b"hello").unwrap();
        // A link inside a folder is not followed out of it.
        #[cfg(unix)]
        std::os::unix::fs::symlink("/etc", src.join("photos/etc")).unwrap();

        let (mut upload, descriptors) = Upload::offer(&[
            src.join("photos").to_string_lossy().into_owned(),
            src.join("notes.txt").to_string_lossy().into_owned(),
        ]);
        let listed: Vec<(String, bool)> = descriptors
            .iter()
            .map(|d| {
                let dir = d
                    .attributes
                    .is_some_and(|a| a.contains(ClipboardFileAttributes::DIRECTORY));
                (wire_path(d).join("/"), dir)
            })
            .collect();
        assert_eq!(
            listed,
            vec![
                ("photos".to_owned(), true),
                ("photos/2026".to_owned(), true),
                ("photos/2026/b.jpg".to_owned(), false),
                ("photos/2026/summer".to_owned(), true),
                ("photos/2026/summer/c.txt".to_owned(), false),
                ("photos/a.jpg".to_owned(), false),
                ("photos/empty".to_owned(), true),
                ("notes.txt".to_owned(), false),
            ],
            "folders before what is in them, and no link followed"
        );
        assert_eq!(upload.progress.files_total, 4);

        let dest = temp("offer-dest");
        let mut download = Download::plan(&dest, &descriptors, None).unwrap();
        transfer(&mut upload, &mut download);
        assert!(
            download.progress.error.is_none(),
            "{:?}",
            download.progress.error
        );
        assert_eq!(std::fs::read(dest.join("photos/a.jpg")).unwrap(), b"aaa");
        assert_eq!(
            std::fs::read(dest.join("photos/2026/b.jpg")).unwrap(),
            vec![7u8; 3_000_000]
        );
        assert_eq!(
            std::fs::read(dest.join("photos/2026/summer/c.txt")).unwrap(),
            b"sun"
        );
        assert!(dest.join("photos/empty").is_dir());
        assert_eq!(std::fs::read(dest.join("notes.txt")).unwrap(), b"hello");
        assert!(upload.progress.finished);
        assert_eq!(upload.progress.files_done, 4);
    }

    #[test]
    fn asking_for_a_folders_contents_is_refused() {
        let src = temp("offer-folder-only");
        std::fs::create_dir_all(src.join("f")).unwrap();
        let (mut upload, descriptors) =
            Upload::offer(&[src.join("f").to_string_lossy().into_owned()]);
        assert_eq!(descriptors.len(), 1);
        let resp = upload.serve(&FileContentsRequest {
            stream_id: 1,
            index: 0,
            flags: FileContentsFlags::SIZE,
            position: 0,
            requested_size: 8,
            data_id: None,
        });
        assert!(resp.is_error());
    }
}
