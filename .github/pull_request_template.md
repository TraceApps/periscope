<!-- Target the dev branch, not main. See CONTRIBUTING.md. -->

## What and Why

<!-- What this changes, and the problem it solves. Name the issue: "Fixes #123" or "For #123". -->

## How It Was Tested

<!-- What you ran and what you tried by hand, on which platforms. -->

## Checklist

- [ ] Targets `dev`, one concern per PR.
- [ ] The app and the web console (and the browser viewer, for a session) both have the change, with the same words, icons and states, or the PR says why they can't.
- [ ] `flutter analyze` and `flutter test` pass.
- [ ] `cd rust && cargo check --workspace && cargo test --workspace` passes (Windows-only agent code: `tool/build_agent_windows.sh check`).
- [ ] `npm run build && npm test` pass in `rust/crates/periscope-server/web` (for web changes).
- [ ] A web or viewer change was opened in a real browser.
- [ ] New words are in `lib/l10n/app_en.arb` (and `design/web-strings.json` for the web), then `flutter gen-l10n` and `python3 tool/strings.py`.
- [ ] `CHANGELOG.md` under Unreleased and the docs in `docs/` are updated, if people will notice the change.
