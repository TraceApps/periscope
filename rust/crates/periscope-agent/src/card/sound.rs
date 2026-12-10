//! A soft sound for a new chat message at the computer (off in the agent's
//! settings, Chat Sound): two short notes, made for Periscope, played
//! through the desktop's sound server on Linux and Windows' own player.

const SOUND: &[u8] = include_bytes!("chat.wav");

/// Plays it, without waiting for it to end; nothing when it can't.
pub fn play() {
    #[cfg(windows)]
    {
        use windows::Win32::Media::Audio::{PlaySoundW, SND_ASYNC, SND_MEMORY, SND_NODEFAULT};
        use windows::core::PCWSTR;
        // SAFETY: the sound is static, so it outlives the asynchronous play.
        unsafe {
            let _ = PlaySoundW(PCWSTR(SOUND.as_ptr().cast()), None, SND_MEMORY | SND_ASYNC | SND_NODEFAULT);
        }
    }
    #[cfg(target_os = "linux")]
    std::thread::spawn(|| {
        use std::io::Write as _;
        use std::process::{Command, Stdio};
        // PipeWire's player, or PulseAudio's, reading the sound from us.
        for (program, args) in [("pw-play", &["-"][..]), ("paplay", &[][..])] {
            let Ok(mut child) = Command::new(program).args(args).stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::null()).spawn() else {
                continue;
            };
            if let Some(mut stdin) = child.stdin.take() {
                let _ = stdin.write_all(SOUND);
            }
            if child.wait().is_ok_and(|s| s.success()) {
                return;
            }
        }
    });
}
