# Changelog

## [1.0.0-dev02] - 2026-09-24

**Heads-up before installing:** Periscope's releases are private for now, so the new updater needs a GitHub token to see them: Settings, Updates, GitHub Token (a fine-grained token with read access to this repository's contents).

### Added

- **Updates:** Periscope checks for new releases and installs them in place, with a Stable or Dev channel, automatic checks at every launch, daily or weekly, and a banner when an update is ready.
- **Wake-on-LAN screen:** the bolt button on the Hosts screen lists every host that can be woken, with a Wake button each, and the ones still missing a MAC address, with how to find it.
- **Wake Through:** a host can be woken by an SSH host on its own network, such as the router, which works from anywhere; set it in Edit Host under Network.
- **MAC addresses fill themselves in** where possible: from the desktop's network table once a host answers, and from an SSH host when you connect.
- **Type as Key Presses** in Touch and Input, on by default.

### Fixed

- Typing on the on-screen keyboard repeated letters over and over on KDE hosts, or dropped some.
- Rotating the phone reconnected every open session.
- Going from Settings back to Hosts or Sessions left Settings on screen.
- Pinch to zoom was usually taken as a scroll.
- Sessions in landscape now use the whole screen, as they do upright.

## [1.0.0-dev01] - 2026-09-23

First test build.
