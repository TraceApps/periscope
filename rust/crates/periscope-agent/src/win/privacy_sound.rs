//! Privacy Mode's sound on Windows (see crate::privacy): the room doesn't
//! hear what plays while the viewer still does. The default output is
//! muted (IAudioEndpointVolume), which Windows applies after the loopback
//! the agent records (win/audio.rs), so the viewer's sound goes on; one
//! that becomes the default while it's on (headphones plugged in) is muted
//! too, and one unmuted meanwhile is muted again. Each output's own setting
//! from before is written down (privacy::Kept::muted) and put back after,
//! by the service or the next start if the agent can't.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use windows::Win32::Media::Audio::Endpoints::IAudioEndpointVolume;
use windows::Win32::Media::Audio::{IMMDeviceEnumerator, MMDeviceEnumerator, eConsole, eRender};
use windows::Win32::System::Com::{CLSCTX_ALL, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoUninitialize};
use windows::core::PCWSTR;

use crate::privacy::Kept;

static HOLDER: Mutex<Option<(Arc<AtomicBool>, std::thread::JoinHandle<()>)>> = Mutex::new(None);

/// How often the default output is looked at again.
const EVERY: Duration = Duration::from_millis(500);

fn volume(devices: &IMMDeviceEnumerator, id: Option<&str>) -> windows::core::Result<(String, IAudioEndpointVolume)> {
    // SAFETY: COM calls on a thread with COM; the id string outlives the call.
    unsafe {
        let device = match id {
            Some(id) => {
                let w = super::wide(id);
                devices.GetDevice(PCWSTR(w.as_ptr()))?
            }
            None => devices.GetDefaultAudioEndpoint(eRender, eConsole)?,
        };
        let id = device.GetId()?.to_string().unwrap_or_default();
        Ok((id, device.Activate(CLSCTX_ALL, None)?))
    }
}

/// Mutes the default output now and keeps it so on a thread of its own,
/// until [release].
pub fn hold(kept: &Arc<Mutex<Kept>>) {
    release_thread();
    let stop = Arc::new(AtomicBool::new(false));
    let (s, k) = (stop.clone(), kept.clone());
    let thread = std::thread::Builder::new().name("privacy sound".into()).spawn(move || {
        // SAFETY: COM for this thread, undone as it ends.
        let _ = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) };
        let mut said = false;
        while !s.load(Ordering::Relaxed) {
            if let Err(e) = mute_default(&k) {
                if !said {
                    logln!("privacy mode: couldn't mute the sound in the room: {e}");
                    said = true;
                }
            }
            std::thread::sleep(EVERY);
        }
        // SAFETY: as above.
        unsafe { CoUninitialize() };
    });
    match thread {
        Ok(t) => *HOLDER.lock().unwrap() = Some((stop, t)),
        Err(e) => logln!("privacy mode: couldn't hold the sound: {e}"),
    }
}

fn mute_default(kept: &Mutex<Kept>) -> windows::core::Result<()> {
    // SAFETY: COM calls on this thread's COM.
    unsafe {
        let devices: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)?;
        let (id, vol) = volume(&devices, None)?;
        let muted = vol.GetMute()?.as_bool();
        let mut k = kept.lock().unwrap();
        if !k.muted.iter().any(|(m, _)| *m == id) {
            k.muted.push((id.clone(), muted));
            // Written down before it's changed.
            crate::privacy::keep(&k);
            logln!("privacy mode: the room's sound muted ({}muted before)", if muted { "" } else { "not " });
        }
        if !muted {
            vol.SetMute(true, std::ptr::null())?;
        }
    }
    Ok(())
}

fn release_thread() {
    if let Some((stop, thread)) = HOLDER.lock().unwrap().take() {
        stop.store(true, Ordering::Relaxed);
        let _ = thread.join();
    }
}

/// Each output muted for it as it was before.
pub fn release(kept: &Mutex<Kept>) {
    release_thread();
    let muted = std::mem::take(&mut kept.lock().unwrap().muted);
    if muted.is_empty() {
        return;
    }
    // SAFETY: COM for this call's thread, undone after; the calls on it.
    unsafe {
        let init = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
        match CoCreateInstance::<_, IMMDeviceEnumerator>(&MMDeviceEnumerator, None, CLSCTX_ALL) {
            Ok(devices) => {
                for (id, was) in muted.iter().filter(|(_, was)| !*was) {
                    match volume(&devices, Some(id)).and_then(|(_, v)| v.SetMute(*was, std::ptr::null())) {
                        Ok(()) => logln!("privacy mode: the room's sound back"),
                        Err(e) => logln!("privacy mode: couldn't unmute {id}: {e}"),
                    }
                }
            }
            Err(e) => logln!("privacy mode: couldn't reach the sound to unmute it: {e}"),
        }
        if init {
            CoUninitialize();
        }
    }
}
