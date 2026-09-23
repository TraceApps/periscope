//! Plain-text clipboard sharing over the RDP clipboard channel (cliprdr).
//!
//! The channel is callback-driven: IronRDP calls the backend while it is
//! processing a PDU, when the backend has no way to send anything. So the
//! backend only records what needs doing, and the session loop, which owns
//! the connection, carries it out between reads.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};

use ironrdp_cliprdr::backend::CliprdrBackend;
use ironrdp_cliprdr::pdu::{
    ClipboardFormat, ClipboardFormatId, ClipboardGeneralCapabilityFlags, FileContentsRequest,
    FileContentsResponse, FormatDataRequest, FormatDataResponse, LockDataId,
    OwnedFormatDataResponse,
};

/// Work for the session loop.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum ClipAction {
    /// Tell the server what our clipboard holds (text, or nothing).
    Advertise,
    /// Ask the server for its clipboard in this format.
    Fetch(ClipboardFormatId),
    /// Answer the server's request for our clipboard.
    Respond(Option<String>),
}

/// State shared between the backend and the session loop.
#[derive(Debug, Default)]
pub(crate) struct ClipShared {
    /// The text this side last offered, served when the server pastes.
    pub(crate) local: Option<String>,
    pub(crate) actions: VecDeque<ClipAction>,
    /// Text that arrived from the server, for the UI.
    pub(crate) received: VecDeque<String>,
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

    /// The reply to a server request for `format`.
    pub(crate) fn response_for(text: Option<String>) -> OwnedFormatDataResponse {
        match text {
            Some(t) => OwnedFormatDataResponse::new_unicode_string(&t),
            None => OwnedFormatDataResponse::new_error(),
        }
    }
}

#[derive(Debug)]
pub(crate) struct TextClipboard {
    shared: Arc<Mutex<ClipShared>>,
    // Required by the trait for file transfers, which this backend does not
    // offer; the empty path is never used.
    temp_dir: String,
}

impl TextClipboard {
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

impl ironrdp_core::AsAny for TextClipboard {
    fn as_any(&self) -> &dyn std::any::Any {
        self
    }

    fn as_any_mut(&mut self) -> &mut dyn std::any::Any {
        self
    }
}

impl CliprdrBackend for TextClipboard {
    fn temporary_directory(&self) -> &str {
        &self.temp_dir
    }

    fn client_capabilities(&self) -> ClipboardGeneralCapabilityFlags {
        ClipboardGeneralCapabilityFlags::USE_LONG_FORMAT_NAMES
    }

    fn on_ready(&mut self) {}

    fn on_request_format_list(&mut self) {
        self.push(ClipAction::Advertise);
    }

    fn on_process_negotiated_capabilities(&mut self, _: ClipboardGeneralCapabilityFlags) {}

    fn on_remote_copy(&mut self, available_formats: &[ClipboardFormat]) {
        // Fetch text straight away rather than waiting for a paste, so the
        // local clipboard follows the remote one like a shared clipboard.
        if available_formats
            .iter()
            .any(|f| f.id() == ClipboardFormatId::CF_UNICODETEXT)
        {
            self.push(ClipAction::Fetch(ClipboardFormatId::CF_UNICODETEXT));
        }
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

    fn on_file_contents_request(&mut self, _: FileContentsRequest) {}

    fn on_file_contents_response(&mut self, _: FileContentsResponse<'_>) {}

    fn on_lock(&mut self, _: LockDataId) {}

    fn on_unlock(&mut self, _: LockDataId) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    fn backend() -> (TextClipboard, Arc<Mutex<ClipShared>>) {
        let shared = Arc::new(Mutex::new(ClipShared::default()));
        (TextClipboard::new(shared.clone()), shared)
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
}
