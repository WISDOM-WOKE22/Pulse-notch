# Changelog

Notable changes to PulseNotch. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). The full build log is in [docs/BUILD_PLAN.md](./docs/BUILD_PLAN.md).

## [Unreleased]

### Fixed
- Agent hooks stopped working when the app moved: `~/.local/bin/pulsenotch-hook` is now a copy refreshed on every launch, not a link.
- Approval hooks could be cut off when the decision timeout was raised above 60 s; they now allow 315 s. Outdated installs show **Update…**.
- Permissions no longer asked again on every launch: one-time set-up window and `make signing` for a stable signature.

### Added
- Calendar: your next meeting in the island with a Join button for Zoom, Google Meet, Teams and Webex; a Calendar module with the day's events and a month grid.
- Settings v2: one dark window with six tabs (Home, Look, Activities, Agents, Controls, Privacy), cards with live previews, and ⌘F search.
- Alert sounds with sets, per-event choices and volume.
- Today's agent tokens and estimated spend, read from the agents' own local logs.
- Scroll over the island to change the volume; Esc closes the open island.
- Optional: keep the island out of screen sharing and screenshots.

### Changed
- Accent colour, roundness, peek length and the Tinted style now apply to the island.
- Device peeks stay quiet during Focus and over full-screen apps if you choose.

### Fixed
- The Settings tab bar and search button now respond to clicks.
- Album art no longer gets stuck on the app icon.
- The second live activity shows in its own bubble again.

## [0.3.0] — Media (tag `v0.3-media`)
- AirPods, Bluetooth, AirPlay and AirDrop peeks; Now Playing from any app with controls, lyrics and Up Next; usage rings; CI watcher.

## [0.2.0] — Agents (tag `v0.2-agents`)
- Claude Code, Codex, Cursor and Copilot CLI in the notch; Allow and Deny from the notch; Jump to Window; `pn run` command watcher; MCP server and local API.

## [0.1.0] — Shell (tag `v0.1-shell`)
- The island in the notch: hover, open, peeks and dots; battery, volume and brightness HUDs; gestures; quick menu.
