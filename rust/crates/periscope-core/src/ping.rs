//! Reading ping's output: each reply's time, for Check From the Network
//! (the agent's own ping, and a Wake Router's over SSH). The app reads it
//! the same way (lib/features/server/manage/ping_output.dart, tested on the
//! same output).

/// Each reply's time from ping's output, in order, padded with nulls to
/// [count] for the ones lost. A reply is a line with a TTL (Windows and
/// Linux, in every language), its time the number before "ms" (or "мс"); Windows
/// says "<1ms" for under a millisecond, taken as half of one.
pub fn replies(text: &str, count: usize) -> Vec<Option<f64>> {
    let mut out: Vec<Option<f64>> = Vec::new();
    for line in text.lines() {
        if !line.to_ascii_lowercase().contains("ttl=") {
            continue;
        }
        // "ms", or Cyrillic "мс" (Windows in Russian, Ukrainian...).
        let Some(at) = line.find("ms").or_else(|| line.find("мс")) else { continue };
        let before = &line[..at];
        let start = before.rfind(['=', '<']).map_or(0, |i| i + 1);
        let under = before[..start].ends_with('<');
        let number = before[start..].trim().replace(',', ".");
        if let Ok(ms) = number.parse::<f64>() {
            out.push(Some(if under { ms / 2.0 } else { ms }));
        }
        if out.len() == count {
            break;
        }
    }
    out.resize(count, None);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn linux_replies_and_a_lost_one() {
        let text = "PING 192.0.2.7 (192.0.2.7) 56(84) bytes of data.\n\
            64 bytes from 192.0.2.7: icmp_seq=1 ttl=64 time=0.412 ms\n\
            64 bytes from 192.0.2.7: icmp_seq=3 ttl=64 time=12.5 ms\n\
            \n--- 192.0.2.7 ping statistics ---\n4 packets transmitted, 2 received, 50% packet loss, time 905ms\n";
        assert_eq!(replies(text, 4), vec![Some(0.412), Some(12.5), None, None]);
    }

    #[test]
    fn windows_replies_in_english_and_german_with_under_a_millisecond() {
        let english = "Pinging 192.0.2.7 with 32 bytes of data:\r\n\
            Reply from 192.0.2.7: bytes=32 time<1ms TTL=128\r\n\
            Reply from 192.0.2.7: bytes=32 time=3ms TTL=128\r\n\
            Reply from 192.0.2.1: Destination host unreachable.\r\n\
            Request timed out.\r\n";
        assert_eq!(replies(english, 4), vec![Some(0.5), Some(3.0), None, None]);
        let german = "Antwort von 192.0.2.7: Bytes=32 Zeit=7ms TTL=128\r\n";
        assert_eq!(replies(german, 2), vec![Some(7.0), None]);
        let russian = "Ответ от 192.0.2.7: число байт=32 время<1мс TTL=128\r\nОтвет от 192.0.2.7: число байт=32 время=4мс TTL=128\r\n";
        assert_eq!(replies(russian, 2), vec![Some(0.5), Some(4.0)]);
    }

    #[test]
    fn a_routers_busybox_ping() {
        let text = "PING 192.0.2.7 (192.0.2.7): 56 data bytes\n\
            64 bytes from 192.0.2.7: seq=0 ttl=64 time=0.512 ms\n\
            64 bytes from 192.0.2.7: seq=1 ttl=64 time=0.420 ms\n\
            \n--- 192.0.2.7 ping statistics ---\n4 packets transmitted, 2 packets received, 50% packet loss\n";
        assert_eq!(replies(text, 4), vec![Some(0.512), Some(0.42), None, None]);
    }

    #[test]
    fn nothing_answered() {
        assert_eq!(replies("Request timed out.\nRequest timed out.\n", 2), vec![None, None]);
    }
}
