# PulseNotch

A native macOS notch utility: AI agents, live activities, music and system HUDs in the Dynamic Island–style area around the MacBook notch.

Specs: [PRD.md](./PRD.md) · [FEATURES.md](./FEATURES.md) · [AGENTS.md](./AGENTS.md) · [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) · [MUSIC.md](./MUSIC.md) · [SETTINGS.md](./SETTINGS.md) · **Build tracker: [BUILD_PLAN.md](./BUILD_PLAN.md)**

## Requirements
- macOS 15 or later, Xcode 16 or later (built here with Xcode 27.3)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

The Makefile uses `/Applications/Xcode.app` even if `xcode-select` points at the Command Line Tools.

## Build & run
```sh
make test       # all package tests (swift-testing)
make run        # generate the Xcode project, build, launch (menu bar icon appears)
make stop       # quit it
make diagnose   # hardware trial runs: notch geometry, brightness, media keys, battery, Now Playing, Bluetooth
make tools      # pulsenotch-hook, pn, pulsenotch-mcp
```
Open `PulseNotch.xcodeproj` (after `make project`) to work in Xcode. The project file is generated from `project.yml`: edit that, not the `.xcodeproj`.

### Debug helpers (Debug builds only)
- Menu bar icon → **Demo** triggers every island state; **Design Gallery…** shows all tokens and controls.
- From a shell: `open pulsenotch://demo/permission` (also `volume`, `done`, `critical`, `charging`, `music`, `meeting`, `all`, `clear`) and `open pulsenotch://island/open|close`.
- The island is hidden from screenshots and screen sharing (F20). For design checks launch with
  `open build/Build/Products/Debug/PulseNotch.app --args -PNAllowCapture YES`.
- Logs: `log stream --predicate 'subsystem == "app.pulsenotch"' --level debug`

## Layout
```
App/                       thin app target: AppDelegate, menu bar, wiring
Packages/PulseNotchKit/    every module as its own target (see BUILD_PLAN.md §2)
  Sources/PNCore           Activity, ActivityArbiter, NotchStateStore, services, SettingsStore
  Sources/PNDesign         tokens, motion, shared controls, Design Gallery
  Sources/PNShell          panel, notch geometry, island layout and view
  Sources/PNSystem         battery, brightness, media keys (S06 probes → S11–S13)
  Sources/PNProtocol       socket protocol shared with the CLI tools
  Sources/pulsenotch-hook, pn, pulsenotch-mcp, pn-diagnose
project.yml · Makefile
```
Rule: feature modules never import each other. They publish `Activity` values to `NotchStateStore`; the shell renders.
