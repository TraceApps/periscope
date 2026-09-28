//! Noticing when the other end of a connection has gone.
//!
//! A remote desktop sends nothing while its screen is still, so a quiet
//! connection is normal, and silence alone can't tell a still desktop from
//! one that has gone to sleep, lost power or dropped off the network. Such a
//! machine never closes the connection either, so without help the session
//! looks connected, frozen, for as long as the operating system's own
//! timeouts run (a quarter of an hour or more). TCP keepalive has the
//! operating system probe a quiet connection: a sleeping machine doesn't
//! answer, the connection fails within about half a minute, and the session
//! ends where reconnecting, or waking the machine, can take over.

/// Quiet for this long before the first probe.
const IDLE: std::time::Duration = std::time::Duration::from_secs(15);
/// Between probes that go unanswered.
const INTERVAL: std::time::Duration = std::time::Duration::from_secs(5);
/// Unanswered probes before the connection is given up.
const PROBES: u32 = 3;
/// How long sent data may go unacknowledged before the connection is given
/// up, where the platform has the setting (Linux, Android): the same
/// window, for a connection that isn't quiet.
const UNACKED: std::time::Duration = std::time::Duration::from_secs(30);

/// Turns on keepalive probing for [socket]. Failure is logged and ignored:
/// the connection works without it, just as it did before.
#[cfg(unix)]
pub fn keep_alive<S: std::os::fd::AsFd>(socket: &S) {
    apply(socket2::SockRef::from(socket));
}

/// Turns on keepalive probing for [socket]. Failure is logged and ignored:
/// the connection works without it, just as it did before.
#[cfg(windows)]
pub fn keep_alive<S: std::os::windows::io::AsSocket>(socket: &S) {
    apply(socket2::SockRef::from(socket));
}

fn apply(socket: socket2::SockRef<'_>) {
    let keepalive = socket2::TcpKeepalive::new()
        .with_time(IDLE)
        .with_interval(INTERVAL);
    #[cfg(not(windows))]
    let keepalive = keepalive.with_retries(PROBES);
    #[cfg(windows)]
    let _ = PROBES; // Windows sends ten probes, and has no setting for it.
    if let Err(e) = socket.set_tcp_keepalive(&keepalive) {
        tracing::warn!("TCP keepalive not set: {e}");
    }
    #[cfg(any(target_os = "linux", target_os = "android"))]
    if let Err(e) = socket.set_tcp_user_timeout(Some(UNACKED)) {
        tracing::warn!("TCP user timeout not set: {e}");
    }
    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    let _ = UNACKED;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_connection_gets_short_keepalive() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let client = std::net::TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        keep_alive(&client);
        let s = socket2::SockRef::from(&client);
        assert!(s.keepalive().unwrap());
        assert_eq!(s.tcp_keepalive_time().unwrap(), IDLE);
        #[cfg(any(target_os = "linux", target_os = "android"))]
        {
            assert_eq!(s.tcp_keepalive_interval().unwrap(), INTERVAL);
            assert_eq!(s.tcp_keepalive_retries().unwrap(), PROBES);
            assert_eq!(s.tcp_user_timeout().unwrap(), Some(UNACKED));
        }
    }
}
