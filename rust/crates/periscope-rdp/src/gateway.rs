//! Remote Desktop Gateway (MS-TSGU) support.
//!
//! IronRDP's gateway client is async, while Periscope's session runs on one
//! blocking thread over a `TcpStream`. Rather than rewrite the session, the
//! gateway tunnel is bridged to a socket on the loopback interface: the
//! session connects to that socket exactly as it would to a host, and a
//! small runtime on its own thread copies bytes between it and the tunnel.
//! TLS, NLA and everything after run inside the tunnel unchanged.

use std::net::{Ipv4Addr, SocketAddr, TcpListener, TcpStream};
use std::sync::mpsc;
use std::time::Duration;

use ironrdp_mstsgu::{GwClient, GwConnectTarget};
use periscope_core::Gateway;

/// How long the gateway may take to authenticate and open the tunnel.
const OPEN_TIMEOUT: Duration = Duration::from_secs(30);

/// Opens a tunnel through `gateway` to `host:port` and returns a local
/// stream that carries it. The tunnel lives as long as that stream.
pub fn connect(
    gateway: &Gateway,
    host: &str,
    port: u16,
    client_name: &str,
) -> Result<TcpStream, String> {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))
        .map_err(|e| format!("could not open the gateway bridge: {e}"))?;
    let local: SocketAddr = listener
        .local_addr()
        .map_err(|e| format!("could not open the gateway bridge: {e}"))?;

    let target = GwConnectTarget {
        gw_endpoint: gateway.endpoint.clone(),
        gw_user: gateway.username.clone(),
        gw_pass: gateway.password.clone(),
        smart_card: None,
        paa_cookie: None,
        sspi_backend: Default::default(),
        // As Windows' own client: a gateway that asks for it (Extended
        // Protection) turns away a sign-in without it.
        send_channel_binding: true,
        server: host.to_owned(),
    };
    let client_name = client_name.to_owned();
    let (opened, tunnel_ready) = mpsc::channel::<Result<(), String>>();
    // The session's own end of the bridge, so the bridge can refuse any
    // other program on this device that connects to the port first.
    let (ours, expected) = mpsc::channel::<SocketAddr>();

    std::thread::Builder::new()
        .name("periscope-gateway".to_owned())
        .spawn(move || {
            let runtime = match tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            {
                Ok(r) => r,
                Err(e) => {
                    let _ = opened.send(Err(format!("could not start the gateway: {e}")));
                    return;
                }
            };
            runtime.block_on(async move {
                let mut tunnel = match GwClient::connect_with_port(&target, &client_name, port)
                    .await
                {
                    Ok((tunnel, _)) => tunnel,
                    Err(e) => {
                        // Its own words (not a Debug dump), with a code
                        // the faces word: a sign-in turned down, or else.
                        let text = format!("gateway refused the connection: {:#}", e.report());
                        let code = match e.kind() {
                            ironrdp_mstsgu::GwErrorKind::HttpStatus(status) => crate::failure::of_gateway(Some(*status), false, &text),
                            kind => crate::failure::of_gateway(None, matches!(kind, ironrdp_mstsgu::GwErrorKind::Connect), &text),
                        };
                        let _ = opened.send(Err(crate::failure::tag(code, &text)));
                        return;
                    }
                };
                let _ = opened.send(Ok(()));
                // One connection: the session's, and nobody else's.
                let accepted = tokio::task::spawn_blocking(move || {
                    let want = expected.recv_timeout(OPEN_TIMEOUT).ok()?;
                    loop {
                        let (stream, peer) = listener.accept().ok()?;
                        if peer == want {
                            return Some(stream);
                        }
                    }
                })
                .await;
                let Ok(Some(local)) = accepted else { return };
                let _ = local.set_nodelay(true);
                if local.set_nonblocking(true).is_err() {
                    return;
                }
                let Ok(mut local) = tokio::net::TcpStream::from_std(local) else {
                    return;
                };
                // Ends when either side closes: the session going away, or
                // the gateway dropping the tunnel.
                let _ = tokio::io::copy_bidirectional(&mut local, &mut tunnel).await;
            });
        })
        .map_err(|e| format!("could not start the gateway: {e}"))?;

    match tunnel_ready.recv_timeout(OPEN_TIMEOUT) {
        Ok(Ok(())) => {}
        Ok(Err(message)) => return Err(message),
        Err(_) => return Err("the gateway did not answer".to_owned()),
    }
    let stream = TcpStream::connect(local)
        .map_err(|e| format!("could not reach the gateway bridge: {e}"))?;
    let me = stream
        .local_addr()
        .map_err(|e| format!("could not reach the gateway bridge: {e}"))?;
    ours.send(me)
        .map_err(|_| "the gateway closed the tunnel".to_owned())?;
    Ok(stream)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_unreachable_gateway_fails_with_a_message_not_a_hang() {
        let gateway = Gateway {
            endpoint: "127.0.0.1:1".to_owned(),
            username: "u".to_owned(),
            password: "p".to_owned(),
        };
        let started = std::time::Instant::now();
        let err = connect(&gateway, "10.0.0.5", 3389, "Periscope").unwrap_err();
        assert!(err.contains("gateway"), "{err}");
        assert!(started.elapsed() < OPEN_TIMEOUT);
    }
}
