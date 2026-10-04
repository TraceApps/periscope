//! While someone's watching, the agent's timing comes first. On Windows
//! that takes asking: timers there wake every 15.6 ms unless a program asks
//! for finer, Windows 11 ignores that ask from a program with no window on
//! screen (the agent's) unless told not to, and it may slow a background
//! program's threads to save power (EcoQoS). The threads that carry the
//! picture also join the Multimedia Class Scheduler's "Games" task, so a
//! game hogging the computer doesn't starve them. Elsewhere this is a no-op.

/// Held while a viewer is connected: finer timers and full speed, given
/// back when it's dropped.
pub struct Boost(());

impl Boost {
    pub fn new() -> Self {
        #[cfg(windows)]
        win::begin();
        Boost(())
    }
}

impl Drop for Boost {
    fn drop(&mut self) {
        #[cfg(windows)]
        win::end();
    }
}

/// The calling thread carries the picture: it's scheduled ahead of
/// ordinary work for as long as it lives.
pub fn picture_thread() {
    #[cfg(windows)]
    win::task(windows::core::w!("Games"));
}

/// The calling thread carries the sound: the same, as audio.
#[cfg(windows)]
pub fn sound_thread() {
    #[cfg(windows)]
    win::task(windows::core::w!("Audio"));
}

#[cfg(windows)]
mod win {
    use windows::Win32::Media::{timeBeginPeriod, timeEndPeriod};
    use windows::Win32::System::Threading::{
        AvSetMmThreadCharacteristicsW, GetCurrentProcess, PROCESS_POWER_THROTTLING_CURRENT_VERSION,
        PROCESS_POWER_THROTTLING_EXECUTION_SPEED, PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION,
        PROCESS_POWER_THROTTLING_STATE, ProcessPowerThrottling, SetProcessInformation,
    };

    fn throttling(control: u32) {
        let state = PROCESS_POWER_THROTTLING_STATE {
            Version: PROCESS_POWER_THROTTLING_CURRENT_VERSION,
            ControlMask: control,
            // Each bit asked about, off: not slowed, timer asks not ignored.
            StateMask: 0,
        };
        // SAFETY: a plain struct of the size given, for this process.
        let _ = unsafe {
            SetProcessInformation(
                GetCurrentProcess(),
                ProcessPowerThrottling,
                &state as *const _ as *const _,
                std::mem::size_of::<PROCESS_POWER_THROTTLING_STATE>() as u32,
            )
        };
    }

    pub fn begin() {
        // One at a time: Windows 10 doesn't know the timer one, and would
        // refuse both together.
        throttling(PROCESS_POWER_THROTTLING_EXECUTION_SPEED);
        throttling(PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION);
        // SAFETY: paired with timeEndPeriod in end().
        unsafe { timeBeginPeriod(1) };
    }

    pub fn end() {
        // SAFETY: the timeBeginPeriod in begin().
        unsafe { timeEndPeriod(1) };
        // Back to Windows deciding.
        throttling(0);
    }

    pub fn task(name: windows::core::PCWSTR) {
        let mut task = 0u32;
        // SAFETY: a task name and an out value for its index. The handle is
        // kept for the thread's life (Windows lets it go when the thread ends).
        if let Err(e) = unsafe { AvSetMmThreadCharacteristicsW(name, &mut task) } {
            eprintln!("thread priority: {e}");
        }
    }
}
