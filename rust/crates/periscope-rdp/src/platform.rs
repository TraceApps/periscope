//! What the server says it runs, read while the connection is set up.
//!
//! Two signals travel over the TLS stream before the desktop appears, and
//! IronRDP reads them for its own use without handing them on, so this taps
//! the decrypted stream and keeps them:
//!
//! * The **General capability set** in the server's Demand Active PDU names a
//!   platform: Windows servers say Windows, KDE's krdp and other FreeRDP
//!   servers say Unix. This is the signal for a Linux or Mac RDP host.
//!
//! * With NLA (most Windows hosts), the **NTLM CHALLENGE** carries the
//!   server's exact version, the same field `nmap`'s `rdp-ntlm-info` reads.
//!   Its build number tells Windows 10 from 11.
//!
//! The tap scans rather than frames, so it copes with the CredSSP bytes that
//! come before the RDP PDUs on an NLA connection. It stops once it has an
//! answer, or after a cap, and never alters a byte.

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

/// What the tap found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServerOs {
    pub platform: ServerPlatform,
    /// The Windows build, from the NTLM CHALLENGE, when there was one.
    pub windows_build: Option<u16>,
}

/// Give up after this much: both signals come within the first frames, well
/// under this, so a stream that never carries them cannot make the tap hold
/// bytes forever.
const MAX_SCAN: usize = 64 * 1024;

/// A stream that passes everything through, reading the server's platform and
/// (with NLA) Windows version on the way.
#[derive(Debug)]
pub(crate) struct PlatformTap<S> {
    inner: S,
    buf: Vec<u8>,
    scanned: usize,
    done: bool,
    found: Arc<Mutex<Option<ServerOs>>>,
    /// Everything read, counted for the performance overlay.
    counted: Option<Arc<crate::stats::LinkCounters>>,
}

impl<S> PlatformTap<S> {
    pub(crate) fn new(inner: S) -> (Self, Arc<Mutex<Option<ServerOs>>>) {
        let found = Arc::new(Mutex::new(None));
        (
            Self {
                inner,
                buf: Vec::new(),
                scanned: 0,
                done: false,
                found: found.clone(),
                counted: None,
            },
            found,
        )
    }

    /// Adds every byte read to [counter]'s tally.
    pub(crate) fn counting(mut self, counter: Arc<crate::stats::LinkCounters>) -> Self {
        self.counted = Some(counter);
        self
    }

    pub(crate) fn get_ref(&self) -> &S {
        &self.inner
    }

    /// The same tap over another stream, and the one it had.
    pub(crate) fn replace<T>(self, inner: T) -> (PlatformTap<T>, S) {
        (
            PlatformTap {
                inner,
                buf: self.buf,
                scanned: self.scanned,
                done: self.done,
                found: self.found,
                counted: self.counted,
            },
            self.inner,
        )
    }

    fn look(&mut self, bytes: &[u8]) {
        if self.done || bytes.is_empty() {
            return;
        }
        self.buf.extend_from_slice(bytes);
        if let Some(os) = scan(&self.buf, &mut self.scanned) {
            *self.found.lock().unwrap() = Some(os);
            self.stop();
        } else if self.buf.len() >= MAX_SCAN {
            self.stop();
        }
    }

    fn stop(&mut self) {
        self.done = true;
        self.buf = Vec::new();
    }
}

/// The NTLMSSP CHALLENGE fixed header: signature, message type 2, then the
/// fields up to the optional Version at offset 48.
const NTLM_CHALLENGE: &[u8] = b"NTLMSSP\0\x02\x00\x00\x00";
const NTLM_NEGOTIATE_VERSION: u32 = 0x0200_0000;

/// Looks through `buf` for either signal. `from` is how far the caller has
/// already searched for the Demand Active, so a growing buffer is not
/// re-decoded from the start each time; the (short) NTLM scan always runs.
fn scan(buf: &[u8], from: &mut usize) -> Option<ServerOs> {
    // The NTLM CHALLENGE is the most specific: it names Windows and its
    // build. Present only with NLA.
    if let Some(build) = windows_build(buf) {
        return Some(ServerOs {
            platform: ServerPlatform::Windows,
            windows_build: Some(build),
        });
    }
    // The Demand Active's platform, for everything else. Each TPKT frame
    // starts with 0x03 0x00; scanning for that resynchronises past the
    // CredSSP bytes that precede it on an NLA connection.
    let mut i = *from;
    while i + 4 <= buf.len() {
        if buf[i] != 0x03 || buf[i + 1] != 0x00 {
            i += 1;
            continue;
        }
        let len = usize::from(u16::from_be_bytes([buf[i + 2], buf[i + 3]]));
        if !(7..=8192).contains(&len) {
            i += 1;
            continue;
        }
        if i + len > buf.len() {
            break; // the rest of this frame has not arrived
        }
        if let Some(platform) = demand_active_platform(&buf[i..i + len]) {
            return Some(ServerOs {
                platform,
                windows_build: None,
            });
        }
        i += len;
    }
    *from = i;
    None
}

/// The Windows build in an NTLM CHALLENGE anywhere in `buf`, when it carries
/// a version. The Version is at a fixed offset 48 from the signature, present
/// when the NEGOTIATE_VERSION flag (at offset 20) is set.
fn windows_build(buf: &[u8]) -> Option<u16> {
    let start = buf
        .windows(NTLM_CHALLENGE.len())
        .position(|w| w == NTLM_CHALLENGE)?;
    let msg = &buf[start..];
    if msg.len() < 56 {
        return None;
    }
    let flags = u32::from_le_bytes([msg[20], msg[21], msg[22], msg[23]]);
    if flags & NTLM_NEGOTIATE_VERSION == 0 {
        return None;
    }
    // Version: major(1), minor(1), build(2, LE) at offset 48.
    Some(u16::from_le_bytes([msg[50], msg[51]]))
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
        if let Some(c) = &self.counted {
            c.bytes
                .fetch_add(n as u64, std::sync::atomic::Ordering::Relaxed);
        }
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

    /// An NTLM CHALLENGE reporting Windows 11 (build 22631), version flag set.
    fn ntlm_challenge(build: u16) -> Vec<u8> {
        let mut m = Vec::new();
        m.extend_from_slice(NTLM_CHALLENGE); // signature + type 2 (12 bytes)
        m.extend_from_slice(&[0, 0, 0, 0, 0, 0, 0, 0]); // TargetNameFields
        m.extend_from_slice(&NTLM_NEGOTIATE_VERSION.to_le_bytes()); // flags @20
        m.extend_from_slice(&[0u8; 8]); // ServerChallenge
        m.extend_from_slice(&[0u8; 8]); // Reserved
        m.extend_from_slice(&[0u8; 8]); // TargetInfoFields
        m.push(10); // major @48
        m.push(0); // minor @49
        m.extend_from_slice(&build.to_le_bytes()); // build @50
        m.extend_from_slice(&[0, 0, 0, 15]); // reserved + revision
        m
    }

    fn read_all(wire: Vec<u8>, chunk: usize) -> (Vec<u8>, Option<ServerOs>) {
        let (mut tap, found) = PlatformTap::new(std::io::Cursor::new(wire));
        let mut out = Vec::new();
        let mut b = vec![0u8; chunk];
        loop {
            let n = tap.read(&mut b).unwrap();
            if n == 0 {
                break;
            }
            out.extend_from_slice(&b[..n]);
        }
        let os = found.lock().unwrap().clone();
        (out, os)
    }

    #[test]
    fn a_unix_server_is_seen_as_unix() {
        let mut wire = frame(vec![0u8; 12]);
        wire.extend(demand_active(MajorPlatformType::UNIX));
        wire.extend(frame(vec![7u8; 5]));
        let (out, os) = read_all(wire.clone(), 7);
        assert_eq!(out, wire, "every byte passes through untouched");
        assert_eq!(os.unwrap().platform, ServerPlatform::Unix);
    }

    #[test]
    fn a_windows_host_behind_credssp_gives_its_build() {
        // CredSSP DER-ish bytes first (start 0x30, no TPKT), then the NTLM
        // CHALLENGE inside them: what an NLA connection looks like.
        let mut wire = vec![0x30, 0x82, 0x01, 0x00];
        wire.extend(vec![0xAB; 20]);
        wire.extend(ntlm_challenge(22631));
        wire.extend(vec![0xCD; 8]);
        let (out, os) = read_all(wire.clone(), 5);
        assert_eq!(out, wire);
        let os = os.unwrap();
        assert_eq!(os.platform, ServerPlatform::Windows);
        assert_eq!(os.windows_build, Some(22631));
    }

    #[test]
    fn the_demand_active_survives_a_credssp_prefix() {
        // No NTLM version, but the Demand Active still follows the CredSSP
        // bytes: resync past them to the TPKT frame.
        let mut wire = vec![0x30, 0x05, 0x01, 0x02, 0x03];
        wire.extend(demand_active(MajorPlatformType::WINDOWS));
        let (_, os) = read_all(wire, 3);
        assert_eq!(os.unwrap().platform, ServerPlatform::Windows);
    }

    #[test]
    fn nothing_to_find() {
        let (out, os) = read_all(frame(vec![1, 2, 3, 4, 5]), 4);
        assert!(os.is_none());
        assert_eq!(out.len(), frame(vec![1, 2, 3, 4, 5]).len());
    }
}
