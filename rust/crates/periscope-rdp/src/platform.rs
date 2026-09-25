//! What the server says it runs.
//!
//! Every RDP server sends its capabilities while the connection is set up,
//! and the General capability set names its platform: Windows servers say
//! Windows, while KDE's krdp and other FreeRDP servers say Unix. IronRDP
//! reads them to set the session up and doesn't hand them on, so this taps
//! the decrypted stream, finds the server's Demand Active PDU, and keeps the
//! platform. It stops looking once it has it, or after the first few frames.

use std::io::{Read, Write};
use std::sync::{Arc, Mutex};

use ironrdp_pdu::rdp::capability_sets::{CapabilitySet, MajorPlatformType};
use ironrdp_pdu::rdp::headers::ShareControlPdu;

/// What a server's platform field comes to, for the app.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ServerPlatform {
    Windows,
    /// Linux and the other Unixes; krdp and xrdp say this.
    Unix,
    Mac,
    Other,
}

impl ServerPlatform {
    fn from_major(m: MajorPlatformType) -> Option<Self> {
        Some(match m {
            MajorPlatformType::WINDOWS => Self::Windows,
            MajorPlatformType::UNIX => Self::Unix,
            MajorPlatformType::OSX | MajorPlatformType::MACINTOSH => Self::Mac,
            MajorPlatformType::UNSPECIFIED => return None,
            _ => Self::Other,
        })
    }
}

/// Frames looked at before giving up: the Demand Active comes early, after
/// licensing.
const MAX_FRAMES: usize = 64;

/// A stream that passes everything through, reading the server's platform
/// from its Demand Active PDU on the way.
#[derive(Debug)]
pub(crate) struct PlatformTap<S> {
    inner: S,
    pending: Vec<u8>,
    frames: usize,
    done: bool,
    found: Arc<Mutex<Option<ServerPlatform>>>,
}

impl<S> PlatformTap<S> {
    pub(crate) fn new(inner: S) -> (Self, Arc<Mutex<Option<ServerPlatform>>>) {
        let found = Arc::new(Mutex::new(None));
        (
            Self {
                inner,
                pending: Vec::new(),
                frames: 0,
                done: false,
                found: found.clone(),
            },
            found,
        )
    }

    pub(crate) fn get_ref(&self) -> &S {
        &self.inner
    }

    fn look(&mut self, bytes: &[u8]) {
        if self.done {
            return;
        }
        self.pending.extend_from_slice(bytes);
        // Slow-path frames only (TPKT, version 3); fast-path doesn't come
        // before activation, so reaching one means it was missed.
        while self.pending.len() >= 4 {
            if self.pending[0] != 0x03 {
                self.stop();
                return;
            }
            let len = usize::from(u16::from_be_bytes([self.pending[2], self.pending[3]]));
            if len < 4 || self.pending.len() < len {
                return;
            }
            let frame: Vec<u8> = self.pending.drain(..len).collect();
            if let Some(platform) = demand_active_platform(&frame) {
                *self.found.lock().unwrap() = Some(platform);
                self.stop();
                return;
            }
            self.frames += 1;
            if self.frames >= MAX_FRAMES {
                self.stop();
                return;
            }
        }
    }

    fn stop(&mut self) {
        self.done = true;
        self.pending = Vec::new();
    }
}

/// The platform in a server Demand Active frame, or None for any other.
pub(crate) fn demand_active_platform(frame: &[u8]) -> Option<ServerPlatform> {
    let ctx = ironrdp_pdu::mcs::decode_send_data_indication(frame).ok()?;
    let share = ironrdp_pdu::rdp::headers::decode_share_control(ctx).ok()?;
    let ShareControlPdu::ServerDemandActive(demand) = share.pdu else {
        return None;
    };
    demand.pdu.capability_sets.iter().find_map(|c| match c {
        CapabilitySet::General(g) => ServerPlatform::from_major(g.major_platform_type),
        _ => None,
    })
}

impl<S: Read> Read for PlatformTap<S> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let n = self.inner.read(buf)?;
        if !self.done {
            self.look(&buf[..n]);
        }
        Ok(n)
    }
}

impl<S: Write> Write for PlatformTap<S> {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        self.inner.write(buf)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.inner.flush()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ironrdp_pdu::mcs::SendDataIndication;
    use ironrdp_pdu::rdp::capability_sets::{DemandActive, General, ServerDemandActive};
    use ironrdp_pdu::rdp::headers::ShareControlHeader;
    use ironrdp_pdu::x224::X224;

    fn frame(user_data: Vec<u8>) -> Vec<u8> {
        ironrdp_core::encode_vec(&X224(SendDataIndication {
            initiator_id: 1002,
            channel_id: 1003,
            user_data: user_data.into(),
        }))
        .unwrap()
    }

    fn demand_active(major: MajorPlatformType) -> Vec<u8> {
        frame(
            ironrdp_core::encode_vec(&ShareControlHeader {
                share_control_pdu: ShareControlPdu::ServerDemandActive(ServerDemandActive {
                    pdu: DemandActive {
                        source_descriptor: "RDP".to_owned(),
                        capability_sets: vec![CapabilitySet::General(General {
                            major_platform_type: major,
                            ..General::default()
                        })],
                    },
                }),
                pdu_source: 1002,
                share_id: 0x0001_03ea,
            })
            .unwrap(),
        )
    }

    /// The tap reads a Demand Active that arrives in pieces, after other
    /// frames, and passes every byte through untouched.
    #[test]
    fn a_unix_server_is_seen_as_unix() {
        let mut wire = frame(vec![0u8; 12]);
        wire.extend(demand_active(MajorPlatformType::UNIX));
        wire.extend(frame(vec![7u8; 5]));
        let (mut tap, found) = PlatformTap::new(std::io::Cursor::new(wire.clone()));
        let mut out = Vec::new();
        let mut chunk = [0u8; 7];
        loop {
            let n = tap.read(&mut chunk).unwrap();
            if n == 0 {
                break;
            }
            out.extend_from_slice(&chunk[..n]);
        }
        assert_eq!(out, wire);
        assert_eq!(*found.lock().unwrap(), Some(ServerPlatform::Unix));
    }

    #[test]
    fn windows_and_unspecified() {
        assert_eq!(
            demand_active_platform(&demand_active(MajorPlatformType::WINDOWS)),
            Some(ServerPlatform::Windows)
        );
        assert_eq!(
            demand_active_platform(&demand_active(MajorPlatformType::UNSPECIFIED)),
            None
        );
        assert_eq!(demand_active_platform(&frame(vec![1, 2, 3])), None);
    }
}
