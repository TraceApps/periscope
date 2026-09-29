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
];

pub fn open(dir: &Path) -> Result<Connection> {
    std::fs::create_dir_all(dir).with_context(|| format!("can't make {}", dir.display()))?;
    let conn = Connection::open(dir.join("periscope.db"))?;
    conn.execute_batch("PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL;")?;
    let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    for (i, step) in STEPS.iter().enumerate().skip(version as usize) {
        let tx = conn.unchecked_transaction()?;
        tx.execute_batch(step)
            .with_context(|| format!("database step {}", i + 1))?;
        tx.pragma_update(None, "user_version", i as i64 + 1)?;
        tx.commit()?;
    }
    Ok(conn)
}

#[cfg(test)]
mod tests {
    use super::*;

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
}
