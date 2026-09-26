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
///
/// Read from the start of the kernel's `struct tcp_info`, whose layout is
/// fixed ABI: eight bytes of state, then 32-bit fields with `tcpi_rtt`
/// (microseconds) at byte 68. The libc crate has no `tcp_info` for Android,
/// so the struct is not spelled out here.
#[cfg(any(target_os = "linux", target_os = "android"))]
pub fn tcp_rtt(fd: std::os::fd::RawFd) -> Option<Duration> {
    const RTT_OFFSET: usize = 68;
    let mut info = [0u32; 64];
    let mut len = std::mem::size_of_val(&info) as libc::socklen_t;
    // SAFETY: getsockopt writes at most `len` bytes into `info`, and `len`
    // then says how much it wrote. A closed or reused descriptor just fails.
    let ok = unsafe {
        libc::getsockopt(
            fd,
            libc::IPPROTO_TCP,
            libc::TCP_INFO,
            info.as_mut_ptr().cast(),
            &mut len,
        )
    } == 0;
    if !ok || (len as usize) < RTT_OFFSET + 4 {
        return None;
    }
    let rtt = info[RTT_OFFSET / 4];
    (rtt > 0).then(|| Duration::from_micros(u64::from(rtt)))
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

    /// The offset read on Android agrees with libc's own struct on Linux.
    #[cfg(target_os = "linux")]
    #[test]
    fn the_round_trip_is_read_from_the_right_field() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let client = std::net::TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        let _server = listener.accept().unwrap();
        // SAFETY: as in tcp_rtt, with libc's struct.
        let rtt = unsafe {
            let mut info: libc::tcp_info = std::mem::zeroed();
            let mut len = std::mem::size_of::<libc::tcp_info>() as libc::socklen_t;
            libc::getsockopt(
                client.as_raw_fd(),
                libc::IPPROTO_TCP,
                libc::TCP_INFO,
                (&raw mut info).cast(),
                &mut len,
            );
            info.tcpi_rtt
        };
        let ours = super::tcp_rtt(client.as_raw_fd()).unwrap().as_micros() as u32;
        // The kernel may update it between the two reads, but not by much.
        assert!(
            ours.abs_diff(rtt) <= rtt.max(ours) / 2 + 50,
            "{ours} vs {rtt}"
        );
    }
}
