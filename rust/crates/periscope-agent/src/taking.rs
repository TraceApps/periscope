//! Taking the screen without holding up the stream: the desktop's portal can
//! take a minute to answer (or never, with no session bus or a backend that
//! doesn't), an X server held by another client's grab never replies, and
//! logind's tools have no limit of their own. Taken inline, any of them froze
//! every viewer (the one watching, and the one being let in, whose connection
//! gave up before it could hear why). Here it's taken on a thread of its own,
//! and the stream asks how it's going each time round, within a deadline.

use std::sync::mpsc::{Receiver, TryRecvError};
use std::time::{Duration, Instant};

use anyhow::{Result, anyhow};

/// How long taking the screen may take: long enough for X11, DRM, Windows and a
/// portal that remembers its answer.
pub const TAKE_WITHIN: Duration = Duration::from_secs(15);
/// While the desktop is asking someone at the computer (its portal's
/// dialog is up): a minute to answer.
pub const ASKED_WITHIN: Duration = Duration::from_secs(60);

/// What a viewer hears when the deadline passes.
pub const NOT_IN_TIME: &str = "the computer didn't share its screen in time (is it asking at the computer?)";

/// How taking the screen is going, each time it's asked.
pub enum Polled<T> {
    /// Still being taken, within its time.
    Waiting,
    /// Its time is up: the viewer waiting is told [NOT_IN_TIME]. It goes on
    /// being taken (only one at a time: a second would ask at the computer
    /// again, and a hung X server would leave a thread behind each time),
    /// and what it comes to is still answered.
    Late,
    /// Done: the screen, or why not.
    Done(Result<T>),
}

/// The screen being taken, on a thread of its own.
pub struct Taking<T> {
    answer: Receiver<Result<T>>,
    began: Instant,
    within: Duration,
    asked_within: Duration,
    asking: fn() -> bool,
    /// Its time was up, and that was said.
    late: bool,
}

impl<T: Send + 'static> Taking<T> {
    /// Starts [take] on a thread of its own. A result that comes after the
    /// deadline (or after this is dropped) is dropped with the thread, which
    /// lets the desktop's session go.
    pub fn start(take: impl FnOnce() -> Result<T> + Send + 'static) -> Self {
        Self::start_within(take, TAKE_WITHIN, ASKED_WITHIN, asking)
    }

    fn start_within(take: impl FnOnce() -> Result<T> + Send + 'static, within: Duration, asked_within: Duration, asking: fn() -> bool) -> Self {
        let (tell, answer) = std::sync::mpsc::sync_channel(1);
        let spawned = std::thread::Builder::new().name("take screen".into()).spawn({
            let tell = tell.clone();
            move || {
                let _ = tell.send(take());
            }
        });
        if let Err(e) = spawned {
            let _ = tell.send(Err(anyhow!("couldn't start taking the screen: {e}")));
        }
        Self { answer, began: Instant::now(), within, asked_within, asking, late: false }
    }

    /// A viewer waits for it from now: its time starts again.
    pub fn wait_again(&mut self) {
        self.began = Instant::now();
        self.late = false;
    }

    /// How it's going (see [Polled]): [Polled::Late] once when its time is
    /// up, then [Polled::Waiting] until it's done.
    pub fn poll(&mut self) -> Polled<T> {
        match self.answer.try_recv() {
            Ok(done) => Polled::Done(done),
            Err(TryRecvError::Disconnected) => Polled::Done(Err(anyhow!("taking the screen stopped after an internal error"))),
            Err(TryRecvError::Empty) => {
                let within = if (self.asking)() { self.asked_within } else { self.within };
                if !self.late && self.began.elapsed() > within {
                    self.late = true;
                    return Polled::Late;
                }
                Polled::Waiting
            }
        }
    }
}

/// Whether the desktop is asking someone at the computer to share it now.
fn asking() -> bool {
    #[cfg(target_os = "linux")]
    {
        crate::capture::asking()
    }
    #[cfg(not(target_os = "linux"))]
    {
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicBool, Ordering};

    /// What it came to, or that it was late, and when.
    fn wait_for<T: Send + 'static>(t: &mut Taking<T>) -> (Result<T>, Duration) {
        let began = Instant::now();
        loop {
            match t.poll() {
                Polled::Done(done) => return (done, began.elapsed()),
                Polled::Late => return (Err(anyhow!(NOT_IN_TIME)), began.elapsed()),
                Polled::Waiting => {}
            }
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn the_screen_is_taken_beside_the_stream() {
        // Polling never waits on the taking.
        let mut t = Taking::start_within(
            || {
                std::thread::sleep(Duration::from_millis(200));
                Ok(7)
            },
            Duration::from_secs(5),
            Duration::from_secs(5),
            || false,
        );
        let began = Instant::now();
        assert!(matches!(t.poll(), Polled::Waiting));
        assert!(began.elapsed() < Duration::from_millis(50));
        assert_eq!(wait_for(&mut t).0.unwrap(), 7);
        // Why it couldn't, as it was said.
        let mut t = Taking::<u8>::start_within(|| Err(anyhow!("no Remote Desktop portal")), Duration::from_secs(5), Duration::from_secs(5), || false);
        assert_eq!(format!("{:#}", wait_for(&mut t).0.unwrap_err()), "no Remote Desktop portal");
    }

    #[test]
    fn a_screen_that_never_comes_is_given_up_on_in_time() {
        // A desktop that never answers: the viewer hears why at the deadline.
        let mut t = Taking::<u8>::start_within(
            || {
                std::thread::sleep(Duration::from_secs(3));
                Ok(1)
            },
            Duration::from_millis(150),
            Duration::from_secs(5),
            || false,
        );
        let (done, took) = wait_for(&mut t);
        assert_eq!(format!("{:#}", done.unwrap_err()), NOT_IN_TIME);
        assert!(took < Duration::from_secs(1), "{took:?}");
    }

    #[test]
    fn a_late_take_goes_on_and_its_screen_is_kept() {
        // Late once, then still waited for (never a second take), and its
        // late answer is had all the same.
        let mut t = Taking::start_within(
            || {
                std::thread::sleep(Duration::from_millis(400));
                Ok(5)
            },
            Duration::from_millis(100),
            Duration::from_secs(5),
            || false,
        );
        let mut late = 0;
        let got = loop {
            match t.poll() {
                Polled::Late => late += 1,
                Polled::Done(done) => break done.unwrap(),
                Polled::Waiting => {}
            }
            std::thread::sleep(Duration::from_millis(5));
        };
        assert_eq!((late, got), (1, 5));
        // A viewer that comes to wait for it has its own time again.
        let mut t = Taking::start_within(|| { std::thread::sleep(Duration::from_millis(300)); Ok(1) }, Duration::from_millis(50), Duration::from_secs(5), || false);
        std::thread::sleep(Duration::from_millis(80));
        assert!(matches!(t.poll(), Polled::Late));
        t.wait_again();
        assert!(matches!(t.poll(), Polled::Waiting));
    }

    #[test]
    fn someone_being_asked_at_the_computer_has_longer() {
        static ASKING: AtomicBool = AtomicBool::new(true);
        let mut t = Taking::start_within(
            || {
                std::thread::sleep(Duration::from_millis(400));
                Ok(2)
            },
            Duration::from_millis(100),
            Duration::from_secs(5),
            || ASKING.load(Ordering::Relaxed),
        );
        assert_eq!(wait_for(&mut t).0.unwrap(), 2);
        ASKING.store(false, Ordering::Relaxed);
    }

    #[test]
    fn a_take_that_panics_is_said() {
        let mut t = Taking::<u8>::start_within(|| panic!("boom"), Duration::from_secs(5), Duration::from_secs(5), || false);
        assert!(format!("{:#}", wait_for(&mut t).0.unwrap_err()).contains("internal error"));
    }
}
