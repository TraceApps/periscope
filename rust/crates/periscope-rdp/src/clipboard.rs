//! Clipboard sharing over the RDP clipboard channel (cliprdr): text both
//! ways, and files both ways where the server supports it (Windows does;
//! KDE's krdp is text only). See `files.rs` for the transfers themselves.
//!
//! The channel is callback-driven: IronRDP calls the backend while it is
//! processing a PDU, when the backend has no way to send anything. So the
//! backend only records what needs doing, and the session loop, which owns
//! the connection, carries it out between reads.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};

use std::path::Path;
use std::time::{Duration, Instant};

use ironrdp_cliprdr::backend::CliprdrBackend;
use ironrdp_cliprdr::pdu::{
    ClipboardFormat, ClipboardFormatId, ClipboardFormatName, ClipboardGeneralCapabilityFlags,
    FileContentsRequest, FileContentsResponse, FileDescriptor, FormatDataRequest,
    FormatDataResponse, LockDataId, OwnedFormatDataResponse,
};

use crate::files::{Download, RemoteFile, TransferProgress, Upload};

/// How often progress is reported while a transfer runs.
const PROGRESS_EVERY: Duration = Duration::from_millis(200);

/// Work for the session loop.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum ClipAction {
    /// Tell the server what our clipboard holds (text, or nothing).
    Advertise,
    /// Ask the server for its clipboard in this format.
    Fetch(ClipboardFormatId),
    /// Answer the server's request for our clipboard.
    Respond(Option<String>),
    /// Put these files on the remote's clipboard.
    OfferFiles(Vec<FileDescriptor>),
    /// Answer the server's request for part of a file we offered.
    ServeFile(FileContentsRequest),
}

/// News about files for the UI.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FileClipEvent {
    /// Whether the server takes files over the clipboard.
    Supported(bool),
    /// What the remote's clipboard holds now; empty when no files.
    RemoteFiles(Vec<RemoteFile>),
    Progress(TransferProgress),
    /// The remote's copied files as they can be pasted here, on demand:
    /// paths in a folder that reads them from the remote as they're read
    /// (Linux). Follows [`FileClipEvent::RemoteFiles`] for the same copy.
    LocalCopy(Vec<String>),
    /// The server took (true) or refused the files just offered: once it
    /// has, a paste there gets them.
    Offered(bool),
}

/// State shared between the backend and the session loop.
#[derive(Debug, Default)]
pub(crate) struct ClipShared {
    /// The text this side last offered, served when the server pastes.
    pub(crate) local: Option<String>,
    pub(crate) actions: VecDeque<ClipAction>,
    /// Text that arrived from the server, for the UI.
    pub(crate) received: VecDeque<String>,
    /// File news for the UI.
    pub(crate) file_events: VecDeque<FileClipEvent>,
    /// The files on the remote's clipboard, and the lock that keeps them.
    remote_files: Option<(Vec<FileDescriptor>, Option<u32>)>,
    download: Option<Download>,
    upload: Option<Upload>,
    last_progress: Option<Instant>,
    /// Format lists sent to the server, and answers to them. The answers
    /// come in order, so the answer to the files' list is the one that
    /// brings the count to [`Self::offer_answer`].
    lists_sent: u64,
    lists_answered: u64,
    /// Which answer says the server has the files just offered.
    offer_answer: Option<u64>,
    /// Files were offered and their list hasn't gone out yet.
    offer_queued: bool,
    /// Where the remote's copies can be pasted from here, mounted at the
    /// first one; `vfs_failed` once mounting has failed (no FUSE here).
    #[cfg(target_os = "linux")]
    vfs: Option<crate::vfs::ClipVfs>,
    #[cfg(target_os = "linux")]
    vfs_failed: bool,
}

impl ClipShared {
    /// Called when the user's clipboard changes on this side.
    pub(crate) fn set_local(&mut self, text: String) {
        if self.local.as_deref() == Some(text.as_str()) {
            return;
        }
        self.local = Some(text);
        self.actions.push_back(ClipAction::Advertise);
    }

    /// The formats to advertise for what is held locally.
    pub(crate) fn local_formats(&self) -> Vec<ClipboardFormat> {
        match self.local {
            Some(_) => vec![ClipboardFormat::new(ClipboardFormatId::CF_UNICODETEXT)],
            None => Vec::new(),
        }
    }

    /// Starts saving the remote's copied files into `dir`.
    pub(crate) fn start_download(&mut self, dir: &str) {
        if self.download.as_ref().is_some_and(|d| !d.is_finished()) {
            return;
        }
        let Some((files, data_id)) = self.remote_files.clone() else {
            return;
        };
        match Download::plan(Path::new(dir), &files, data_id) {
            Ok(d) => {
                self.download = Some(d);
                self.report(true);
            }
            Err(e) => self
                .file_events
                .push_back(FileClipEvent::Progress(TransferProgress {
                    finished: true,
                    error: Some(format!("Couldn't save the files: {e}")),
                    ..TransferProgress::default()
                })),
        }
    }

    /// Stops a download under way, keeping the files already saved.
    pub(crate) fn cancel_download(&mut self) {
        if let Some(d) = self.download.as_mut()
            && !d.is_finished()
        {
            d.fail("Canceled");
            self.report(true);
        }
    }

    /// Puts files from this device on the remote's clipboard.
    pub(crate) fn offer_files(&mut self, paths: &[String]) {
        let (upload, descriptors) = Upload::offer(paths);
        if upload.is_empty() {
            return;
        }
        // The server now pastes files, not the text offered before.
        self.local = None;
        self.upload = Some(upload);
        self.offer_queued = true;
        self.actions.push_back(ClipAction::OfferFiles(descriptors));
    }

    /// A format list went to the server: the files just offered, or text.
    pub(crate) fn list_sent(&mut self, files: bool) {
        self.lists_sent += 1;
        if files && std::mem::take(&mut self.offer_queued) {
            self.offer_answer = Some(self.lists_sent);
        }
    }

    /// The server answered a format list; the files' own answer says
    /// whether it has them.
    fn list_answered(&mut self, ok: bool) {
        // More answers than lists would be lists IronRDP sent itself;
        // they aren't ours to count.
        self.lists_answered = (self.lists_answered + 1).min(self.lists_sent);
        if self.offer_answer.is_some_and(|n| self.lists_answered >= n) {
            self.offer_answer = None;
            self.file_events.push_back(FileClipEvent::Offered(ok));
        }
    }

    /// Makes the remote's new copy readable here, and says where once it is.
    #[cfg(target_os = "linux")]
    fn publish_copy(&mut self, files: &[FileDescriptor], data_id: Option<u32>) {
        if self.vfs.is_none() && !self.vfs_failed {
            match crate::vfs::ClipVfs::mount() {
                Ok(v) => self.vfs = Some(v),
                Err(e) => {
                    tracing::warn!("copied files can only be saved here: no FUSE mount ({e})");
                    self.vfs_failed = true;
                }
            }
        }
        if let Some(paths) = self.vfs.as_ref().and_then(|v| v.add_copy(files, data_id)) {
            self.local_copy(paths);
        }
    }

    #[cfg(target_os = "linux")]
    fn local_copy(&mut self, paths: Vec<std::path::PathBuf>) {
        self.file_events.push_back(FileClipEvent::LocalCopy(
            paths
                .into_iter()
                .map(|p| p.to_string_lossy().into_owned())
                .collect(),
        ));
    }

    /// Requests for pieces of the remote's files being read here.
    pub(crate) fn next_copy_requests(&mut self) -> Vec<FileContentsRequest> {
        #[cfg(target_os = "linux")]
        if let Some(v) = self.vfs.as_ref() {
            return v.next_requests();
        }
        Vec::new()
    }

    /// One of [`Self::next_copy_requests`] couldn't be sent.
    pub(crate) fn copy_request_refused(&mut self, stream_id: u32) {
        #[cfg(target_os = "linux")]
        if let Some(paths) = self.vfs.as_ref().and_then(|v| v.refused(stream_id)) {
            self.local_copy(paths);
        }
        #[cfg(not(target_os = "linux"))]
        let _ = stream_id;
    }

    /// The next file request to send, if a download is waiting for one.
    pub(crate) fn next_file_request(&mut self) -> Option<FileContentsRequest> {
        let d = self.download.as_mut()?;
        match d.next_request() {
            Ok(Some(r)) => Some(r),
            Ok(None) => {
                if d.is_finished() {
                    self.report(true);
                    self.download = None;
                }
                None
            }
            Err(e) => {
                d.fail(&format!("Couldn't save a file: {e}"));
                self.report(true);
                self.download = None;
                None
            }
        }
    }

    /// Stops the download after the server refused a request.
    pub(crate) fn fail_download(&mut self, why: &str) {
        if let Some(d) = self.download.as_mut() {
            d.fail(why);
            self.report(true);
            self.download = None;
        }
    }

    /// Answers the server's request for part of an offered file.
    pub(crate) fn serve_file(
        &mut self,
        request: &FileContentsRequest,
    ) -> FileContentsResponse<'static> {
        let Some(up) = self.upload.as_mut() else {
            return FileContentsResponse::new_error(request.stream_id);
        };
        let response = up.serve(request);
        let finished = up.progress.finished;
        self.report(finished);
        response
    }

    /// Queues progress for the UI, at most every [`PROGRESS_EVERY`] unless
    /// [`force`]d.
    fn report(&mut self, force: bool) {
        if !force
            && self
                .last_progress
                .is_some_and(|t| t.elapsed() < PROGRESS_EVERY)
        {
            return;
        }
        let progress = self
            .download
            .as_ref()
            .map(|d| d.progress.clone())
            .or_else(|| self.upload.as_ref().map(|u| u.progress.clone()));
        if let Some(p) = progress {
            self.last_progress = Some(Instant::now());
            self.file_events.push_back(FileClipEvent::Progress(p));
        }
    }

    /// The reply to a server request for `format`.
    pub(crate) fn response_for(text: Option<String>) -> OwnedFormatDataResponse {
        match text {
            Some(t) => OwnedFormatDataResponse::new_unicode_string(&t),
            None => OwnedFormatDataResponse::new_error(),
        }
    }
}

#[derive(Debug)]
pub(crate) struct SessionClipboard {
    shared: Arc<Mutex<ClipShared>>,
    // Required by the trait, for clients that hand the server local paths.
    // This one serves file contents itself, so the path is never used.
    temp_dir: String,
}

impl SessionClipboard {
    pub(crate) fn new(shared: Arc<Mutex<ClipShared>>) -> Self {
        Self {
            shared,
            temp_dir: String::new(),
        }
    }

    fn push(&self, action: ClipAction) {
        self.shared.lock().unwrap().actions.push_back(action);
    }
}

impl ironrdp_core::AsAny for SessionClipboard {
    fn as_any(&self) -> &dyn std::any::Any {
        self
    }

    fn as_any_mut(&mut self) -> &mut dyn std::any::Any {
        self
    }
}

impl CliprdrBackend for SessionClipboard {
    fn temporary_directory(&self) -> &str {
        &self.temp_dir
    }

    fn client_capabilities(&self) -> ClipboardGeneralCapabilityFlags {
        ClipboardGeneralCapabilityFlags::USE_LONG_FORMAT_NAMES
            | ClipboardGeneralCapabilityFlags::STREAM_FILECLIP_ENABLED
            | ClipboardGeneralCapabilityFlags::FILECLIP_NO_FILE_PATHS
            | ClipboardGeneralCapabilityFlags::CAN_LOCK_CLIPDATA
            | ClipboardGeneralCapabilityFlags::HUGE_FILE_SUPPORT_ENABLED
    }

    fn on_ready(&mut self) {}

    fn on_format_list_response(&mut self, ok: bool) {
        self.shared.lock().unwrap().list_answered(ok);
    }

    fn on_request_format_list(&mut self) {
        self.push(ClipAction::Advertise);
    }

    fn on_process_negotiated_capabilities(&mut self, flags: ClipboardGeneralCapabilityFlags) {
        let files = flags.contains(ClipboardGeneralCapabilityFlags::STREAM_FILECLIP_ENABLED);
        self.shared
            .lock()
            .unwrap()
            .file_events
            .push_back(FileClipEvent::Supported(files));
    }

    fn on_remote_copy(&mut self, available_formats: &[ClipboardFormat]) {
        let mut shared = self.shared.lock().unwrap();
        let file_list = available_formats.iter().find(|f| {
            f.name()
                .is_some_and(|n| n.value() == ClipboardFormatName::FILE_LIST.value())
        });
        // Files: fetch the list (names and sizes only) so the UI can offer
        // to save them; the contents wait until the user asks. Only the list:
        // IronRDP matches each reply to the latest request, so asking for
        // text as well would hand the list's reply to the text handler.
        if let Some(f) = file_list {
            shared.actions.push_back(ClipAction::Fetch(f.id()));
            return;
        }
        if shared.remote_files.take().is_some() {
            shared
                .file_events
                .push_back(FileClipEvent::RemoteFiles(Vec::new()));
        }
        // Fetch text straight away rather than waiting for a paste, so the
        // local clipboard follows the remote one like a shared clipboard.
        if available_formats
            .iter()
            .any(|f| f.id() == ClipboardFormatId::CF_UNICODETEXT)
        {
            shared
                .actions
                .push_back(ClipAction::Fetch(ClipboardFormatId::CF_UNICODETEXT));
        }
    }

    fn on_remote_file_list(&mut self, files: &[FileDescriptor], clip_data_id: Option<u32>) {
        let mut shared = self.shared.lock().unwrap();
        shared.remote_files = Some((files.to_vec(), clip_data_id));
        shared.file_events.push_back(FileClipEvent::RemoteFiles(
            files.iter().map(RemoteFile::from_descriptor).collect(),
        ));
        #[cfg(target_os = "linux")]
        shared.publish_copy(files, clip_data_id);
    }

    fn on_format_data_request(&mut self, request: FormatDataRequest) {
        let mut shared = self.shared.lock().unwrap();
        let text = if request.format == ClipboardFormatId::CF_UNICODETEXT {
            shared.local.clone()
        } else {
            None
        };
        shared.actions.push_back(ClipAction::Respond(text));
    }

    fn on_format_data_response(&mut self, response: FormatDataResponse<'_>) {
        if response.is_error() {
            return;
        }
        if let Ok(text) = response.to_unicode_string() {
            let mut shared = self.shared.lock().unwrap();
            // What the server echoes back of our own copy is not news.
            if shared.local.as_deref() != Some(text.as_str()) {
                shared.received.push_back(text);
            }
        }
    }

    fn on_file_contents_request(&mut self, request: FileContentsRequest) {
        self.push(ClipAction::ServeFile(request));
    }

    fn on_file_contents_response(&mut self, response: FileContentsResponse<'_>) {
        let mut shared = self.shared.lock().unwrap();
        #[cfg(target_os = "linux")]
        if response.stream_id() >= crate::vfs::STREAM_BASE {
            let answer = shared.vfs.as_ref().and_then(|v| {
                v.on_response(response.stream_id(), response.is_error(), response.data())
            });
            if let Some(paths) = answer {
                shared.local_copy(paths);
            }
            return;
        }
        let Some(d) = shared.download.as_mut() else {
            return;
        };
        let failed = d.on_response(&response).is_err();
        shared.report(failed);
        if failed {
            shared.download = None;
        }
    }

    fn on_lock(&mut self, _: LockDataId) {}

    fn on_unlock(&mut self, _: LockDataId) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    fn backend() -> (SessionClipboard, Arc<Mutex<ClipShared>>) {
        let shared = Arc::new(Mutex::new(ClipShared::default()));
        (SessionClipboard::new(shared.clone()), shared)
    }

    #[test]
    fn a_remote_text_copy_is_fetched() {
        let (mut b, shared) = backend();
        b.on_remote_copy(&[
            ClipboardFormat::new(ClipboardFormatId::new(49_000)),
            ClipboardFormat::new(ClipboardFormatId::CF_UNICODETEXT),
        ]);
        assert_eq!(
            shared.lock().unwrap().actions.pop_front(),
            Some(ClipAction::Fetch(ClipboardFormatId::CF_UNICODETEXT))
        );
    }

    #[test]
    fn a_copy_with_files_fetches_only_the_file_list() {
        let (mut b, shared) = backend();
        let list = ClipboardFormat::new(ClipboardFormatId::new(49_158))
            .with_name(ClipboardFormatName::FILE_LIST);
        b.on_remote_copy(&[
            ClipboardFormat::new(ClipboardFormatId::CF_UNICODETEXT),
            list,
        ]);
        let s = shared.lock().unwrap();
        assert_eq!(
            s.actions.iter().cloned().collect::<Vec<_>>(),
            vec![ClipAction::Fetch(ClipboardFormatId::new(49_158))]
        );
    }

    #[test]
    fn a_remote_copy_without_text_is_ignored() {
        let (mut b, shared) = backend();
        b.on_remote_copy(&[ClipboardFormat::new(ClipboardFormatId::new(8))]);
        assert!(shared.lock().unwrap().actions.is_empty());
    }

    #[test]
    fn requests_are_answered_with_the_local_text_only() {
        let (mut b, shared) = backend();
        shared.lock().unwrap().set_local("hello".to_owned());
        shared.lock().unwrap().actions.clear();

        b.on_format_data_request(FormatDataRequest {
            format: ClipboardFormatId::CF_UNICODETEXT,
        });
        b.on_format_data_request(FormatDataRequest {
            format: ClipboardFormatId::new(8),
        });
        let mut s = shared.lock().unwrap();
        assert_eq!(
            s.actions.pop_front(),
            Some(ClipAction::Respond(Some("hello".to_owned())))
        );
        assert_eq!(s.actions.pop_front(), Some(ClipAction::Respond(None)));
    }

    #[test]
    fn setting_the_same_text_twice_advertises_once() {
        let (_, shared) = backend();
        let mut s = shared.lock().unwrap();
        s.set_local("a".to_owned());
        s.set_local("a".to_owned());
        assert_eq!(s.actions.len(), 1);
        assert_eq!(s.local_formats().len(), 1);
    }

    #[test]
    fn text_round_trips_through_the_wire_format() {
        let (mut b, shared) = backend();
        let owned = ClipShared::response_for(Some("naïve – 日本".to_owned()));
        b.on_format_data_response(FormatDataResponse::new_data(owned.data().to_vec()));
        assert_eq!(
            shared.lock().unwrap().received.pop_front().as_deref(),
            Some("naïve – 日本")
        );
    }

    #[test]
    fn the_files_are_taken_on_their_own_answer_not_an_earlier_one() {
        let (mut b, shared) = backend();
        let dir = std::env::temp_dir().join(format!("clip-offer-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let f = dir.join("a.txt");
        std::fs::write(&f, b"x").unwrap();
        {
            let mut s = shared.lock().unwrap();
            // Text went out just before the drop, and is still unanswered.
            s.list_sent(false);
            s.offer_files(&[f.to_string_lossy().into_owned()]);
            s.list_sent(true);
        }
        let offered = |shared: &Arc<Mutex<ClipShared>>| {
            shared
                .lock()
                .unwrap()
                .file_events
                .iter()
                .filter(|e| matches!(e, FileClipEvent::Offered(_)))
                .count()
        };
        b.on_format_list_response(true);
        assert_eq!(offered(&shared), 0, "the text's answer isn't the files'");
        b.on_format_list_response(true);
        assert_eq!(offered(&shared), 1);
        assert!(
            shared
                .lock()
                .unwrap()
                .file_events
                .contains(&FileClipEvent::Offered(true))
        );
        // Later answers (more text) say nothing more about the files.
        shared.lock().unwrap().list_sent(false);
        b.on_format_list_response(true);
        assert_eq!(offered(&shared), 1);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
