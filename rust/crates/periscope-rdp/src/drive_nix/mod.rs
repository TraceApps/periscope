//! The POSIX drive-redirection backend from IronRDP's ironrdp-rdpdr-native
//! (crates/ironrdp-rdpdr-native/src/nix/, revision b0e9b19e, the one this
//! crate's IronRDP is pinned to), copied because that crate builds it for
//! Linux and macOS only, and Android is neither (though it is POSIX, and
//! nix supports it). Re-copy these files with every IronRDP bump.
//!
//! Copied as they are: every path the server sends resolves beneath the
//! shared folder and never follows a link out of it, a FIFO or device is
//! never opened (so the session can't block on one), and the server can't
//! hold more than a quarter of this process's file descriptors. Only the
//! drive is used here; the virtual printer comes along because the backend
//! names it, and Periscope never announces one.
//!
//! Changed only where 32-bit Android (armeabi-v7a) differs, each marked
//! "Periscope:": a file's device and inode are kept as u64 (its stat has
//! them wider than its dev_t and ino_t), stat's mode and times are cast to
//! what nix takes, and a new end of file is set with `File::set_len`
//! (ftruncate64), as its off_t is 32 bits.
//!
//! The IronRDP authors' work, used under the MIT license (the text is in
//! third_party/ironrdp-rdpdr-native/LICENSE-MIT; IronRDP is MIT or Apache-2.0).
#![allow(clippy::all, unused_qualifications, dead_code, unused_imports)]

pub mod backend;
// Periscope: here rather than at the crate root, for the same reason.
mod download_policy;
mod locks;
mod path;
pub mod printer;
mod wildcard;
