//! Who may connect, and how: the agent's own identity, the devices paired
//! with it, and the ways in for others (a password, a one-time code, or
//! someone at the computer allowing it), kept in the agent's config folder.
//!
//! The ways in, all of them the person's choice:
//! * a paired device connects on its own, unattended;
//! * pairing a new one needs someone at the computer to allow it, after
//!   checking the code both screens show (see periscope_stream::identity);
//! * "just this once" is allowed at the computer the same way, and not kept;
//! * a password lets a device in without anyone at the computer (and can
//!   pair it while it's at it);
//! * a one-time code, read off the computer, lets one connection in within
//!   ten minutes, for helping someone;
//! * "ask every time" makes someone at the computer allow every connection,
//!   paired or not.

use std::path::PathBuf;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::{Context, Result};
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use periscope_stream::identity::Identity;
use serde::{Deserialize, Serialize};

/// A device paired with this computer.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Device {
    pub fingerprint: String,
    pub name: String,
    /// When it was paired and last connected, in seconds since 1970.
    pub paired: u64,
    pub last_seen: u64,
}

/// What's kept.
#[derive(Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Access {
    pub devices: Vec<Device>,
    /// Someone at the computer allows every connection, paired or not.
    pub ask_every_time: bool,
    /// Whoever's at the computer isn't told when a viewer connects and
    /// leaves (they are, by default; the tray icon shows it either way).
    pub quiet_connections: bool,
    /// Lock on Disconnect, as this computer's default (its page on the
    /// server): its session locks when the last viewer controlling it
    /// leaves (see crate::lock_leave). Off unless turned on.
    pub lock_on_disconnect: bool,
    /// No soft sound at the computer when a chat message arrives (there is
    /// one, by default).
    pub chat_sound_off: bool,
    /// Allow Run Command off: the server's Run Command is refused here (it's
    /// on by default; see crate::command).
    pub run_command_off: bool,
    /// Allow Port Forwarding off: viewers' forwards are refused here (on by
    /// default; see crate::forward).
    pub forward_off: bool,
    /// Allow Forwarding to Other Computers: forwards may reach other
    /// computers on this one's network, not only this computer itself
    /// (off by default).
    pub forward_others: bool,
    /// Allow Remote Printing off: the Periscope printer is taken away (or,
    /// where the agent can't, its printouts refused; see crate::print). On
    /// by default.
    pub print_off: bool,
    /// The password, hashed (Argon2), when one is set.
    pub password: Option<String>,
    /// A one-time code and when it stops working.
    pub one_time: Option<(String, u64)>,
}

/// Whether a chat message arriving plays the soft sound here (Chat Sound
/// in the settings).
pub fn chat_sound() -> bool {
    !Access::load().chat_sound_off
}

/// How long a one-time code works.
pub const ONE_TIME_FOR: Duration = Duration::from_secs(10 * 60);

pub fn dir() -> PathBuf {
    crate::os::config_dir()
}

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Writes a file only this user can read.
fn write_private(path: &std::path::Path, text: &str) -> Result<()> {
    crate::os::write_private(path, text.as_bytes())
}

/// This computer's identity, made on first use.
pub fn identity() -> Result<Identity> {
    let path = dir().join("identity");
    if let Some(id) = std::fs::read_to_string(&path).ok().as_deref().and_then(Identity::from_text) {
        return Ok(id);
    }
    let id = Identity::generate()?;
    write_private(&path, &id.to_text()).context("couldn't keep the agent's identity")?;
    Ok(id)
}

impl Access {
    fn path() -> PathBuf {
        dir().join("access.json")
    }

    /// As kept now (read afresh each time, so changes made while the agent
    /// runs, from its settings or the command line, count at once).
    pub fn load() -> Self {
        std::fs::read_to_string(Self::path())
            .ok()
            .and_then(|t| serde_json::from_str(&t).ok())
            .unwrap_or_default()
    }

    pub fn save(&self) -> Result<()> {
        write_private(&Self::path(), &serde_json::to_string_pretty(self)?)
    }

    pub fn device(&self, fingerprint: &str) -> Option<&Device> {
        self.devices.iter().find(|d| same(&d.fingerprint, fingerprint))
    }

    /// Pairs a device (again, if it was: the name is updated).
    pub fn pair(&mut self, fingerprint: &str, name: &str) {
        let t = now();
        self.devices.retain(|d| !same(&d.fingerprint, fingerprint));
        self.devices.push(Device {
            fingerprint: fingerprint.to_owned(),
            name: name.to_owned(),
            paired: t,
            last_seen: t,
        });
    }

    pub fn seen(&mut self, fingerprint: &str) {
        if let Some(d) = self.devices.iter_mut().find(|d| same(&d.fingerprint, fingerprint)) {
            d.last_seen = now();
        }
    }

    pub fn set_password(&mut self, password: Option<&str>) -> Result<()> {
        // Who came in with the old one goes through the door again.
        crate::joining::forget_direct();
        self.password = match password.filter(|p| !p.is_empty()) {
            Some(p) => {
                let salt = SaltString::generate(&mut argon2::password_hash::rand_core::OsRng);
                Some(
                    argon2::Argon2::default()
                        .hash_password(p.as_bytes(), &salt)
                        .map_err(|e| anyhow::anyhow!("{e}"))?
                        .to_string(),
                )
            }
            None => None,
        };
        Ok(())
    }

    pub fn password_matches(&self, password: &str) -> bool {
        let Some(hash) = self.password.as_deref().and_then(|h| PasswordHash::new(h).ok()) else {
            return false;
        };
        argon2::Argon2::default()
            .verify_password(password.as_bytes(), &hash)
            .is_ok()
    }

    /// A fresh one-time code: nine digits, read out in threes.
    pub fn new_one_time(&mut self) -> String {
        use argon2::password_hash::rand_core::RngCore as _;
        let n = argon2::password_hash::rand_core::OsRng.next_u32() % 1_000_000_000;
        let code = format!("{:03} {:03} {:03}", n / 1_000_000, n / 1000 % 1000, n % 1000);
        self.one_time = Some((code.clone(), now() + ONE_TIME_FOR.as_secs()));
        code
    }

    /// The one-time code, if it's still good.
    pub fn one_time_code(&self) -> Option<&str> {
        self.one_time
            .as_ref()
            .filter(|(_, until)| now() < *until)
            .map(|(c, _)| c.as_str())
    }

    /// Takes the one-time code if [code] is it: it works once.
    pub fn use_one_time(&mut self, code: &str) -> bool {
        let digits = |s: &str| s.chars().filter(char::is_ascii_digit).collect::<String>();
        let Some(current) = self.one_time_code() else { return false };
        let good = {
            use subtle::ConstantTimeEq as _;
            let (a, b) = (digits(current), digits(code));
            a.len() == b.len() && bool::from(a.as_bytes().ct_eq(b.as_bytes()))
        };
        if good {
            self.one_time = None;
        }
        good
    }

    /// The ways in, as the viewer is told them.
    pub fn methods(&self) -> Vec<&'static str> {
        let mut m = vec!["pair", "once"];
        if self.password.is_some() {
            m.push("password");
        }
        if self.one_time_code().is_some() {
            m.push("code");
        }
        m
    }
}

/// Whether two fingerprints are the same, however they're written.
pub fn same(a: &str, b: &str) -> bool {
    let norm = |s: &str| s.chars().filter(|c| *c != ':').collect::<String>().to_ascii_uppercase();
    norm(a) == norm(b)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_password_is_kept_hashed_and_checked() {
        let mut a = Access::default();
        a.set_password(Some("correct horse")).unwrap();
        assert!(!a.password.as_deref().unwrap().contains("horse"));
        assert!(a.password_matches("correct horse"));
        assert!(!a.password_matches("wrong"));
        a.set_password(None).unwrap();
        assert!(!a.password_matches("correct horse"));
    }

    #[test]
    fn a_one_time_code_works_once() {
        let mut a = Access::default();
        let code = a.new_one_time();
        assert!(a.methods().contains(&"code"));
        assert!(!a.use_one_time("000 000 001"));
        assert!(a.use_one_time(&code.replace(' ', "")));
        assert!(!a.use_one_time(&code));
    }

    #[test]
    fn devices_pair_once_each() {
        let mut a = Access::default();
        a.pair("AA:BB", "Phone");
        a.pair("aabb", "Phone 2");
        assert_eq!(a.devices.len(), 1);
        assert_eq!(a.device("AA:BB").unwrap().name, "Phone 2");
    }
}
