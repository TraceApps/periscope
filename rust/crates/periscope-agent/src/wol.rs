//! Wake-on-LAN: a "magic packet" to wake a sleeping computer on the local
//! network. The server asks an online agent that shares the LAN to send it
//! (see crate::server), since the server usually can't reach that network
//! itself; the server also sends one directly when it is on the LAN.
//!
//! The packet is 6 bytes of 0xFF then the sleeping computer's MAC sixteen
//! times, broadcast over UDP. Works the same on every system.

use std::net::{Ipv4Addr, SocketAddr, UdpSocket};

use anyhow::{Context, Result, bail};

/// The magic packet for [mac] ("a1:b2:..." or "a1-b2-..."), as bytes.
pub fn magic_packet(mac: &str) -> Result<[u8; 102]> {
    let bytes = parse_mac(mac)?;
    let mut packet = [0xffu8; 102];
    for i in 0..16 {
        packet[6 + i * 6..6 + i * 6 + 6].copy_from_slice(&bytes);
    }
    Ok(packet)
}

/// A MAC address's six bytes.
pub fn parse_mac(mac: &str) -> Result<[u8; 6]> {
    let parts: Vec<&str> = mac.split([':', '-']).collect();
    if parts.len() != 6 {
        bail!("not a MAC address: {mac}");
    }
    let mut bytes = [0u8; 6];
    for (i, p) in parts.iter().enumerate() {
        bytes[i] = u8::from_str_radix(p, 16).with_context(|| format!("not a MAC address: {mac}"))?;
    }
    Ok(bytes)
}

/// Broadcasts a magic packet for [mac] on every network, to the ports
/// Wake-on-LAN uses (9, and 7 for older firmware).
pub fn wake(mac: &str) -> Result<()> {
    let packet = magic_packet(mac)?;
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).context("no socket")?;
    socket.set_broadcast(true)?;
    let mut sent = false;
    for port in [9u16, 7] {
        let to = SocketAddr::from((Ipv4Addr::BROADCAST, port));
        if socket.send_to(&packet, to).is_ok() {
            sent = true;
        }
    }
    if !sent {
        bail!("couldn't send the wake packet");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_magic_packet_is_ff_then_the_mac_sixteen_times() {
        let p = magic_packet("01:23:45:67:89:ab").unwrap();
        assert_eq!(&p[..6], &[0xff; 6]);
        assert_eq!(&p[6..12], &[0x01, 0x23, 0x45, 0x67, 0x89, 0xab]);
        assert_eq!(&p[96..102], &[0x01, 0x23, 0x45, 0x67, 0x89, 0xab]);
        assert!(magic_packet("nope").is_err());
        // Dashes too.
        assert_eq!(parse_mac("AA-BB-CC-DD-EE-FF").unwrap(), [0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff]);
    }
}
