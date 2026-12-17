//! What the server keeps: one SQLite file in its data folder. Changes to the
//! layout are numbered steps, run once each, in order.

use std::path::Path;

use anyhow::{Context, Result};
use rusqlite::Connection;

/// Each step brings the database from the version before it to its own.
const STEPS: &[&str] = &[
    // 1: people and their sign-ins.
    "CREATE TABLE users (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        username TEXT NOT NULL UNIQUE COLLATE NOCASE,
        password TEXT NOT NULL,
        role TEXT NOT NULL CHECK (role IN ('admin', 'member')),
        created INTEGER NOT NULL
    );
    CREATE TABLE sessions (
        token TEXT PRIMARY KEY,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        expires INTEGER NOT NULL
    );",
    // 2: computers, and the one-time links that add them.
    "CREATE TABLE devices (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        owner_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        grp TEXT NOT NULL,
        access TEXT NOT NULL CHECK (access IN ('unattended', 'ask')),
        fingerprint TEXT NOT NULL,
        secret TEXT NOT NULL,
        about TEXT NOT NULL DEFAULT '{}',
        created INTEGER NOT NULL,
        last_seen INTEGER NOT NULL
    );
    CREATE TABLE join_links (
        token TEXT PRIMARY KEY,
        owner_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        grp TEXT NOT NULL,
        access TEXT NOT NULL CHECK (access IN ('unattended', 'ask')),
        expires INTEGER NOT NULL,
        device_id INTEGER REFERENCES devices(id) ON DELETE SET NULL
    );",
    // 3: people invited, passwords reset, computers shared, and when each
    // person was last about.
    "ALTER TABLE users ADD COLUMN last_active INTEGER;
    CREATE TABLE invites (
        token TEXT PRIMARY KEY,
        kind TEXT NOT NULL CHECK (kind IN ('invite', 'reset')),
        role TEXT CHECK (role IN ('admin', 'member')),
        user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
        created_by INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created INTEGER NOT NULL,
        expires INTEGER NOT NULL,
        used INTEGER
    );
    CREATE TABLE device_shares (
        device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        PRIMARY KEY (device_id, user_id)
    );",
    // 4: the activity log (activity.rs).
    "CREATE TABLE events (
        id INTEGER PRIMARY KEY,
        at INTEGER NOT NULL,
        actor_id INTEGER,
        actor_name TEXT,
        kind TEXT NOT NULL,
        device_id INTEGER,
        device_name TEXT,
        detail TEXT NOT NULL DEFAULT '{}',
        ip TEXT
    );
    CREATE INDEX events_at ON events(at);",
    // 5: which build each agent runs, and deploy keys (deploy.rs): links
    // that add any number of computers.
    "ALTER TABLE devices ADD COLUMN agent TEXT NOT NULL DEFAULT '{}';
    CREATE TABLE deploy_keys (
        token TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        owner_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        grp TEXT NOT NULL,
        access TEXT NOT NULL CHECK (access IN ('unattended', 'ask')),
        created INTEGER NOT NULL,
        expires INTEGER,
        max_uses INTEGER,
        uses INTEGER NOT NULL DEFAULT 0,
        revoked INTEGER
    );",
    // 6: the server's own settings (settings.rs).
    "CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);",
    // 7: help sessions: a help link adds a temporary computer, gone once
    // its agent is.
    "ALTER TABLE join_links ADD COLUMN help INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE devices ADD COLUMN temporary INTEGER NOT NULL DEFAULT 0;",
    // 8: sessions kept as their tokens' hashes (auth.rs), so a copy of the
    // database signs nobody in; the ones kept as they were end.
    "DELETE FROM sessions;",
    // 9: two-step verification (two_step.rs): the authenticator's secret,
    // the last code's step (none used twice), and recovery codes, hashed.
    "ALTER TABLE users ADD COLUMN totp_secret TEXT;
    ALTER TABLE users ADD COLUMN totp_step INTEGER NOT NULL DEFAULT 0;
    CREATE TABLE recovery_codes (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        code TEXT NOT NULL
    );",
    // 10: computers removed while offline, to uninstall when their agent
    // next comes (agents.rs): the device id and its secret's hash.
    "CREATE TABLE uninstalls (
        device_id INTEGER NOT NULL,
        secret TEXT NOT NULL,
        created INTEGER NOT NULL
    );",
    // 11: a computer's page (devices.rs): its hardware, disks and addresses
    // as its agent says them, the address it connects to the server from,
    // and notes about it.
    "ALTER TABLE devices ADD COLUMN machine TEXT NOT NULL DEFAULT '{}';
    ALTER TABLE devices ADD COLUMN address TEXT;
    ALTER TABLE devices ADD COLUMN notes TEXT NOT NULL DEFAULT '';",
    // 12: a help link's six-digit code, for the person to type at /help
    // rather than be sent a link, and when they opened it.
    "ALTER TABLE join_links ADD COLUMN code TEXT;
    ALTER TABLE join_links ADD COLUMN opened INTEGER;",
    // 13: until when a computer's agent logs in detail (diagnostics, from
    // its page or at the computer).
    "ALTER TABLE devices ADD COLUMN diagnostics_until INTEGER;",
    // 14: tags on computers, for finding and acting on them together
    // (devices.rs): lowercase words, comma between.
    "ALTER TABLE devices ADD COLUMN tags TEXT NOT NULL DEFAULT '';",
    // 15: what each person a computer is shared with may do (devices.rs):
    // bits for control (1), files (2) and the clipboard (4), everything by
    // default, as sharing has always been.
    "ALTER TABLE device_shares ADD COLUMN rights INTEGER NOT NULL DEFAULT 7;",
    // 16: signing in with a single sign-on provider (oidc.rs): people's
    // email addresses (to find them by, when a provider says it's verified),
    // the providers an admin added, and which of their accounts is whose.
    "ALTER TABLE users ADD COLUMN email TEXT;
    CREATE TABLE oidc_providers (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        issuer TEXT NOT NULL,
        client_id TEXT NOT NULL,
        client_secret TEXT NOT NULL,
        scopes TEXT NOT NULL DEFAULT 'openid profile email',
        link_by_email INTEGER NOT NULL DEFAULT 1,
        auto_register INTEGER NOT NULL DEFAULT 0,
        admin_claim TEXT NOT NULL DEFAULT '',
        admin_value TEXT NOT NULL DEFAULT '',
        enabled INTEGER NOT NULL DEFAULT 1,
        created INTEGER NOT NULL
    );
    CREATE TABLE oidc_links (
        provider_id INTEGER NOT NULL REFERENCES oidc_providers(id) ON DELETE CASCADE,
        subject TEXT NOT NULL,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        email TEXT,
        PRIMARY KEY (provider_id, subject)
    );",
    // 17: a provider the environment describes (PERISCOPE_OIDC_...), kept
    // as it says on every start and shown locked in Settings.
    "ALTER TABLE oidc_providers ADD COLUMN from_env INTEGER NOT NULL DEFAULT 0;",
    // Computers watched for going offline (see alerts.rs).
    "ALTER TABLE devices ADD COLUMN watch INTEGER NOT NULL DEFAULT 0;",
    // A computer's latest picture, from the browser viewer (see pictures.rs).
    "CREATE TABLE device_pictures (
        device_id INTEGER PRIMARY KEY REFERENCES devices(id) ON DELETE CASCADE,
        at INTEGER NOT NULL,
        jpeg BLOB NOT NULL
    );",
    // A person's connections, encrypted by the app, kept for a new device to
    // restore from (see sync.rs).
    "CREATE TABLE user_sync (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        version INTEGER NOT NULL,
        at INTEGER NOT NULL,
        device TEXT NOT NULL DEFAULT '',
        size INTEGER NOT NULL,
        blob BLOB NOT NULL,
        PRIMARY KEY (user_id, version)
    );",
    // Links to watch a computer without an account (see share.rs).
    "CREATE TABLE share_links (
        token TEXT PRIMARY KEY,
        device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
        created_by INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created INTEGER NOT NULL,
        expires INTEGER NOT NULL,
        uses_left INTEGER,
        ask INTEGER NOT NULL DEFAULT 1
    );",
    // Machines people open a terminal to from the web (see gateway.rs).
    "CREATE TABLE saved_hosts (
        id INTEGER PRIMARY KEY,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        label TEXT NOT NULL,
        address TEXT NOT NULL,
        port INTEGER NOT NULL DEFAULT 22,
        username TEXT NOT NULL DEFAULT '',
        host_key TEXT,
        created INTEGER NOT NULL
    );",
    // Hosts open as a VNC or RDP desktop too, can be shared, and (for the apps'
    // mirror of their own hosts) remember which of theirs they are.
    "ALTER TABLE saved_hosts ADD COLUMN protocol TEXT NOT NULL DEFAULT 'ssh';
     ALTER TABLE saved_hosts ADD COLUMN shared INTEGER NOT NULL DEFAULT 0;
     ALTER TABLE saved_hosts ADD COLUMN client_id TEXT;
     CREATE UNIQUE INDEX saved_hosts_client ON saved_hosts (user_id, client_id) WHERE client_id IS NOT NULL;
     CREATE TABLE saved_host_shares (
        host_id INTEGER NOT NULL REFERENCES saved_hosts(id) ON DELETE CASCADE,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        PRIMARY KEY (host_id, user_id)
     );",
    // Folders of saved hosts, shareable as a whole (see gateway.rs).
    "ALTER TABLE saved_hosts ADD COLUMN grp TEXT NOT NULL DEFAULT '';
     CREATE TABLE saved_folders (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        shared INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (user_id, name)
     );
     CREATE TABLE saved_folder_shares (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        with_user INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        PRIMARY KEY (user_id, name, with_user)
     );",
    // How an RDP host signs in: auto, tls (credentials after TLS, what KDE's
    // KRDP needs) or nla (CredSSP, what most Windows hosts need).
    "ALTER TABLE saved_hosts ADD COLUMN auth TEXT NOT NULL DEFAULT 'auto';",
    // Picture and connection choices for a desktop host (quality, scaling,
    // keyboard layout, desktop size, effects), as JSON; see gateway::valid_options.
    "ALTER TABLE saved_hosts ADD COLUMN options TEXT NOT NULL DEFAULT '{}';",
    // 27: when a saved host was last edited (by the web or the app), so a host
    // changed in both places can tell which edit is newer.
    "ALTER TABLE saved_hosts ADD COLUMN updated INTEGER NOT NULL DEFAULT 0;
     UPDATE saved_hosts SET updated = created;",
    // 28: a host opened once without saving it (Quick Connect): kept out of the
    // lists and the app's mirror, and removed after a while.
    "ALTER TABLE saved_hosts ADD COLUMN temp INTEGER NOT NULL DEFAULT 0;",
    // 29: a person's look (theme, accent, pure black, less motion, terminal
    // colors), kept so the app and the web console follow each other. Each choice
    // has the time (milliseconds) it was made, and the newest wins.
    "CREATE TABLE user_prefs (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        key TEXT NOT NULL,
        value TEXT NOT NULL,
        at INTEGER NOT NULL,
        PRIMARY KEY (user_id, key)
    );",
    // 30: when a saved host was last opened (Unix seconds), so the web and the
    // app can list the most recent first. Not an edit: `updated` stays.
    "ALTER TABLE saved_hosts ADD COLUMN last_used INTEGER;",
    // 31: the SSH host each person wakes a computer through (Wake Through), by
    // the id the app keeps for it (`client_id`). Each person's own, as the
    // routers are their own saved hosts; gone with the computer or the person.
    "CREATE TABLE device_wake_via (
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
        via TEXT NOT NULL,
        PRIMARY KEY (user_id, device_id)
    );",
    // 32: finding a person's latest connection to each computer (the
    // computers list's last_used, for "Recent") without reading every event.
    "CREATE INDEX events_connects ON events(actor_id, kind, device_id, at);",
    // 33: a saved host's last picture (pictures.rs), as a computer's: from
    // its web desktop or the app's session, gone with the host.
    "CREATE TABLE host_pictures (
        host_id INTEGER PRIMARY KEY REFERENCES saved_hosts(id) ON DELETE CASCADE,
        at INTEGER NOT NULL,
        image BLOB NOT NULL
    );",
    // 34: a person's own picture (pictures.rs), a small square, as the Trace
    // apps keep one: beside their name everywhere it shows.
    "CREATE TABLE user_pictures (
        user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        at INTEGER NOT NULL,
        image BLOB NOT NULL
    );",
    // 35: a saved host's picture is each person's own (a shared host opens
    // with each person's own sign-in, so their desktops differ). The ones
    // kept so far go: some may be one person's desktop on another's card.
    "DROP TABLE host_pictures;
    CREATE TABLE host_pictures (
        host_id INTEGER NOT NULL REFERENCES saved_hosts(id) ON DELETE CASCADE,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        at INTEGER NOT NULL,
        image BLOB NOT NULL,
        PRIMARY KEY (host_id, user_id)
    );
    -- A host pointed at another machine (its address, port or kind changed,
    -- from the web or an app) shows no one the last one's desktop.
    CREATE TRIGGER host_pictures_moved AFTER UPDATE OF address, port, protocol ON saved_hosts
    WHEN OLD.address IS NOT NEW.address OR OLD.port IS NOT NEW.port OR OLD.protocol IS NOT NEW.protocol
    BEGIN
        DELETE FROM host_pictures WHERE host_id = NEW.id;
    END;",
    // 36: when a person's Periscope app last kept their saved hosts in step
    // with the server (Show My Hosts in the Web Console), so the web console
    // can say which of its hosts the app has too.
    "CREATE TABLE host_sync (
        user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        at INTEGER NOT NULL
    );",
    // 37: a help link made by someone being helped to hand over control
    // (agents.rs handoff): the help device it came from, so the helper's
    // viewer offers Connect only to what this one handed over to.
    "ALTER TABLE join_links ADD COLUMN from_device INTEGER;",
    // 38: whether a person's email address is proven (a sign-in provider
    // vouched for it) or only typed by them (oidc.rs): only a proven one is
    // linked to on a provider's say-so, or someone could type another
    // person's address and be handed their sign-in. Before this, only the
    // address of an account a provider made (no password) is known to have
    // come from the provider, verified: those count as proven.
    "ALTER TABLE users ADD COLUMN email_proven INTEGER NOT NULL DEFAULT 0;
     UPDATE users SET email_proven = 1 WHERE email IS NOT NULL AND password = ''
       AND EXISTS (SELECT 1 FROM oidc_links l WHERE l.user_id = users.id AND l.email = users.email COLLATE NOCASE);",
    // 39: what Account > Signed-In Devices shows of each sign-in
    // (signed_in.rs): when it was made and last used, the address it was
    // last used from, and the browser or app and system it was made with.
    // The ones from before keep none of it ("Unknown device").
    "ALTER TABLE sessions ADD COLUMN created INTEGER;
     ALTER TABLE sessions ADD COLUMN used INTEGER;
     ALTER TABLE sessions ADD COLUMN address TEXT;
     ALTER TABLE sessions ADD COLUMN client TEXT;
     ALTER TABLE sessions ADD COLUMN system TEXT;
     ALTER TABLE sessions ADD COLUMN app INTEGER NOT NULL DEFAULT 0;",
    // Invite a Helper: one-time links into a help session (helper_invite.rs).
    "CREATE TABLE helper_invites (
        token TEXT PRIMARY KEY,
        device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
        created_by INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created INTEGER NOT NULL,
        expires INTEGER NOT NULL,
        used INTEGER NOT NULL DEFAULT 0,
        used_by INTEGER REFERENCES users(id) ON DELETE CASCADE
    );",
    // Run Command (commands.rs): each run, and how it went on each computer
    // (kept by the computer's name, so a removed computer's stays readable).
    "CREATE TABLE command_runs (
        id INTEGER PRIMARY KEY,
        by_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
        by_name TEXT NOT NULL,
        command TEXT NOT NULL,
        run_as TEXT NOT NULL,
        timeout INTEGER NOT NULL,
        created INTEGER NOT NULL
     );
     CREATE TABLE command_results (
        run_id INTEGER NOT NULL REFERENCES command_runs(id) ON DELETE CASCADE,
        device_id INTEGER NOT NULL,
        device_name TEXT NOT NULL,
        state TEXT NOT NULL,
        exit_code INTEGER,
        output TEXT NOT NULL DEFAULT '',
        cut INTEGER NOT NULL DEFAULT 0,
        account TEXT,
        started INTEGER NOT NULL,
        ended INTEGER,
        event_id INTEGER,
        PRIMARY KEY (run_id, device_id)
     );
     CREATE INDEX command_results_device ON command_results (device_id);",
    // Leave a Note: notes for whoever uses a computer, kept until its agent
    // says they were read (notes.rs). Ids are never used twice (AUTOINCREMENT):
    // an agent still holding a deleted note mustn't take a new one for it.
    "CREATE TABLE notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
        from_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
        from_name TEXT NOT NULL,
        text TEXT NOT NULL,
        created INTEGER NOT NULL,
        delivered_at INTEGER,
        read_at INTEGER
    );
    CREATE INDEX notes_device ON notes (device_id, created);",
    // Session Reports (help_report.rs): one for each help session, kept
    // after its computer is gone; the agent's part and log as it sent them.
    "CREATE TABLE help_reports (
        device_id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        owner_id INTEGER,
        owner_name TEXT NOT NULL,
        secret TEXT NOT NULL,
        about TEXT NOT NULL DEFAULT '{}',
        kind TEXT,
        started INTEGER NOT NULL,
        ended INTEGER,
        how TEXT,
        ended_by TEXT,
        part TEXT,
        log TEXT,
        uploaded INTEGER
    );
    CREATE INDEX events_device ON events (device_id, at);",
    // Recordings kept on the server (recordings.rs): each part of a session
    // a computer recorded, its file in recordings/ once all of it is in.
    "CREATE TABLE recordings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        key TEXT NOT NULL UNIQUE,
        device_id INTEGER NOT NULL,
        computer TEXT NOT NULL,
        owner_id INTEGER,
        session TEXT NOT NULL DEFAULT '',
        part INTEGER NOT NULL DEFAULT 1,
        started INTEGER NOT NULL,
        ended INTEGER NOT NULL,
        seconds REAL NOT NULL DEFAULT 0,
        frames INTEGER NOT NULL DEFAULT 0,
        size INTEGER NOT NULL,
        codec TEXT NOT NULL DEFAULT 'h264',
        width INTEGER NOT NULL DEFAULT 0,
        height INTEGER NOT NULL DEFAULT 0,
        sound INTEGER NOT NULL DEFAULT 0,
        people TEXT NOT NULL DEFAULT '[]',
        cut TEXT,
        done INTEGER,
        created INTEGER NOT NULL
    );
    CREATE INDEX recordings_device ON recordings (device_id, started);",
    // Since when a computer's owner has it (a take-over moves it; a
    // recording from before then isn't theirs), and of the people in a
    // recording, those the server itself let in (recordings.rs).
    "ALTER TABLE devices ADD COLUMN owner_since INTEGER NOT NULL DEFAULT 0;
     ALTER TABLE recordings ADD COLUMN vouched TEXT;",
];

/// How many steps there are: the newest layout this server knows.
pub fn steps() -> usize {
    STEPS.len()
}

pub fn open(dir: &Path) -> Result<Connection> {
    std::fs::create_dir_all(dir).with_context(|| format!("can't make {}", dir.display()))?;
    let path = dir.join("periscope.db");
    let conn = Connection::open(&path).with_context(|| {
        format!(
            "can't open {} (the server's user must be able to write to {})",
            path.display(),
            dir.display()
        )
    })?;
    conn.execute_batch("PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL;")?;
    let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    // Made by a newer server (an image rolled back, an older build started
    // on the same folder): this one doesn't know its layout, and running on
    // it would fail in odd places later. Said now, and nothing is touched.
    if version as usize > STEPS.len() {
        // What works with no server running: the newer one again, or a
        // backup from before put in place by hand (Restore needs a server).
        anyhow::bail!(
            "{path} was made by a newer Periscope Server (its layout is version {version}; this server knows up to {known}), and nothing in it was changed. Run the newer server again (the image tag or build you had). To stay on this version instead: with the server stopped, move periscope.db, periscope.db-wal and periscope.db-shm out of {dir}, unpack a backup made before the update with gunzip, and put it there as periscope.db. The automatic backups are in {backups} (or wherever PERISCOPE_BACKUP_PATH points), named periscope-<date>-<time>.db.gz; one ending in .age was locked with a passphrase and is unlocked with `age -d` first.",
            path = path.display(),
            known = STEPS.len(),
            dir = dir.display(),
            backups = dir.join("backups").display(),
        );
    }
    for (i, step) in STEPS.iter().enumerate().skip(version as usize) {
        let tx = conn.unchecked_transaction()?;
        tx.execute_batch(step)
            .with_context(|| format!("database step {}", i + 1))?;
        tx.pragma_update(None, "user_version", i as i64 + 1)?;
        tx.commit()?;
    }
    // Saved hosts' tags from before the one tag rule, cleaned (idempotent:
    // nothing to do from the second start on).
    crate::gateway::clean_saved_tags(&conn)?;
    // Writable, or say so now: not first when someone signs in.
    let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    conn.pragma_update(None, "user_version", version).with_context(|| {
        format!(
            "can't write to {} (the server's user must own {})",
            path.display(),
            dir.display()
        )
    })?;
    Ok(conn)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_newer_servers_database_is_refused_and_left_alone() {
        let dir = std::env::temp_dir().join(format!("periscope-db-newer-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let newer = STEPS.len() as i64 + 1;
        open(&dir).unwrap().pragma_update(None, "user_version", newer).unwrap();
        let e = open(&dir).unwrap_err();
        let said = format!("{e:#}");
        assert!(said.contains("made by a newer Periscope Server"), "{said}");
        // What it says to do works without a running server.
        assert!(said.contains("Run the newer server again") && said.contains(&dir.join("backups").display().to_string()), "{said}");
        assert!(!said.to_lowercase().contains("restore a backup"), "{said}");
        let conn = Connection::open(dir.join("periscope.db")).unwrap();
        let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0)).unwrap();
        assert_eq!(version, newer);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_new_database_gets_every_step_and_opening_again_changes_nothing() {
        let dir = std::env::temp_dir().join(format!("periscope-db-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        open(&dir).unwrap();
        let conn = open(&dir).unwrap();
        let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0)).unwrap();
        assert_eq!(version as usize, STEPS.len());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn each_person_keeps_their_own_picture_of_a_host_until_it_points_elsewhere() {
        let dir = std::env::temp_dir().join(format!("periscope-db-pictures-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = open(&dir).unwrap();
        for (id, name) in [(1, "alex"), (2, "blair")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", rusqlite::params![id, name]).unwrap();
        }
        db.execute("INSERT INTO saved_hosts (id, user_id, label, protocol, address, port, username, grp, created, shared) VALUES (7, 1, 'Studio', 'rdp', '192.0.2.10', 3389, '', '', 0, 1)", []).unwrap();
        for user in [1, 2] {
            db.execute("INSERT INTO host_pictures (host_id, user_id, at, image) VALUES (7, ?1, 1, x'00')", [user]).unwrap();
        }
        let count = |db: &Connection| db.query_row("SELECT COUNT(*) FROM host_pictures WHERE host_id = 7", [], |r| r.get::<_, i64>(0)).unwrap();
        assert_eq!(count(&db), 2);
        // A new name or group keeps them.
        db.execute("UPDATE saved_hosts SET label = 'Studio PC', address = '192.0.2.10' WHERE id = 7", []).unwrap();
        assert_eq!(count(&db), 2);
        // Another machine: everyone's go.
        db.execute("UPDATE saved_hosts SET address = '192.0.2.11' WHERE id = 7", []).unwrap();
        assert_eq!(count(&db), 0);
        db.execute("INSERT INTO host_pictures (host_id, user_id, at, image) VALUES (7, 2, 1, x'00')", []).unwrap();
        db.execute("UPDATE saved_hosts SET port = 3390 WHERE id = 7", []).unwrap();
        assert_eq!(count(&db), 0);
        // And with the person, or the host.
        db.execute("INSERT INTO host_pictures (host_id, user_id, at, image) VALUES (7, 2, 1, x'00')", []).unwrap();
        db.execute("DELETE FROM users WHERE id = 2", []).unwrap();
        assert_eq!(count(&db), 0);
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
