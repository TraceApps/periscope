//! How a live session is doing, for the performance overlay.

use std::time::Duration;

/// A second's worth of measurements from a session.
#[derive(Debug, Clone, PartialEq)]
pub struct LinkStats {
    /// Pictures presented per second.
    pub fps: f32,
    /// What arrived from the server, in kilobits per second.
    pub kbps: u32,
    /// The TCP connection's smoothed round trip, where the platform says.
    pub rtt_ms: Option<u32>,
    /// The codec of the latest update, when known.
    pub codec: Option<&'static str>,
    pub width: u16,
    pub height: u16,
}

/// The kernel's smoothed round trip for the TCP socket [fd], on Linux and
/// Android. None elsewhere, or when the kernel has no measurement yet.
#[cfg(any(target_os = "linux", target_os = "android"))]
pub fn tcp_rtt(fd: std::os::fd::RawFd) -> Option<Duration> {
    // SAFETY: getsockopt writes at most `len` bytes into `info`, a plain C
    // struct that is valid zeroed. A closed or reused descriptor just fails.
    unsafe {
        let mut info: libc::tcp_info = std::mem::zeroed();
        let mut len = std::mem::size_of::<libc::tcp_info>() as libc::socklen_t;
        let ok = libc::getsockopt(
            fd,
            libc::IPPROTO_TCP,
            libc::TCP_INFO,
            (&raw mut info).cast(),
            &mut len,
        ) == 0;
        (ok && info.tcpi_rtt > 0).then(|| Duration::from_micros(u64::from(info.tcpi_rtt)))
    }
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
pub fn tcp_rtt(_fd: i32) -> Option<Duration> {
    None
}

#[cfg(all(test, any(target_os = "linux", target_os = "android")))]
mod tests {
    use std::os::fd::AsRawFd;

    #[test]
    fn a_real_connection_has_a_round_trip() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let client = std::net::TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        let _server = listener.accept().unwrap();
        assert!(super::tcp_rtt(client.as_raw_fd()).is_some());
    }
}
