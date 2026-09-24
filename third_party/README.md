# third_party

## irondash_engine_context

A vendored copy of `irondash_engine_context` 0.5.5 with one change: its bundled
`cargokit/gradle/plugin.gradle` is replaced with the version flutter_rust_bridge
ships.

The published package's copy calls `Project.exec()`, which **Gradle 9 removed**,
so the Android build fails with:

```
Could not find method exec() for arguments [...] on project
':irondash_engine_context'
```

flutter_rust_bridge already patched their copy of cargokit to use
`ExecOperations`, so the fix is simply to use theirs. Upstream
`irondash/cargokit` still used `project.exec` when this was vendored.

Downgrading to Gradle 8 is not an option here: Flutter resolves its JDK from
Android Studio's bundle (Java 25) ahead of `JAVA_HOME`, and Gradle 8 does not
support Java 25. Pinning `org.gradle.java.home` does not help either, because
Flutter's compatibility check runs before Gradle does.

**Remove this once irondash ships a Gradle 9 compatible cargokit**, then drop
the `dependency_overrides` entry in `pubspec.yaml`.

### Second change: `compileSdk`

`android/build.gradle` is bumped from `compileSdkVersion 31` to `36`. As a
pub-cache package Flutter's plugin machinery papers over this, but as a path
dependency the package builds with its own value, and 31 is below what its own
androidx dependencies require (`checkDebugAarMetadata` fails with 20 issues).

## ironrdp-rdpdr-native

`rust/crates/periscope-rdp/src/drive_nix.rs` is IronRDP's POSIX drive
redirection backend (`crates/ironrdp-rdpdr-native/src/nix/backend.rs` at
revision b149f500). The crate only builds it for Linux and macOS, and
Android is neither, although it is POSIX and `nix` supports it. Two changes:
paths from the server are confined to the shared folder (upstream lets `..`
walk out of it), and truncation uses `File::set_len`, since libc's
`ftruncate` takes a different integer on Android. Its license is in
`ironrdp-rdpdr-native/LICENSE-MIT`.
