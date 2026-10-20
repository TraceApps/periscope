//! A help link carried in the agent's own file: the server appends one to
//! the Windows agent it hands someone being helped (Periscope-Help.exe from
//! the help page), so opening that file is all they do. Read from the end
//! of the file; nothing is written anywhere.

use std::io::{Read as _, Seek as _, SeekFrom};

/// What comes before the link, at the end of the file (the server's
/// devices.rs appends the same), and a newline after it.
pub const MARK: &[u8] = b"\nPERISCOPE-HELP-LINK:";

/// The help link at the end of [tail], if there is one.
pub fn in_tail(tail: &[u8]) -> Option<String> {
    let at = tail.windows(MARK.len()).rposition(|w| w == MARK)?;
    let rest = &tail[at + MARK.len()..];
    let end = rest.iter().position(|b| *b == b'\n')?;
    let link = std::str::from_utf8(&rest[..end]).ok()?;
    let plain = link.chars().all(|c| c.is_ascii_graphic());
    ((link.starts_with("https://") || link.starts_with("http://")) && link.contains("/join/") && plain).then(|| link.to_owned())
}

/// The help link this program's own file carries, if any.
pub fn own() -> Option<String> {
    let mut f = std::fs::File::open(std::env::current_exe().ok()?).ok()?;
    let n = f.metadata().ok()?.len().min(1024);
    f.seek(SeekFrom::End(-(n as i64))).ok()?;
    let mut tail = vec![0; n as usize];
    f.read_exact(&mut tail).ok()?;
    in_tail(&tail)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_link_appended_to_the_file_is_found() {
        let mut file = b"MZ\x90\x00 the program itself ...".to_vec();
        assert_eq!(in_tail(&file), None);
        file.extend_from_slice(b"\nPERISCOPE-HELP-LINK:https://periscope.example.com/join/ABCDE-FGHIJ\n");
        assert_eq!(in_tail(&file).as_deref(), Some("https://periscope.example.com/join/ABCDE-FGHIJ"));
    }

    #[test]
    fn anything_else_there_is_not_a_link() {
        for bad in [
            &b"\nPERISCOPE-HELP-LINK:file:///etc/passwd/join/x\n"[..],
            b"\nPERISCOPE-HELP-LINK:https://example.com/elsewhere\n",
            b"\nPERISCOPE-HELP-LINK:https://example.com/join/A B\n",
            b"\nPERISCOPE-HELP-LINK:https://example.com/join/AB",
        ] {
            assert_eq!(in_tail(bad), None, "{}", String::from_utf8_lossy(bad));
        }
    }
}
