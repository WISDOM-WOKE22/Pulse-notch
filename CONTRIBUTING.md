# Contributing to PulseNotch

Thanks for helping. This guide covers how to set up, the rules the code follows and how to send a change.

## Before you start

- **Bugs:** open an issue with the *Bug report* template. Include your macOS version, your Mac model (notch or not) and steps to reproduce.
- **Features:** open an issue with the *Feature request* template first, so we can agree on the idea before you write code. Check [docs/FEATURES.md](./docs/FEATURES.md) and the [roadmap](./docs/BUILD_PLAN.md): it may already be planned.
- **Security problems:** don't open a public issue. Follow [SECURITY.md](./SECURITY.md).

## Setting up

```sh
brew install xcodegen
make signing # once: keeps macOS permissions across rebuilds (see README)
make test    # Mac app package tests
make run     # build and launch the Mac app
```

The website is a separate repository: [Pulse-notch-site](https://github.com/WISDOM-WOKE22/Pulse-notch-site).

You need macOS 15 or later and Xcode 16 or later. See the [README](./README.md#getting-started) for the full list of `make` targets and the debug helpers (`pulsenotch://demo/...`, the Design Gallery).

`macos/PulseNotch.xcodeproj` is generated. Change `macos/project.yml`, then run `make project`. Never commit the `.xcodeproj`.

## How the code is organised

- `macos/` is the Mac app. `macos/App/` is the thin app target: it wires modules together and owns the menu bar.
- `macos/Packages/PulseNotchKit/` holds every module as its own target (`PNCore`, `PNShell`, `PNAgents`, …) plus the CLI tools.
- **Feature modules never import each other.** They publish `Activity` values to `NotchStateStore` (in `PNCore`), and the shell renders them. A new feature is a new module or a change inside one module, plus wiring in `App/`.
- Specs live in [`docs/`](./docs). When a change alters behaviour described there, update the doc in the same pull request.

## Rules that never change

These protect users. Pull requests that break them won't be merged.

1. **Nothing ever auto-approves** an agent's permission request.
2. **No URL scheme, API, MCP tool, App Intent or script can approve.** A decision only travels back over the hook connection that asked for it.
3. A missing, late or failed answer **falls back to the agent's own prompt**, never to "allow".
4. **Data stays on the Mac.** Anything that leaves it is opt-in and off by default.
5. PulseNotch only edits the config entries it owns, shows a diff first and keeps a backup.
6. Third-party logos only identify their app or agent: never recolour, reshape or animate them. Unknown sources get a neutral icon.
7. Don't ship switches that do nothing: unbuilt features stay hidden or are marked "Coming soon".
8. **No permission prompt on launch.** Reading a permission's state must never prompt. Prompts come only from the one-time set-up window or from the user turning a feature on.

## Code style

- Swift 6 with strict concurrency. SwiftUI plus AppKit where needed.
- Format with the repo's `.swift-format` config: `make lint` (or `xcrun swift-format lint --recursive macos/App macos/Packages`).
- Prefer small, pure, testable types (see `CalendarLogic`, `ActivityArbiter`) with a thin service or view on top.
- Keep comments about *why*, not *what*.

## Tests

- Every model, parser, adapter and arbiter rule gets unit tests (swift-testing) in the matching `macos/Packages/PulseNotchKit/Tests/<Module>Tests` target.
- Agent adapters are tested against recorded payloads in `macos/Packages/PulseNotchKit/Tests/PNAgentsTests/Fixtures/<agent>/<version>/`. When you add support for a new agent version, add its fixtures. Remove personal paths, tokens and prompts from recorded payloads before committing them.
- UI changes: test that clicks and keys work, not just that the screen looks right. Add before and after screenshots to the pull request (launch with `-PNAllowCapture YES`).

`make test` must pass before you open a pull request. CI runs it, and builds the app.

## Sending a pull request

1. Fork the repo and create a branch from `main` (`fix-volume-hud`, `feat-gemini-adapter`).
2. Keep each pull request to one change. Separate refactors from behaviour changes.
3. Write commit messages in the imperative: `Add Gemini CLI adapter`, `Fix peek timing during Focus`.
4. Add a line under **Unreleased** in [CHANGELOG.md](./CHANGELOG.md) for anything a user would notice.
5. Fill in the pull-request template.

By contributing, you agree that your contributions are licensed under the [MIT License](./LICENSE).
