# Contributing to Periscope

Thanks for your interest in Periscope.

## Reporting bugs

- Open an issue at [github.com/traceapps/periscope/issues](https://github.com/traceapps/periscope/issues/new/choose):
  **Bug Report** for something broken, **Hardware Report** for what worked
  and what didn't on your own phone, PC or graphics card (see
  [Tested On](docs/tested-on.md)), and questions in
  [Discussions](https://github.com/traceapps/periscope/discussions).
- A security problem goes privately to the repository's **Security** tab,
  **Report a vulnerability**, never in a public issue (see
  [SECURITY.md](SECURITY.md)).
- Include your version (Settings > About), the platform (Android, Linux,
  Windows, or a browser), what you connected to (RDP, VNC, SSH or a
  Periscope computer), what you expected, and what you saw.
- A log helps most: in the app, **Settings > About > Diagnostics**, turn on
  **Diagnostic Logging**, reproduce, then share the log. A computer's own log
  is on its page, in the app or the web console (**Get Logs**). Read it before posting
  publicly: it names your computers and their addresses.

## Suggesting features

- Open an issue describing the use case before writing code; it helps avoid
  building something that won't get merged.
- Check [BACKLOG.md](BACKLOG.md) first; the feature may already be planned or
  deliberately left out.

## Pull requests

- **Target the `dev` branch, not `main`.** All work lands on `dev` first,
  gets tested there, and goes to `main` at release time.
- Keep changes focused, one concern per PR.
- **The app and the web console are one product:** a change to something
  both have is made on both, with the same words, icons and states (see
  [ARCHITECTURE.md](ARCHITECTURE.md)).
- CI (`.github/workflows/test.yml`) runs on every pull request and push to
  `dev`: `flutter analyze` and `flutter test`; `npm ci`, `npm test` and
  `npm run build` in `rust/crates/periscope-server/web`; `cargo test` for
  periscope-agent, periscope-server, periscope-stream and periscope_api;
  `tool/tokens.py`, `tool/icons.py` and `tool/strings.py` with `--check`; and
  a strict MkDocs build of `docs/`. Run them before you push, and what CI
  doesn't: `cd rust && cargo check --workspace --all-targets && cargo test
  --workspace` covers the RDP and VNC crates too. A change to Windows-only agent code
  also needs `tool/build_agent_windows.sh check`, and a change to
  `rust/Cargo.lock` or the web's `package-lock.json` needs
  `python3 tool/rust_licenses.py`. Don't run `cargo fmt`; the code keeps long
  lines.
- A change to the web console or the browser viewer (`viewer.html`) is
  opened in a real browser before it's done: tests alone have let a page
  that doesn't load through.
- Fill in the pull request template's checklist.
- Update `CHANGELOG.md` under Unreleased if your change is user-visible, and
  the user guide in `docs/` where it describes what you changed.
- No DCO or CLA required.

## Translating

Periscope is translated with Flutter's `gen_l10n` and ARB files.
`lib/l10n/app_en.arb` is the English source and the only language edited in
this repository. Other languages come as `app_<code>.arb` files from
[Weblate](https://hosted.weblate.org/projects/periscope/), where no code is
needed: pick a language, or click **Add new translation** if yours isn't
listed, and Weblate commits the work to `dev`. Please translate there rather
than in a pull request. Missing strings fall back to English, so a partial
translation is fine. Translations show in the app (Linux, Windows and
Android), which follows the device's language; the web console and the agent's
own messages are English only. Keys are
stable names (`settingsPureBlack`), and
anything with a number uses ICU plurals, so a translation can get "1 host"
and "5 hosts" right in its own grammar. The web console uses the same words.

- Add English copy to `app_en.arb` in the same commit as the UI that uses it,
  then `flutter gen-l10n` (it also runs on every build). Generated code in
  `lib/l10n/generated/` is not committed: a fresh clone gets it from
  `flutter pub get`.
- Widgets use `context.l10n.someKey`; code with no `BuildContext` uses `tr`.
- A string the web console says too is listed in `design/web-strings.json`
  and used there as `t('key')`; then `python3 tool/strings.py`.
- `tool/i18n_guard.sh` fails on user-facing literals left in `lib/`.

## Test fixtures

Throwaway Docker servers back the end-to-end tests that need a real peer.
Nothing in the normal test run needs Docker; these tests skip unless their
environment variable is set. Tests use documentation addresses only, never a
real machine on your network.

| Fixture | Used by | Run |
|---|---|---|
| `test/fixtures/sshd` | SSH keys, SFTP, port forwarding | `PERISCOPE_SSHD=127.0.0.1:2222` |
| `rust/crates/periscope-vnc/tests/fixtures/vnc-color` | VNC color order, clipboard | `cargo test -p periscope-vnc --test color_order -- --ignored` |
| `rust/crates/periscope-vnc/tests/fixtures/vnc-tiger` | VNC decoders, CPU use | `cargo test --release -p periscope-vnc --test live_tiger -- --ignored --test-threads=1` (port 5910) |
| A libvncserver of your own on port 5905 | Tight with JPEG | `cargo test -p periscope-vnc --test tight_jpeg -- --ignored` |
| IronRDP's own server, in process | RDP everything | `cargo test -p periscope-rdp` |

The SSH fixture enables `AllowTcpForwarding`, which Alpine's default
`sshd_config` turns off. For the Connect Through test, put both containers on
one Docker network, publish only sshd, and set
`PERISCOPE_TUNNEL_TARGET=periscope-vnc-color:5900`.

For an RDP server Periscope won't talk to, `cargo run -p periscope-rdp
--example probe` connects and reports what happens (see its header for the
settings).

## Testing a session without the UI

Both desktop protocols can be exercised from a script:

```bash
# Frame pipeline throughput
PERISCOPE_PIPELINE_TEST=1 PERISCOPE_TEST_WIDTH=1920 PERISCOPE_TEST_HEIGHT=1080 \
  ./build/linux/x64/release/bundle/periscope   # grep PIPELINE

# A real VNC or RDP session
PERISCOPE_VNC_TEST=127.0.0.1:5901 PERISCOPE_TEST_PASSWORD=secret \
  ./build/linux/x64/debug/bundle/periscope     # grep SESSIONEVENT

PERISCOPE_RDP_TEST=host:3389 PERISCOPE_TEST_USER=user \
  PERISCOPE_TEST_PASSWORD=secret PERISCOPE_TEST_AUTH=tls \
  ./build/linux/x64/debug/bundle/periscope
```

`SESSIONEVENT BridgeEvent_FirstFrame` is the one that matters: it fires only
after pixels have been decoded and committed, so it tells a working session
from a handshake that succeeded and delivered nothing.

## Screenshots

README screenshots live in `docs/screenshots/` (numbered prefix for sort
order), rendered by the visual test harness in `test_visual/` with demo data,
never taken from real machines: `flutter test test_visual/shots_test.dart
--update-goldens` writes them to `test_visual/shots/` (not committed), to be
copied across. If your PR changes the UI shown in one,
render it again at the same size and theme (dark).

## License

By contributing you agree that your contribution is licensed under
[AGPL-3.0](LICENSE), the same license as the rest of Periscope.
