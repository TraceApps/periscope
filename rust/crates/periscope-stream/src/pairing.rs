//! Pairing by a code typed in: the computer shows a fresh random code, the
//! person types it on the device, and each end proves to the other that it
//! has the same code without sending it (SPAKE2, as Magic Wormhole uses).
//!
//! Someone listening learns nothing they could try codes against later, and
//! someone in the middle gets one guess, not a million. The proof also
//! covers both ends' fingerprints as each sees them, so a code relayed
//! through someone in the middle doesn't match.
//!
//! The exchange, after the viewer asks to pair (`P name`) and the agent
//! says `h enter`:
//! 1. viewer → agent: `K` + its SPAKE2 message;
//! 2. agent → viewer: `K` + its SPAKE2 message + its proof;
//! 3. viewer → agent: `k` + its proof (all zeros when the agent's didn't
//!    check out: the code was mistyped, or someone is in between).

use hmac::{Hmac, Mac};
use sha2::Sha256;
use spake2::{Ed25519Group, Identity, Password, Spake2};

/// A SPAKE2 message's length for this group.
pub const MESSAGE: usize = 33;
/// A proof's.
pub const PROOF: usize = 32;

/// A fresh random code: six digits, read out in threes.
pub fn new_code() -> String {
    let mut bytes = [0u8; 4];
    getrandom::getrandom(&mut bytes).expect("the system has no randomness");
    let n = u32::from_be_bytes(bytes) % 1_000_000;
    format!("{:03} {:03}", n / 1000, n % 1000)
}

/// One side's half of the exchange, begun with the code.
pub struct Exchange {
    state: Spake2<Ed25519Group>,
    /// What to send the other end.
    pub message: Vec<u8>,
}

/// The digits of a code, however it was typed.
fn digits(code: &str) -> String {
    code.chars().filter(char::is_ascii_digit).collect()
}

impl Exchange {
    pub fn start(code: &str) -> Self {
        let (state, message) = Spake2::<Ed25519Group>::start_symmetric(
            &Password::new(digits(code).as_bytes()),
            &Identity::new(b"periscope-pair"),
        );
        Self { state, message }
    }

    /// The shared key, from the other end's message; the same at both ends
    /// only when both had the same code.
    pub fn finish(self, theirs: &[u8]) -> Option<Vec<u8>> {
        self.state.finish(theirs).ok()
    }
}

/// One end's proof that it has [key], for the link between [agent] and
/// [viewer] as it sees them. [role] is "agent" or "viewer", so neither
/// proof can be sent back as the other.
pub fn proof(key: &[u8], role: &str, agent: &str, viewer: &str) -> [u8; PROOF] {
    let mut mac = Hmac::<Sha256>::new_from_slice(key).expect("any key length works");
    mac.update(format!("periscope-pair|{role}|{agent}|{viewer}").as_bytes());
    mac.finalize().into_bytes().into()
}

/// Whether [theirs] is the proof expected, in constant time.
pub fn proof_matches(key: &[u8], role: &str, agent: &str, viewer: &str, theirs: &[u8]) -> bool {
    let mut mac = Hmac::<Sha256>::new_from_slice(key).expect("any key length works");
    mac.update(format!("periscope-pair|{role}|{agent}|{viewer}").as_bytes());
    mac.verify_slice(theirs).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(agent_code: &str, viewer_code: &str, agent_sees: (&str, &str), viewer_sees: (&str, &str)) -> (bool, bool) {
        let a = Exchange::start(agent_code);
        let v = Exchange::start(viewer_code);
        let (a_msg, v_msg) = (a.message.clone(), v.message.clone());
        let ka = a.finish(&v_msg).unwrap();
        let kv = v.finish(&a_msg).unwrap();
        let from_agent = proof(&ka, "agent", agent_sees.0, agent_sees.1);
        let viewer_trusts = proof_matches(&kv, "agent", viewer_sees.0, viewer_sees.1, &from_agent);
        let from_viewer = proof(&kv, "viewer", viewer_sees.0, viewer_sees.1);
        let agent_trusts = proof_matches(&ka, "viewer", agent_sees.0, agent_sees.1, &from_viewer);
        (viewer_trusts, agent_trusts)
    }

    #[test]
    fn the_same_code_pairs() {
        assert_eq!(run("123 456", "123456", ("A", "V"), ("A", "V")), (true, true));
    }

    #[test]
    fn a_mistyped_code_does_not() {
        assert_eq!(run("123 456", "123 457", ("A", "V"), ("A", "V")), (false, false));
    }

    #[test]
    fn someone_in_between_does_not_match_even_with_the_code() {
        // The viewer sees the one in between's certificate, not the agent's.
        assert_eq!(run("123 456", "123 456", ("A", "V"), ("M", "V")), (false, false));
    }

    #[test]
    fn codes_are_six_digits() {
        let c = new_code();
        assert_eq!(digits(&c).len(), 6);
        assert_eq!(c.len(), 7);
    }
}
