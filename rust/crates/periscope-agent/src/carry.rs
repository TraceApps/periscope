//! Moving from a person's own agent to the service, as the same computer:
//! its identity (what the server and paired devices know it by), its place
//! on the server, its paired devices and password, and detailed logging
//! kept on, all go with it. Without this the service would start with a
//! new identity, and the server would list it as a second computer beside
//! the old one, offline for good.
//!
//! The person's own process knows where its data is and runs the service's
//! install elevated with `--from <that folder>` (the elevated one may be
//! another account, an administrator's, with a profile of its own); the
//! service's install copies it in ([carry]), and once that's done the
//! person's own process clears its copy ([forget]), so two agents never
//! share one identity.

use std::path::Path;

use anyhow::Result;

/// What goes: the identity, the server's sign-in, paired devices and the
/// password, and detailed logging kept on.
const CARRIED: [&str; 4] = ["identity", "server.json", "access.json", "detailed-logging"];

/// Copies a person's agent data from [from] into the service's folder [to],
/// over whatever an earlier service left there (one uninstalled without
/// forgetting): the caller only does it for a service not installed yet.
/// What [from] doesn't have is cleared from [to] too, so the two match.
///
/// Only plain files, small, and (on Linux) the folder owner's: never a link
/// or a junction, which could point the elevated install at another
/// person's agent, or at anything else root or SYSTEM can read.
pub fn carry(from: &Path, to: &Path) -> Result<()> {
    let folder = std::fs::symlink_metadata(from)?;
    anyhow::ensure!(folder.is_dir() && !folder.file_type().is_symlink(), "{} isn't a plain folder", from.display());
    for name in CARRIED {
        let file = from.join(name);
        match std::fs::symlink_metadata(&file) {
            Ok(m) => {
                anyhow::ensure!(m.is_file() && !m.file_type().is_symlink(), "{name} isn't a plain file");
                anyhow::ensure!(m.len() <= 1 << 20, "{name} is too big");
                #[cfg(unix)]
                {
                    use std::os::unix::fs::MetadataExt as _;
                    anyhow::ensure!(m.uid() == folder.uid(), "{name} isn't its folder owner's");
                }
                crate::os::write_private(&to.join(name), &std::fs::read(&file)?)?;
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                let _ = std::fs::remove_file(to.join(name));
            }
            Err(e) => return Err(e.into()),
        }
    }
    Ok(())
}

/// The person's own agent folder for an install run elevated already (an
/// administrator's PowerShell, a terminal's sudo or pkexec), which has no
/// `--from`: the account running it on Windows (not SYSTEM, which has no
/// agent of its own: a management tool's install), or whoever ran sudo or
/// pkexec on Linux.
pub fn invoker_dir() -> Option<std::path::PathBuf> {
    #[cfg(windows)]
    {
        let appdata = std::path::PathBuf::from(std::env::var_os("APPDATA")?);
        let system = appdata.to_string_lossy().to_ascii_lowercase().contains("systemprofile");
        (!system).then(|| appdata.join("Periscope Agent"))
    }
    #[cfg(target_os = "linux")]
    {
        let uid: u32 = std::env::var("SUDO_UID").or_else(|_| std::env::var("PKEXEC_UID")).ok()?.parse().ok()?;
        let (_, _, home) = crate::hostd::passwd_of(uid).filter(|_| uid != 0)?;
        Some(home.join(".config/periscope-agent"))
    }
}

/// Whether [dir] has an agent's identity to carry.
pub fn has_identity(dir: &Path) -> bool {
    dir.join("identity").exists()
}

/// A person's own copy cleared, once the service has it.
pub fn forget(from: &Path) {
    for name in CARRIED {
        let _ = std::fs::remove_file(from.join(name));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_persons_agent_is_carried_into_the_service() {
        let base = std::env::temp_dir().join(format!("periscope-agent-carry-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&base);
        let (from, to) = (base.join("person"), base.join("service"));
        std::fs::create_dir_all(&from).unwrap();
        std::fs::create_dir_all(&to).unwrap();
        std::fs::write(from.join("identity"), "key").unwrap();
        std::fs::write(from.join("server.json"), "{\"device\":3}").unwrap();
        std::fs::write(from.join("access.json"), "{}").unwrap();
        // An earlier service's leftovers are replaced, all of them.
        std::fs::write(to.join("identity"), "old").unwrap();
        std::fs::write(to.join("detailed-logging"), "on").unwrap();
        assert!(has_identity(&from));
        carry(&from, &to).unwrap();
        assert_eq!(std::fs::read_to_string(to.join("identity")).unwrap(), "key");
        assert_eq!(std::fs::read_to_string(to.join("server.json")).unwrap(), "{\"device\":3}");
        assert!(to.join("access.json").exists() && !to.join("detailed-logging").exists());
        forget(&from);
        assert!(!has_identity(&from) && !from.join("server.json").exists());
        // A link is never followed.
        #[cfg(unix)]
        {
            std::fs::write(base.join("elsewhere"), "secret").unwrap();
            std::os::unix::fs::symlink(base.join("elsewhere"), from.join("identity")).unwrap();
            assert!(carry(&from, &to).is_err());
            let linked = base.join("linked");
            std::os::unix::fs::symlink(&from, &linked).unwrap();
            assert!(carry(&linked, &to).is_err());
        }
        let _ = std::fs::remove_dir_all(&base);
    }
}
