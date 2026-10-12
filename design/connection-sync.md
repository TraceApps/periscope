# Syncing saved connections to the server

Status: built (see BACKLOG.md, "Sync saved connections to the server"). This
is the plan as written; where it differs, the code is right: conflicts are a
three-way merge against the last synced copy (`lib/features/backup/sync_merge.dart`),
and the labels are Synced Connections and Sync Now.

Requested 2026-10-02: every person should be able to sync their locally saved
connections (the host list) to the server, for backup and restore as well as
for staying in step across devices. Local stays an option, and the default.

## Principles

- **Optional and local-first.** Off by default; the app works from its own files
  whether or not a server is set up.
- **The server can't read it.** The app encrypts the existing backup (Argon2id +
  XChaCha20-Poly1305, `lib/features/backup/`) with a **sync passphrase** kept
  only by the person (and, once entered, in the device's vault so syncing is
  automatic). The server stores an opaque blob per person. An admin sees sizes
  and times, nothing else. A forgotten passphrase is unrecoverable, as with
  backups today.
- **Secrets are a choice.** Same as the backup dialog: hosts only, or hosts plus
  saved passwords, SSH keys and passphrases.
- **Never overwrite silently.** Pushes carry the version they were made from; a
  push from a stale copy is refused (409) and the app merges first.
- **History.** The server keeps the last 5 versions per person (restore an
  earlier one).

## Phases

1. **Server store (done).** `user_sync` table; `GET /api/me/sync` (status and
   versions), `GET /api/me/sync/{latest|n}`, `PUT /api/me/sync?base=n&device=`,
   `DELETE /api/me/sync`; size cap `PERISCOPE_SYNC_MAX_MB` (default 8, 0 = off).
2. **App: backup to the server (manual).** Settings > Periscope Server > Sync My
   Connections: choose what to include, set the passphrase, **Back Up Now**,
   **Restore** (latest or an earlier version, alongside or replacing), **Delete
   From Server**. Last synced time and device shown.
3. **App: automatic sync.** After a change to hosts (debounced), on launch and
   on resume: pull, three-way merge, push. Needs `updatedAt` per host and
   tombstones for deleted hosts (host model change, migration of
   `hosts.json`), so two devices that edit different hosts merge cleanly and a
   delete on one device propagates. Conflicts on the same host: newest wins,
   the loser is kept in the version history.
4. **New device.** After signing in, if something is kept: "Restore your
   connections from this server?" with the passphrase prompt.
5. **Web console.** Shows last synced time, device and size per person, and
   Delete (under Account). It cannot decrypt, by design. If the web client
   later gets saved hosts (gateway), decrypting in the browser (WebCrypto with
   an Argon2 WASM) is the zero-knowledge path; a server-side vault would be a
   separate, explicit opt-in.
6. **Shared folders/groups** across people stay a separate later item.

## Not in scope

The app lock, the updater's GitHub token and per-device paths are never
included (as with backups).
