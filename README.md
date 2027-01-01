# PulseNotch

**The keyboard-first, open notch for developers.** PulseNotch turns the area around the MacBook notch into a live, Dynamic Island–style surface for your AI agents, builds and the things your Mac is doing.

> *Never alt-tab to babysit an agent again.*

[![CI](https://github.com/WISDOM-WOKE22/Pulse-notch/actions/workflows/ci.yml/badge.svg)](https://github.com/WISDOM-WOKE22/Pulse-notch/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)

> **Status: pre-release.** PulseNotch is under active development and there are no signed downloads yet. You can build and run it from source today. See [the roadmap](./docs/BUILD_PLAN.md) for what is done and what is next.

---

## Features

| | |
|---|---|
| **AI agents** | Claude Code, Codex CLI, Cursor and GitHub Copilot CLI show up live in the notch: current step, checklist, "needs you", done or failed. Answer permission requests from the notch (opt-in per agent), jump to the agent's terminal, see usage and rate limits. |
| **Commands & CI** | Wrap any long command with `pn run …` and watch it finish from the notch. |
| **Custom agents** | A local socket API and an MCP server (`pulsenotch-mcp`) let any script or agent report progress. No API path can ever approve a permission request. |
| **System HUDs** | Volume, brightness and keyboard-backlight HUDs, battery and charging. |
| **Live activities** | AirPods and Bluetooth devices, AirPlay, AirDrop, Focus, and your next meeting with a Join button. |
| **Music** | Now Playing from any app, with controls, lyrics and Up Next where the source allows. |
| **Settings** | One window to turn every module on or off, theme the island and set gestures and sounds. |

Everything runs locally: nothing leaves your Mac, there is no account, and optional or privacy-sensitive features are off by default.

## Requirements

- A Mac running **macOS 15 Sequoia** or later (a notch is optional: Macs without one get a floating pill)
- **Xcode 16** or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Getting started

```sh
git clone https://github.com/WISDOM-WOKE22/Pulse-notch.git pulsenotch
cd pulsenotch
make run        # generates the Xcode project, builds the Mac app and launches it
```

Run `make` from the repo root: commands pass through to `macos/Makefile`. The website lives in its own repository, [Pulse-notch-site](https://github.com/WISDOM-WOKE22/Pulse-notch-site).

A PulseNotch icon appears in the menu bar. To connect an agent, open **Settings → Agents** and install its hooks. PulseNotch shows the exact change to the agent's config and backs up the file before writing it.

### Permissions that stay

macOS remembers each permission (Accessibility, Bluetooth, Calendars, Downloads, Focus) for an app's **signature**. Local builds are signed ad hoc, and an ad-hoc signature changes with every build, so macOS treats each rebuild as a new app and asks again. Run this once:

```sh
make signing    # uses your Apple Development certificate, or creates a local "PulseNotch Local Signing" one
make run        # grant the permissions one last time
```

From then on every build is signed with the same identity and macOS keeps your answers. On first launch PulseNotch shows a one-time **Set up PulseNotch** window: press **Allow all** and it asks for each permission the features you use need, one after another. It never prompts on launch after that. You can reopen it from **Settings → Privacy → Set up permissions…** or with `open pulsenotch://setup`.

Signed releases use a Developer ID certificate and notarization, which keeps permissions across updates too.

### Make targets

| Command | What it does |
|---|---|
| `make signing` | One time: a stable signing identity, so macOS keeps permissions across builds |
| `make project` | Generate `PulseNotch.xcodeproj` from `project.yml` |
| `make build` | Build the app (Debug) into `macos/build/` |
| `make run` / `make stop` | Build and launch the app / quit it |
| `make test` | Run all package tests (swift-testing) |
| `make tools` | Build the CLI tools: `pulsenotch-hook`, `pn`, `pulsenotch-mcp` |
| `make diagnose` | Hardware checks: notch geometry, brightness, media keys, battery, Now Playing, Bluetooth |
| `make lint` | `swift-format lint` |
| `make clean` | Remove build output and the generated project |

The Makefile uses `/Applications/Xcode.app` even if `xcode-select` points at the Command Line Tools. Override it with `DEVELOPER_DIR=…`.

To work in Xcode, run `make project` and open `macos/PulseNotch.xcodeproj`. The project file is generated, so edit `macos/project.yml`, not the `.xcodeproj`.

### Debug helpers (Debug builds only)

- Menu bar icon → **Demo** triggers every island state. **Design Gallery…** shows all tokens and controls.
- From a shell: `open pulsenotch://demo/permission` (also `volume`, `done`, `critical`, `charging`, `music`, `meeting`, `all`, `clear`) and `open pulsenotch://island/open|close`.
- The island is hidden from screenshots and screen sharing by default. To capture it, launch with
  `open macos/build/Build/Products/Debug/PulseNotch.app --args -PNAllowCapture YES`.
- Logs: `log stream --predicate 'subsystem == "app.pulsenotch"' --level debug`

## Project layout

```
.
├── macos/                            the Mac app
│   ├── App/                          app target: app delegate, menu bar, wiring between modules
│   │   ├── Sources/
│   │   ├── Resources/Assets.xcassets
│   │   ├── Helpers/NowPlaying/       Now Playing helper (loaded into Apple's perl, see docs/MUSIC.md §3.1)
│   │   ├── Info.plist
│   │   └── PulseNotch.entitlements
│   ├── Packages/PulseNotchKit/       Swift package: every module is its own target
│   │   ├── Sources/
│   │   │   ├── PNCore                Activity model, arbiter, state store, services, settings store
│   │   │   ├── PNDesign              design tokens, motion, shared controls, Design Gallery
│   │   │   ├── PNShell               notch panel, geometry, island layout and view
│   │   │   ├── PNSystem              battery, volume, brightness, media keys
│   │   │   ├── PNDevices             Bluetooth, AirPods, AirPlay, AirDrop
│   │   │   ├── PNMedia               Now Playing readers, lyrics, Up Next
│   │   │   ├── PNAgents              agent adapters, sessions, approvals, usage, CI
│   │   │   ├── PNCommands            command watcher (`pn run`)
│   │   │   ├── PNCalendar            next meeting and Join links
│   │   │   ├── PNSettings            Settings window
│   │   │   ├── PNProtocol            socket protocol shared with the CLI tools
│   │   │   ├── PNTestSupport         fakes and fixtures for tests and demos
│   │   │   └── pulsenotch-hook, pn, pulsenotch-mcp, pn-diagnose   (CLI tools)
│   │   └── Tests/                    one test target per module, with recorded fixtures
│   ├── project.yml                   XcodeGen project definition
│   └── Makefile
├── docs/                             product spec, feature specs, roadmap
├── .github/                          CI, issue and pull-request templates
└── Makefile                          runs macos/ commands from the root
```

**Architecture rule:** feature modules never import each other. They publish `Activity` values to `NotchStateStore`, and the shell renders them. See [docs/BUILD_PLAN.md §2](./docs/BUILD_PLAN.md) for the module map.

## Documentation

| Document | About |
|---|---|
| [docs/PRD.md](./docs/PRD.md) | Product requirements: goals, scope, phases |
| [docs/FEATURES.md](./docs/FEATURES.md) | Every feature with its acceptance criteria |
| [docs/AGENTS.md](./docs/AGENTS.md) | How agents connect: hooks, protocol, approvals, safety rules |
| [docs/LIVE_ACTIVITIES.md](./docs/LIVE_ACTIVITIES.md) | System live activities |
| [docs/MUSIC.md](./docs/MUSIC.md) | Now Playing, lyrics and Up Next |
| [docs/SETTINGS.md](./docs/SETTINGS.md) | Every setting, theme and interaction |
| [docs/BUILD_PLAN.md](./docs/BUILD_PLAN.md) | Roadmap and build log |

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](./CONTRIBUTING.md) before opening a pull request, and please follow the [Code of Conduct](./CODE_OF_CONDUCT.md).

Found a security problem, especially anything that could approve an agent's request without the user? Please **don't** open a public issue. See [SECURITY.md](./SECURITY.md).

## License

PulseNotch is released under the [MIT License](./LICENSE).

Third-party logos and marks shown in the app belong to their owners and are used only to identify the app or agent they stand for. See [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md).
