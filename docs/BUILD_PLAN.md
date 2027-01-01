# PulseNotch — Build Plan & Tracker

| | |
|---|---|
| **Started** | 31 Dec 2026 |
| **Source of truth** | [PRD.md](./PRD.md) · [FEATURES.md](./FEATURES.md) · [AGENTS.md](./AGENTS.md) · [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) · [MUSIC.md](./MUSIC.md) · [SETTINGS.md](./SETTINGS.md) · Figma (*Island v3*, *Screens*, *Live Activities*, *Music*, *Settings*) |
| **How to use** | Work one session at a time, top to bottom. Tick tasks as they land, set the session status, and add a line to the [Session log](#session-log). A session is one focused sitting that ends with something that builds and runs. |

**Status key:** ⬜ not started · 🟨 in progress · ✅ done · ⏸ blocked · ⏭ skipped / moved

---

## 0. Progress at a glance

| Milestone | What you get at the end | Sessions | Status |
|---|---|---|---|
| **M0 Foundations** | Project, modules, design tokens, risky APIs proven | S01–S06 | 🟨 S01, S03, S04 done; S02, S05, S06 partly |
| **M1 Shell & System** (PRD Phase 1) | A real island in the notch: hover, open, peeks, battery, volume/brightness HUDs, gestures, quick menu | S07–S16 | 🟨 S09, S10, S14 done; the rest built, with live checks left |
| **M2 Agents** (PRD Phase 2) | Claude Code, Codex, Cursor and Copilot live in the notch; Approve/Deny; commands; MCP | S17–S32 | 🟨 |
| **M3 Live Activities & Music** (PRD Phase 3) | AirPods/Bluetooth/AirPlay/AirDrop peeks, Now Playing, lyrics, Up Next, usage rings, CI | S33–S44 | 🟨 |
| **M4 Settings, Calendar & Ship** (PRD Phase 4) | Full Settings window, onboarding, calendar, signed and notarized DMG with auto-update, private beta | S45–S54 | ⬜ |
| **M5 Post-1.0** | Stats, Shortcuts, Away Mode, sounds, haptics, privacy auto-hide, more agents | S55–S62 | ⬜ |

---

## 1. Ground rules

- **Platform:** macOS 15 Sequoia or later, Apple silicon and Intel. Swift 6 (strict concurrency), SwiftUI + AppKit. Menu-bar agent (`LSUIElement`), no Dock icon.
- **Distribution:** outside the Mac App Store (Developer ID, notarized DMG, Homebrew Cask, Sparkle 2). This is why private-ish APIs (DisplayServices, the MediaRemote adapter) are allowed. Each one sits behind a protocol with a fallback.
- **Project:** an XcodeGen `project.yml`, so the project file is generated and easy to diff. Code lives in local Swift packages, one per module (§2). The app target stays thin.
- **Every session ends green:** the app builds, unit tests pass, and the new behaviour is shown running (screenshot or short screen recording in the log).
- **Tests:**
  - Unit tests for models, arbiter, adapters and parsers.
  - Fixture payloads for every agent event.
  - A UI demo harness (`DemoScenarios`) that drives fake activities, so each screen in Figma can be checked against the build.
- **Performance budget, checked from M1 on:** idle < 1 % CPU and < 60 MB; agent hook → visible status ≤ 250 ms p95; volume key → HUD < 50 ms.
- **Safety rules that never change:**
  - Nothing ever auto-approves.
  - No API path can approve.
  - Timeouts fall back to the terminal prompt.
  - Data stays on the Mac.
  - Off-Mac features are opt-in.
- **Git:** `main` is always shippable. One branch and PR per session (`s07-island-shell`). Commit messages reference the session (`S07: …`).

---

## 2. Module map

```text
PulseNotch/
├─ project.yml                      XcodeGen
├─ App/                             PulseNotch.app target (thin: wiring, AppDelegate, menu bar)
├─ Packages/
│  ├─ PNDesign        tokens, colours, type, springs, icons (Hugeicons PDFs), logos, shared controls
│  ├─ PNCore          Activity model, ActivityArbiter, NotchStateStore, Service protocol, SettingsStore, Logger
│  ├─ PNShell         NSPanel, notch geometry, hit-testing, hover/gestures, island views (compact, peek, expanded), module tabs
│  ├─ PNSystem        Battery (IOKit), Volume (CoreAudio), Brightness (DisplayServices), media-key tap, HUDs
│  ├─ PNDevices       Bluetooth/AirPods, AirPlay, AirDrop, Focus, Shazam result, device art + animations
│  ├─ PNMedia         NowPlayingReader (mediaremote-adapter), Apple Music / Spotify / YT Music sources, SourceMerger, Up Next, Lyrics
│  ├─ PNAgents        socket server, protocol, adapters (claude/codex/cursor/copilot/gemini), session store, Step Builder, Approval Broker, Jump to Window, usage
│  ├─ PNCommands      Command Watcher, CI watcher (gh), integration installers
│  ├─ PNCalendar      EventKit, next meeting, Join links
│  ├─ PNSettings      Settings window (S01–S17), onboarding, permissions center
│  └─ PNTestSupport   fixtures, fake services, DemoScenarios
├─ Tools/
│  ├─ pulsenotch-hook   CLI used by agent hooks (fire-and-forget + hold)
│  ├─ pn                pn run / pn push / pn simulate
│  └─ pulsenotch-mcp    stdio MCP server → socket
└─ Vendor/mediaremote-adapter     bundled helper (pinned version)
```

**Dependency direction:**
- PNDesign ← PNCore ← every feature module.
- Feature modules never import each other. They talk only through `Activity` values and `SettingsStore`.
- PNShell renders. Feature modules only publish.

---

## M0 — Foundations

### S01 · Project skeleton ✅
**Module:** App, all packages (empty) · **Specs:** PRD §8.1, §8.7 · **Depends:** —
- [x] `git init`, `.gitignore`, README with build steps
- [x] XcodeGen `project.yml`: app target (LSUIElement, bundle id `app.pulsenotch`, macOS 15), test targets
- [x] Empty local packages from §2 with one smoke test each
- [x] Menu bar icon with Quit, so the app launches and stays running
- [x] `make build`, `make test`, `make run` scripts; swift-format config (`make lint`)
- [x] Logging via `os.Logger` with one subsystem and a category per module

**Done when:** `make run` shows a menu bar icon and `make test` passes.

### S02 · Design tokens & primitives (PNDesign) 🟨
**Specs:** FEATURES "Global Design Tokens", Figma *Foundations* / *Island v3* / *Settings Kit* · **Depends:** S01
- [x] Colour tokens: primary/secondary/tertiary text, status colours (run/needs/done/err), glass, hairline, accent (follows system)
- [x] Type scale mapped to SF Pro (the Figma file uses Inter as a stand-in)
- [x] Spring presets: `snappy`, `bouncy`, `calm`, plus a Reduce Motion fallback (150 ms cross-fade)
- [x] Agent logos (7) and music-app logos (8) as vector SVG imagesets (preserves-vector), from the Figma *Agent Logos* / music pages
- [ ] Hugeicons glyphs as assets → left: the app uses SF Symbols for UI glyphs (native weight/scale matching, Reduce Motion symbol effects). Swapping needs a glyph-by-glyph list from Figma first
- [x] Controls: Pill Button, Icon Button, Badge, Keycap, Progress Bar, Status Indicator
- [x] SwiftUI previews gallery for every token and control

**Done when:** the preview gallery matches the Figma components side by side.

> **Left:** the Hugeicons glyphs and agent/music logos are not exported yet; controls use SF Symbols until then. The gallery has not been compared with Figma side by side yet.

### S03 · Core model & arbiter (PNCore) ✅
**Specs:** PRD §6.1, §8.6, FEATURES F2 · **Depends:** S01
- [x] `Activity` (id, category, priority, state, compact/peek/expanded payloads, timestamps)
- [x] `ActivityArbiter`: priority order, oldest-waiting wins, coalescing, peek durations, dots for losers
- [x] `NotchStateStore` (`@Observable`): active set, owner, display state (closed / peek / open)
- [x] `Service` protocol: start/stop tied to module enabled, restart with backoff, crash isolation
- [x] Unit tests for every arbitration rule in PRD §6.1

**Done when:** arbiter tests cover all rules, and a fake service can push activities.

### S04 · Settings store (PNCore) ✅
**Specs:** SETTINGS.md §3, §5 · **Depends:** S03
- [x] Typed keys with defaults (one source of truth for all of SETTINGS.md §3)
- [x] `UserDefaults` suite `app.pulsenotch`; Keychain wrapper for secrets
- [x] Change stream so services react instantly (no Save)
- [x] Schema version and migrations; JSON export/import with diff (no secrets)
- [x] Deep-link parser `pulsenotch://settings/<page>#<row>`

**Done when:** tests prove defaults, migration and an export round trip.

### S05 · Spike pack A: window & geometry 🟨
**Specs:** PRD §8.2–8.3, F1, F24 · **Depends:** S01
- [x] Borderless non-activating `NSPanel` above the menu bar on all Spaces and full-screen apps
- [x] Click-through outside the shape (`ignoresMouseEvents` toggled by hit-testing). Unit-tested; clicking menu bar items by hand is in the S08 test matrix
- [x] Notch rect from `safeAreaInsets` / auxiliary areas; pill fallback on external displays
- [ ] Camera-island geometry check on real hardware (F24): **needs a camera-island Mac**; this one has a regular notch
- [x] Verify `sharingType = .none` on macOS 15/26 for F20

**Done when:** a black shape sits exactly on the notch and never steals focus or clicks. Findings go in the log.

### S06 · Spike pack B: risky integrations 🟨
**Specs:** MUSIC.md §3, AGENTS.md §20 Q1, PRD §8.4 · **Depends:** S01
- [x] mediaremote-adapter: the app's own helper (App/Helpers/NowPlaying) streams Now Playing on this macOS; Apple Music with artwork, ~0 % CPU, ~18 MB (checked 1 Jan 2027; Spotify and a browser still to try)
- [x] DisplayServices brightness get/set on the built-in display
- [x] Media-key `CGEventTap` with Accessibility: tap creation works. Suppressing the system HUD is proven in S12
- [ ] Claude Code `PermissionRequest`: does empty output show the normal dialog at once, and can the terminal prompt be used while the hook holds? This decides the Decide-mode default timeout.
- [ ] IOBluetooth connect/disconnect notifications plus AirPods battery fields (blocked on the permission prompt; main-thread deadlock found and fixed)

**Done when:** each item is marked works / works-with-limits / doesn't work in the log, and plans are adjusted.

> **Left:** (1) vendor mediaremote-adapter and stream Now Playing through it (third-party download; needs your OK, D9); (2) the Claude Code `PermissionRequest` hold test needs an interactive Claude session (moved into S20 week 1); (3) rerun Bluetooth from the signed app after answering the permission prompt.

---

## M1 — Shell & System

### S07 · Island shell & states 🟨
**Module:** PNShell · **Specs:** F1, F30, Figma *Island v3* · **Depends:** S02, S03, S05
- [x] Island shape view (bottom-rounded, black) driven by `NotchStateStore`: closed, compact wings, peek, open
- [x] Morph animations between states with the spring presets · [ ] 60/120 fps check (Instruments)
- [x] Multi-display handling (one island per display, rebuilt on screen changes) · [ ] tested on a second display; 250 ms not measured
- [x] Hide in full screen (setting; detector unit-tested) · [ ] tried with a real full-screen app

*Left:* fps check, second display / non-notch display, live full-screen check.

**Done when:** the demo harness cycles all states smoothly on notch and non-notch displays.

### S08 · Hover, open & close 🟨
**Specs:** F1, F23, SETTINGS S03 · **Depends:** S07
- [x] Hover and close delays from settings; open by hover or click. Hover uses the global mouse-moved monitor plus a `HoverSensor` window over the notch, with a 30 Hz pointer poll only while the island isn't idle
- [x] Hover pre-pulse (F23)
- [x] Focus safety, hover part: `pn-diagnose focus` warps the pointer over the notch; the island opens and closes and the frontmost app never changes · [ ] click part: posting clicks needs Accessibility for the terminal running the check

*Found:* synthetic `CGEvent` mouse moves are silently dropped without Accessibility, so an earlier focus "pass" had not moved the pointer at all; the check now uses `CGWarpMouseCursorPosition`. NotchNook Pro on this Mac also opens on the same hover (both apps work; noted for users running two notch apps).

**Done when:** the focus and click-through test matrix passes.

### S09 · Expanded island & module tabs ✅
**Specs:** F30, Figma *Island v3* / *Screens* · **Depends:** S08
- [x] Glass expanded surface, Tab Bar (Home, Agents, Commands, Media, Calendar), Module Header
- [x] Module host: each feature module provides a tab view; empty states (`App/Sources/Modules.swift`)
- [x] Home tile summary row ("1 needs you · 2 running"), counting agents and commands only

*Deferred:* ⌃⌥1–5 tab hotkeys → S27 (Keyboard Mode).

**Done when:** tabs switch with placeholder content that matches the Figma frames.

### S10 · Peeks & dots ✅
**Specs:** F2, LIVE_ACTIVITIES.md §2–3 · **Depends:** S09
- [x] Generic peek layout (leading art, title, subtitle, trailing control) and timing (`StandardBanner`, `RendererRegistry`)
- [x] Indicator dots for queued or lower-priority activities; dismissed peeks stay as dots
- [x] Coalescing ("3 agents finished", `peekGroupCount`); expand a peek on hover (setting)

**Done when:** DemoScenarios shows peeks competing correctly by priority.

### S11 · Battery & charging (F5) 🟨
**Module:** PNSystem · **Specs:** F5, LIVE_ACTIVITIES L07–L10 · **Depends:** S10
- [x] IOKit power source with run-loop notifications (no polling)
- [x] Charging / unplugged / full / low 20 % / critical 10 % peeks; red edge glow at critical (seen via demo URLs)
- [x] Thresholds from settings; alerts fire only when the level *crosses* a threshold on battery (unit-tested)

*Left:* a real plug/unplug pass (demo only so far). The battery "Always show" visibility option isn't implemented yet.

**Done when:** plugging and unplugging produces the L07–L10 designs.

### S12 · Volume HUD (F4) 🟨
**Specs:** F4, PRD §8.4 · **Depends:** S10, S06
- [x] CoreAudio default-output volume and mute listeners; output device name
- [x] Media-key tap suppresses the system HUD (with Accessibility) and sets volume itself; ⌥⇧ gives fine steps · [ ] live check: needs the app to be granted Accessibility
- [x] HUD styles: Bar, Ring, Number

*Left:* real volume keys with suppression on, and the < 50 ms measurement.

**Done when:** volume keys show the island HUD in < 50 ms with no macOS square.

### S13 · Brightness & keyboard backlight HUD (F4) 🟨
**Depends:** S12
- [x] DisplayServices brightness on the built-in display; 1 Hz poll only while the HUD module is on; brightness keys handled by the tap
- [x] Keyboard backlight via CoreBrightness `KeyboardBrightnessClient` (dlopen; verified on this Mac: built-in keyboard id, read 0.24, write of the same value OK). HUD on changes ≥ 1/16 (Control Center slider, auto step), never while idle-dimmed/suppressed; illumination keys (21/22) handled only when the API works · [ ] live key press on a keyboard that has backlight keys

**Done when:** brightness keys show the HUD.

### S14 · Gestures (F23) ✅
**Depends:** S08
- [x] Two-finger swipe down opens, swipe up closes (or dismisses a peek); sideways switches tabs when open, otherwise sends `gesture.next/previous` to the peek owner (M3 hook)
- [x] Only scroll events delivered to the island's own views; no global scroll monitor; momentum never fires (unit-tested)

**Done when:** the gesture test cases pass and nothing fires outside the island.

### S15 · Quick menu & category toggles (F29) 🟨
**Specs:** F29, SETTINGS S17 · **Depends:** S09, S04
- [x] Right-click / two-finger click menu: Pause (15 min / 1 h / until tomorrow, permission requests still show), Presenting, Keyboard Mode, category toggles, Settings… (disabled until S45), Quit · [ ] display choice (in Settings, M4)
- [x] Toggles write the same `SettingsStore` keys as Settings › Activities

*Left:* the live "Music off hides music everywhere" check.

**Done when:** turning Music off in the menu hides music everywhere instantly.

### S16 · M1 hardening 🟨
- [x] Idle cost with `top`: 0.0 % CPU, 23 MB · [ ] Instruments profile
- [x] Reduce Motion (Minimal motion + brightness pre-pulse) and Increase Contrast (stroke) · [ ] VoiceOver pass (labels exist on controls; not walked with VoiceOver)
- [x] Menu bar menu: Open Notch, Settings…, Quit (cut down on 1 Jan 2027; demos stay on `pulsenotch://demo/…`)
- [ ] Tag `v0.1-shell`: needs a first commit

**Done when:** the M1 exit criteria in PRD §9 are met.

### S16b · Split Island: two live activities at once 🟨
**Specs:** Figma *Live Activities › Split Island* (S01–S06, motion strip, rules card) · **Depends:** S03, S08
- [x] Arbiter `companion`: the next ongoing activity goes to a bubble right of the island (music first); persistent music steps aside for any other ongoing activity; announcements never go to the bubble; same agent session never pairs with itself; no bubble while paused; companion is not also a dot (8 tests)
- [x] Bubble view: own island surface + shoulders, 6 pt gap, square body, one glyph (album art / agent logo in status ring / leading wing fallback); split-off spring (0.35 s, 0.8) via a stretch-and-slide transition, cross-fade with Reduce Motion; hides for banner peeks, the open island, Presenting and full screen
- [x] Click opens the bubble's own module; the bubble takes clicks but doesn't hover-open the island; the panel is wide enough (geometry test)
- [x] Charging is now compact wings for 5 s (bolt battery · %), so music can stay in the bubble (S02); a second running agent session is published for the bubble (S06); Claude Code uses its own mark (`logo-claude-code`, from Figma *Logo/Claude Code*)
- [x] Settings keys `activities.companionBubble` / `activities.preferMusicInBubble` (on), toggles in the quick menu; `pulsenotch://demo/split` and `demo/split/two`
- [x] Rendered offscreen with the real renderers (S00, S01, S02, S04, S06 match Figma)
- [ ] Live check in the running app · [ ] hover tooltip on the bubble · [ ] compact amber form for a pending permission (S05 currently: banner, bubble tucked away)

---

## M2 — Agents

> **Built 31 Dec 2026.** Checked live with a real Claude Code 2.1 session (headless `claude -p` with a temporary `--settings` file; the user's `~/.claude/settings.json` was never touched): steps, model, elapsed time and the last message appear live. Codex, Copilot, Cursor and Gemini aren't installed on this Mac, so their adapters are tested against payloads **built from the docs**, not recordings. 98 package tests pass.

### S17 · Socket server & protocol 🟨
**Module:** PNAgents · **Specs:** AGENTS.md §2.3, §15, PRD §8.5 · **Depends:** S03
- [x] Unix socket at `~/Library/Application Support/PulseNotch/pulse.sock` (0600 in a 0700 folder, `getpeereid` UID check; a second instance is refused, a stale socket is replaced)
- [x] NDJSON v1; 64 KB line cap; 200 lines per connection; global token bucket (500/s, burst 1000); held connections; 128-bit request ids; replies only on the originating connection
- [x] Optional HTTP API on 127.0.0.1:47623 (Agents menu, off by default): bearer token in a 0600 file, `POST /v1/events` (custom vocabulary only) and `GET /v1/health`; rejects any `Origin` header and non-loopback `Host` (DNS rebinding); no hold, no decision, vendor names prefixed `http-`; 64 KB body, no chunked, 5 s timeout. Tested with a live loopback request

**Done when:** a test client can send events and get replies on held connections. ✅ (SocketTests, real socket)

### S18 · `pulsenotch-hook` CLI ✅
**Specs:** AGENTS.md §2.1, §14 · **Depends:** S17
- [x] Reads stdin or a JSON last argument (Codex `notify`); enrichment: agent PID (first non-shell ancestor), TTY, terminal env, tmux, VS Code, bundle id, git branch read from `.git/HEAD` (worktrees too); payload capped at 64 KB while staying valid JSON
- [x] Fire-and-forget: 0.2 s watchdog, never prints; exits at once when the socket is missing
- [x] Hold only for approval events of agents in Decide mode; prints the agent's own decision format, or nothing
- [x] `pulsenotch-hook doctor [agent]` (socket, round trip, timeouts, mode)

**Done when:** a crash, missing app or timeout can never produce an allow. ✅ SafetyTests (300-seed fuzz) + SocketTests (timeout, app quits, client gone). Live: unanswered Decide request → `none` after 15.4 s.

### S19 · Normalized events, session store & state machine ✅
- [x] `NormalizedEvent`, `Step`, `AgentSession`; §5.3 state machine with its rules (permission beats question, `stepFailed` alone doesn't fail, idle_prompt after Stop keeps done, terminal-answered permissions resolve themselves)
- [x] Dedupe (id or ±50 ms), out-of-order steps, PID watcher (`DispatchSource` process exit), idle 10 min / stale 30 min timers, "Read N files" collapse
- [x] Sub-agents as children; their permission requests show on the parent with "via"

### S20 · Claude Code adapter ✅
- [x] All §4.2 events; **real** fixture corpus (`Fixtures/claude-code/2.1/`, sanitized)
- [x] `PermissionRequest` encoder (allow / deny with message / no output)
- [x] Installer for `~/.claude/settings.json`, `~/.codex/hooks.json`, `~/.copilot/hooks/pulsenotch.json`: diff preview, timestamped backup, byte-identical uninstall when untouched, surgical removal otherwise (Agents menu → *agent* → Install Hooks…)

**Finding (AGENTS.md §20 Q1, partly):** in headless `claude -p`, `PermissionRequest` fires between PreToolUse and PostToolUse; when the hook prints nothing the run stops with no `Stop` event. Interactive behaviour while our hook holds is **still unverified**.

### S21 · Agents UI: compact, peeks & Progress view 🟨
- [x] Agent Tile with status ring; compact running peek with elapsed time; done (5 s) and failed (8 s → red dot) peeks; question / permission banners
- [x] Step Builder titles and secret masking; a chained command never gets a friendly verb (found live: `rm -rf build && git push` was titled "Push")
- [x] Progress view: switcher, header (model, branch, plan), checklist (tasks or last 5 steps), step rows with elapsed time after 8 s, message card
- [x] Vendor logos exported from the Figma *Agent Logos* page as vector SVG imagesets (Claude, Codex, Cursor, Copilot, Gemini CLI, OpenCode, Amp); Sparkle only for custom agents; status badges on the tile (hand, ?, ✓, ⚠, spinner)
- [x] Rebuilt against Figma 01–03, 04, 10, 14–26: Progress/Usage header, switcher pills, "Agent • project" title, state cards (permission, running, plan + sub-agents, question with numbered options, failed, finished + reply), Usage rings, All sessions with inline Deny/Allow, banner peeks for permission / question / done / grouped done / failed, Commands cards. Question options and replies copy the text and open the terminal (no rung 2–4 yet)
- [x] Activity-line throttle (4/s) and 150 ms cross-fade (`ActivityLine`); store → island sync coalesced to 250 ms unless urgency changes

### S22 · Approvals (F9) 🟨
- [x] Approval Broker: queue, timeouts, Observe / Decide / Off per agent (Agents menu; `agent-modes.json`, 15–300 s)
- [x] Permission peek and card; 400 ms arming (mouse and keys); risk classifier; second Allow for destructive commands; deny with reason; Terminal button
- [x] Safety property tests
- [ ] Live Allow/Deny **click** round trip with Claude Code → left for you: it needs a person to click (no API, URL or script path can approve, by design). Verified live: the held request shows the red card, and timing out falls back

### S23 · Jump to Window 🟨
- [x] tmux, iTerm2 (session id), Terminal.app (TTY), VS Code / Cursor / Windsurf (open `cwd`), ancestor-app PID walk
- [ ] Live check in each terminal and the Automation explanation sheet → left

### S24 · Codex adapter 🟨
- [x] `~/.codex/hooks.json` installer (SessionEnd/Interrupt timeouts 1 s), event map, encoder, doc-built fixtures
- [ ] Live test → left (Codex not installed). Note: Codex asks the user to trust non-managed hooks once via `/hooks`

### S25 · Cursor & Copilot CLI adapters 🟨
- [x] Copilot CLI: separate `~/.copilot/hooks/pulsenotch.json` (its docs say Claude-style hooks are read only from a project's `.claude/settings.json`, so no double events from the user file → Q5 answered: separate), `{behavior,message}` encoder
- [x] Cursor: observe-only adapter, Decide disabled, no installer
- [ ] Cursor hook docs still unconfirmed (Q2) → blocked; live Copilot test → left (not installed)

### S26 · Smart Alerting & Next-Waiting hotkey (F11, F12) 🟨
- [x] Frontmost-app suppression, escalation at 2 min (re-peeks once), batching via arbiter grouping (done and failed never merge)
- [x] ⌃⌥Space cycles waiting sessions (Carbon hotkey)
- [x] Focus awareness: `SmartAlerting.isFocusOn` reads the Focus service (INFocusStatusCenter, L19); haptic on escalation (`NSHapticFeedbackManager`, follows Settings › Haptics, off by default) · [ ] live Focus check (needs Focus authorization in the signed app)

### S27 · Keyboard Mode (F27) 🟨
- [x] ⌃⌥⇧Space or the menus make the panel key; Esc, ←/→, 1–5 tabs; Agents: ↑/↓ queue, ⌘↩ Allow (arming + second press when destructive), ⌘⌫ Deny, ⌃1–9 focus; keycaps on buttons; text fields keep their keys
- [x] Return focus to the previous app on exit (only when the island still had the keys, so clicking another app isn't undone) · [ ] live keyboard pass → left (no Accessibility for synthetic keys here)

### S28 · Reply to agent (F26) 🟨
- [x] Rung 1: deny with feedback (typed reason → agent's deny message)
- [x] Quick replies (numbered options, max 3), one reply path `AgentsService.reply`
- [x] Rung 4 behind *Agents › Type Replies into the Terminal* (off by default): tmux `send-keys -l`, iTerm2 `write text`, Terminal `do script` by TTY; one line, control characters stripped, ids validated; never while that terminal is frontmost (copies instead)
- [x] "Sent" only after a new turn/step within 10 s, else "Couldn't confirm — open terminal"; reply text never stored
- [ ] Rungs 2–3 (elicitation answers, Claude channels / Codex steer) → post-1.0 per AGENTS.md §18 · [ ] live rung 4 in each terminal (tmux isn't installed here; Automation prompt)

### S29 · Many sessions & groups (F28) ✅
- [x] Needs you / Running / Completed, switcher, `api · 2` suffixes, ⌃1–9, Archive all, cap 20; Home tile "1 needs you · 2 running · 3 done"

### S30 · Command Watcher & `pn` (F14) 🟨
- [x] `pn run` (posix_spawn with the terminal's own stdio, ~16 ms total for `pn run true`), `pn push`, Commands tab, done/failed peeks for commands ≥ 10 s
- [x] `pn run --progress`: PTY for stdout/stderr (bars still draw), output copied unchanged, progress (`42%`, `[3/10]`, `120/240 crates`, `Building 12/40`) sent ≤ 4×/s; conservative parser (dates, bare ratios, >100% ignored). Live: exit code kept, child sees a TTY
- [x] `pn shell-init zsh|bash`: commands ≥ 3 s report start/end (interactive tools, editors, ssh and agents skipped; Ctrl-C isn't a failure; quick shell failures don't peek). Snippets pass `zsh -n` / `bash -n` · [ ] live in your shell (you add the `eval` line)

### S31 · MCP server & local API for custom agents (F15, F3.4) 🟨
- [x] `pulsenotch-mcp` stdio tools `pulsenotch_status`, `pulsenotch_step`, `pulsenotch_ask`; no approve capability; client names can't pose as known vendors
- [x] *Agents › Connect Other Agents (MCP) & Shell…*: exact commands for Claude Code / Codex / Gemini CLI, a JSON block for other clients, and the shell line; Copy All; PulseNotch writes no agent config itself

### S32 · M2 hardening 🟨
- [x] `pn simulate` with 11 scenarios (running, permission, risky, answer-in-terminal, crash-mid-approval, question, three-agents, subagents, plan, failed, done)
- [x] Load: 1 000 events in 20 s (50/s, 10 sessions), all ingested; CPU 4–10 % by `ps`. **Above** the < 1 % target and measured with `ps`, not Instruments → profile in M3
- [x] Helpers (`pulsenotch-hook`, `pn`, `pulsenotch-mcp`) are built and ad-hoc signed into `Contents/Helpers`; installing hooks links `~/.local/bin/pulsenotch-hook` to the bundled binary
- [ ] Tag `v0.2-agents` → waiting on the first commit (your OK)

---

## M3 — Live Activities & Music

### S33 · Device art & animation kit 🟨
**Module:** PNDevices · **Specs:** LIVE_ACTIVITIES.md §3, Figma *Device Art*, Motion L01 · **Depends:** S10
- [x] Layered AirPods case (lid, body, buds) and headphones as vector assets; SwiftUI `AirPodsCaseRig` (hidden/closed/open/lifted, float, shake, LED pulse), `HeadphonesArt`, `BatteryRing`, `GenericDeviceTile`
- [x] `ConnectTimeline` follows the §4.1 timing table; Reduce Motion jumps to the end state
- [ ] Frame-by-frame comparison with the Motion L01 video export (only the end state was compared: matches L01)

### S34 · AirPods & Bluetooth devices (F25) 🟨
- [x] Classifier (name → Apple product id → class of device), `system_profiler` + IORegistry battery readers, IOBluetooth on its own thread
- [x] Connect / disconnect / low battery / compact wing; bursts coalesced in 1.5 s; launch window; hide device; Peek/Silent/Off
- [x] Renderers L01, L01c, L03, L04, L05, L06 (demo data matches Figma)
- [ ] **Not verified on hardware:** no AirPods or Magic accessory reported a battery during the build. Battery wording and charging flags are unconfirmed
- Services that need TCC (Bluetooth, Downloads, Focus) start only when `live.deviceAccess` is on, so launch raises no prompts. Onboarding (M4) turns it on
- [x] **Non-Apple devices** (Figma *Generic Device Art* + L23–L27):
  - brand-neutral graphite art, each with its own connect motion: earbuds (pebble case, lid lifts, buds pop), headphones, speaker, keyboard, mouse, trackpad, controller, generic Bluetooth tile;
  - AirPods art is reserved for real AirPods;
  - wider name matching (oraimo, Galaxy Buds, Soundcore, Sony WF-/WH-, JBL, model codes);
  - "Battery not shared" chip instead of empty rings; low-battery title says "Left earbud" for non-Apple buds;
  - in-island consent (L27) the first time Bluetooth audio connects; demo URLs `demo/buds|buds-low|buds-nobattery|speaker|headset|mouse|trackpad|controller|gadget|devconsent`
- [x] Earbud case styles by name: round slide puck with light ring (oraimo SpaceBuds/SpacePods/FreePods 4), stem buds in a flip pill (default), bean buds in a pebble (Galaxy Buds2, Sony WF, QCY)
- [x] Third-party headset battery: one overall HFP level (`AT+IPHONEACCEV`, seen in bluetoothd's log for SpaceBuds 2). **Verified source:** `IOPSCopyPowerSourcesByType` (types 4/0, dlsym) lists the buds ("Part Identifier" Single, Current Capacity 100) while the IOBluetoothDevice keys read 0 and the public power-source list leaves accessories out. Order: power sources → device keys → bluetoothd log (3 min) → profiler; AirPods use the same per-part list (Left/Right/Case) before the log
- [x] Fixes: capture listener storm froze the main thread; peeks with buttons hover-expanded and opened on mouse-down, so their buttons couldn't be clicked
- [ ] Generic art and the battery ring not yet seen live in the island (your running copy can't be captured)

### S35 · AirPlay, AirDrop, Focus & system activities 🟨
- [x] AirPlay out (L15), capture dots (L21, indicator only), AirDrop received with Open/Show + drag (L17), Focus (L19), Low Power Mode
- [ ] AirDrop detection by quarantine `sharingd` agent is unconfirmed with a real transfer; Focus needs the Communication Notifications entitlement (likely unavailable ad-hoc signed)

### S36 · Now Playing base layer (F6) 🟨
- [x] `MediaHub`: Spotify/Music distributed notifications, AppleScript enrich + controls (only after Automation is allowed), owner picking, artwork LRU + colours, source detection
- [x] mediaremote-adapter reader written and tested on fixtures
- [x] Now Playing helper bundled (1 Jan 2027): our own `App/Helpers/NowPlaying` instead of the third-party download, so D9 is no longer needed. Covers, titles and controls for any app. Checked live with Dia
- [ ] Not yet checked with Apple Music and YouTube Music playing; CPU budget not profiled over a long session

### S37 · Player UI & controls ✅ (demo data)
- [x] Compact art + visualiser, track-change peek (L12/L13), player M02 (scrubbing, like, shuffle/repeat, volume, AirPlay picker), source chip with official logo, art glow, multi-app switcher
- Verified against M02 with the debug demo (original Figma covers); not yet with a live Apple Music / Spotify session

### S38 · Up Next 🟨
- [x] Spotify Web API (PKCE bring-your-own key, loopback, Keychain), Pear Desktop API, Apple Music "From playlist"; `QueueRouter`
- [x] Up Next view (M04/M05) and up-next peek (M06) verified with demo data
- [ ] Spotify and Pear tested only with stubbed HTTP; Pear endpoints are a best guess; Apple Music script not run against Music

### S39 · Lyrics ✅ (fixtures)
- [x] LRC/plain parser, title normalizer, LRCLIB provider (90/min bucket, UA), in-memory cache, `LyricsService` with nudge
- [x] Lyrics view with word fill + scroll (M03), compact lyric line (M01), consent card and states (M08); blocked for Spotify while the Spotify key is connected
- [ ] 100 ms sync target not measured against a real player

### S40 · Music sources settings & connections ✅
- [x] M07 view in the Media module (··· → Music sources): Automation connect/manage, Spotify key wizard, YouTube Music companion toggle, capability chips

### S41 · Usage & rate-limit meter (F13) 🟨
- [x] Statusline relay command (`pulsenotch-hook statusline --chain`) + installer plan with diff; Codex rollout parser/watcher; rings use latest usage per agent
- [x] Today's tokens, tokens per hour and estimated spend from Claude Code and Codex logs (incremental, deduplicated; totals match an independent count); Usage view for one and several agents, Home tile, hover strip with the song (Figma 27–32)
- [x] Claude limits: "Show limits…" in Agents › Usage and Settings › Agents (diff preview)
- [ ] Hover strip and limits in the running app with a real pointer; rings not yet compared with `/status`; Codex only tested with fixtures

### S42 · CI watcher (F16 part) ✅
- [x] `gh` polling only after a detected `git push` while a run is active; CI chip on the session

### S43 · Identify song (Shazam-style) 🟨
- [x] ShazamKit `SHManagedSession` with 12 s timeout; listening / found / not found peek (L14); ⌃⌥S
- [ ] Needs the ShazamKit App Service on the provisioned app id; not tried (would prompt for the microphone)

### S44 · M3 hardening ⬜
- [x] 249 package tests pass; app builds; capture indicator no longer steals the island; same-kind events beat persistent wings
- [ ] Media CPU/memory profiling with a real player; tag `v0.3-media` (needs the first commit)

## Session log

| Date | Session | Result | Notes / links |
|---|---|---|---|
| 31 Dec 2026 | S33–S44 | M3 built (hardware checks open) | Devices, AirPlay/AirDrop/Focus/capture, Now Playing hub, player/lyrics/Up Next/sources UI, Spotify BYOK + Pear + Apple queue, LRCLIB lyrics, Shazam, usage relay, CI chip; 249 tests pass; M01–M08 and L01/L04/L06/L15/L17 match Figma with demo data (`pulsenotch://demo/song|lyrics|upnext|consent|lyricline|sources|airpods|airpods-low|keyboard|airdrop|airplay`). Open: adapter (D9), real players, real AirPods, ShazamKit entitlement, CPU profile, tag |
| 31 Dec 2026 | S17–S32 | M2 built | Socket + hook + adapters (Claude real fixtures; Codex/Copilot from docs; Cursor observe-only) + session store + approvals + Agents UI + Commands + MCP + `pn simulate`; live real Claude Code session verified; Decide timeout falls back to `none`; 98 tests pass. Left: logos, live click round trip, Focus, rungs 2–4, HTTP API |
| 31 Dec 2026 | — | Plan created | Specs and Figma complete through Settings |
| 31 Dec 2026 | S07–S16 | M1 built | Real island: hover/click/swipe, peeks, dots, grouping, pause, tabs + Home, battery/volume/brightness services, quick menu; 56 tests pass; idle 0.0 % CPU / 23 MB. Live checks needing Accessibility or hardware are listed per session |
| 31 Dec 2026 | S01–S06 | M0 mostly done | Package with 12 modules + 4 tools; app builds and runs; 38 tests pass (arbiter: every pairwise preemption); trial-run findings in §2.1 |
| 31 Dec 2026 | S34 | Non-Apple devices | Generic graphite art + motion per device class, classifier hints, Battery-not-shared chip, Bluetooth consent peek; 251 tests pass; on-screen check pending |
| 31 Dec 2026 | S34 | Earbud styles + HFP battery | Round-slide / stem / pebble cases, one-level headset battery, clickable peek buttons, capture freeze fix |
| 31 Dec 2026 | S34 | Flaky-link smoothing | Earbuds rejoining every 10–30 s (bluetoothd log) replayed the whole connect/disconnect cycle; now 4 s disconnect debounce, quiet rejoin within 45 s keeping battery, rings fill once, no text jumps, HFP battery read first at 1.5 s |
| 31 Dec 2026 | S02 S13 S17 S21 S26–S28 S30 S31 S34 | Yellow sweep | Accessory battery from `IOPSCopyPowerSourcesByType` (the only source that has the SpaceBuds' level); keyboard backlight HUD; local HTTP API; activity-line throttle; escalation haptic; Keyboard Mode focus return; reply rung 4 + Sent confirmation; `pn run --progress` + shell integration; MCP setup sheet. 266 tests pass |
| 31 Dec 2026 | S16b | Split Island | Figma board (6 scenes, motion, rules) then built: arbiter companion, bubble view + motion, click-to-module, compact charging, second-agent bubble, Claude Code mark, settings + demo URL. 274 tests pass |
| 31 Dec 2026 | S16b | Hover opens what is live | Hover/click on the compact island or a peek opens that activity's own module (agent → Agents focused on that session in Progress view, music → Media); right wing → its activity; nothing live → usual landing module. 275 tests pass |
| 31 Dec 2026 | S10/S16b | Agent spinners | Compact agent wing: timer replaced by one comet spinner per provider (provider-coloured ring, session count inside, Claude Code ✻ for a single Claude session, still ring with Reduce Motion), max 2 + "+N"; left wing stacks provider logos; second-agent right-wing activity removed (grouped spinner covers it). 279 tests pass |
| 31 Dec 2026 | S11 | Any media | Figma Music › Any Media V01–V05 + rules, then built: `AudioOutputReader` (CoreAudio process objects, no permission) shows any app or browser making sound (≥2 s to show, 3 s silence = paused, 5 min = gone; helpers mapped to their app; calls/system sounds ignored); `PlayerTitleReader` reads the playing tab's title (Safari + Chromium browsers, known media sites only) or TV/VLC/QuickTime's item, only once the user taps "Show what's playing" (Automation); video sources (Netflix, Prime Video, Disney+, Apple TV, Twitch, Vimeo, Max, Hulu, QuickTime, IINA); 16:9 poster + ±10 s for video, wide compact thumbnail, app icon when there's no artwork, no lyrics for video, controls only when they work. 289 tests pass |
| 1 Jan 2027 | S45 | Settings window | PNSettings built to Figma S01–S16: 860 pt window, sidebar with the Figma Hugeicons category tiles, search (label, description, synonyms; results page, Return jumps and flashes the row), back/forward (⌘[ ⌘]), all 15 pages bound to SettingsStore (changes apply at once), drag-to-reorder priority with Needs you locked first, agent Off/Observe/Decide and hook set-up, API token copy/rotate, live permission status, shortcut recorder (global shortcuts now come from Settings; ⌃⌥K Keyboard Mode per spec), import with a diff preview, export, restore with confirmation, Auto/Light/Dark window. Opens from the quick menu (⌘,), `pulsenotch://settings/<page>#<row>` and reopening the app. Rows for features not built yet say "Coming soon" (Calendar, sounds, Away Mode, updates, stats…) instead of switches that do nothing. 305 tests pass |
| 1 Jan 2027 | S46 | Album art fix | Covers no longer get stuck on the app icon: the hub loaded the icon when the title arrived before the cover and never loaded again (Spotify's cover URL and Music's cover bytes both come a moment later, through AppleScript). Now each source is tried in turn (bytes → URL → Music AppleScript → optional online lookup → app icon), a new source loads again, undecodable bytes fall through, and an older load can't overwrite a newer one. Player ··· menu: Show Album Art… (asks for Automation; opens System Settings if it was denied); the icon is clickable too. New opt-in Settings › Music › Find missing covers online (iTunes Search, off by default). 306 tests pass |
| 1 Jan 2027 | S47 | Settings v2 | Settings rebuilt to match Figma › Settings v2: a 760 pt always-dark window with the island's pill tab bar (Home · Look · Activities · Agents · Controls · Privacy, ⌘1–⌘6) instead of the 15-page sidebar. Cards replace grouped rows; each activity has a main switch and opens to show its options; live island preview on Home and Look; Style and Motion picker cards; draggable "Who goes first" chips; agent rows with Off · Observe · Decide; a "Hover here to try" target; permission cards. ⌘F search pop-up (breadcrumbs, ↑↓/↩, opens and highlights the setting) and a "Saved · … · Undo" message after each change. Old deep links still work (each page maps to its tab and opens its card). Advanced options sit in Fine-tune, More gestures, More keys, Local API and Developer folds. 315 tests pass; app builds |
| 1 Jan 2027 | — | First commit | Commit 1cda71c with tags v0.1-shell, v0.2-agents, v0.3-media |
| 1 Jan 2027 | S48 | Calendar + wiring pass | **Calendar (F7)** built from Figma Screens 07: PNCalendar (EventKit, refresh on EKEventStoreChanged and at the next event boundary, no polling), Zoom/Meet/Teams/Webex link finder with zoommtg:// and msteams:// when the app is installed, meeting peek with Join (Peek before 1/2/5/10 min, default 2), skip all-day/declined events, quiet during calls, calendar chips to hide one; Calendar module (day header, event cards, month grid); it never asks for access by itself. **Settings** (Figma Settings v2 · 09): Calendar card, Sounds card, Peeks card, device Focus/full-screen/sound rows, scroll-for-volume, Esc closes, screen-share privacy row. **Now wired:** accent + roundness + Tinted style on the island, remind-after time, peek length, keep-finished time, sounds (sets, per-event, volume, device pop), device peeks quiet in Focus / over full screen, mouse-wheel volume, Esc (needs Accessibility), keep the island out of screen shares. Removed the camera-island switch (it did nothing). 327 tests pass; app builds |
| 1 Jan 2027 | S48b | Settings tabs fix | The tab bar and search button didn't respond: the 52 pt toolbar made that strip a window-drag area, and "move by background" also turned clicks on cards and the search dimmer into drags. Removed both; the title bar is now a top safe-area inset; traffic lights nudged level with the tabs. Checked with synthetic clicks on the real window: all six tabs, search open/close, card headers |
| 1 Jan 2027 | S48c | Split Island bubble restored | The second activity is back in its own bubble right of the island (it had been folded into the right wing, and Presenting mode hid it). The first activity keeps both wings (agent spinner, charging %). Hover or click opens the bubble's module; it shows in Presenting mode too (cover only, no text). Checked in the app with demo music + agent and charging; click test on a real window |
| 1 Jan 2027 | S02 | Island size: width and height | Look › Size has four cards (Minimal 470 pt, Compact 560, Standard 632, Large 720) and Width / Height sliders that switch to Custom. Content is scaled, not squeezed (`IslandDimensions`, `IslandLayout.sized`), banners follow the width, and the closed island keeps matching the notch. Changing the size opens the real island for 1.6 s. The player header drops the Mac name, then tab labels, instead of cutting words. Layout tests cover every slider position; `SizeCardTests` clicks the cards and sliders |
| 1 Jan 2027 | S11/S16b | Charging stays | Charging is now an ongoing activity until the Mac is unplugged (was 5 s): announced for 5 s, then steps aside for agents, commands and music; ring + bolt in the bubble; hover strip still works; new setting "Stay while charging" (on). 5 new tests. Not yet watched in the running app |
| 1 Jan 2027 | Repo | Public-repo layout | Specs moved from the root into `docs/` (with an index; PRD PDF renamed `docs/PRD.pdf`). Added MIT LICENSE ("PulseNotch contributors"), README rewrite, CONTRIBUTING, CODE_OF_CONDUCT (Contributor Covenant 2.1), SECURITY (private advisories), THIRD_PARTY_NOTICES (logo sources and trademarks), CHANGELOG, `.editorconfig`, `.github/` (CI: package tests + app build on macos-15, issue and PR templates, Dependabot for Actions). `.gitignore` now ignores `notch-web/` (its own repo) and more secrets. App builds; 353 tests pass |
| 1 Jan 2027 | Repo | Monorepo split | Mac app moved into `macos/` (App, Packages, project.yml, Makefile, build output); website merged into `web/` with its history (was the separate Pulse-notch-site repo, pnpm); root Makefile passes app commands through and adds `web-*`; CI runs Mac and web jobs per changed folder. Checked from a fresh clone: app builds, 353 tests pass, website lints and builds. Fixed a flaky Local HTTP API test (waited a fixed 200 ms for the listener; now retries until it is ready) and `make lint` (finds swift-format through xcrun) |
| 1 Jan 2027 | F8 | Permissions once | Permissions were asked again after every rebuild: local builds were ad-hoc signed, and macOS ties permissions to the signature, so each build looked like a new app. Also `applyHUDSuppression` prompted for Accessibility on launch and on every settings change. Now: `make signing` (Apple Development cert if present, else a local self-signed "PulseNotch Local Signing") + `Config/Signing.xcconfig` (`PN_SIGN_IDENTITY`, local override ignored by git) + scheme post-action `scripts/sign-app.sh` re-signs every build with the same identity (designated requirement `identifier "app.pulsenotch" and certificate leaf = …`, checked identical across two builds). One-time **Set up PulseNotch** window (Figma Settings v2 · 10/10b/10c): Allow all asks Bluetooth → Downloads → Calendars → Focus → Accessibility (auto-detects the switch, Skip this one), only for features that are on; never prompts on launch; Settings › Privacy › Set up permissions… and `pulsenotch://setup` reopen it. 358 tests pass (new: needs, Allow all order, skip, real-window clicks, off-screen renders) |
| 1 Jan 2027 | F3 | Hooks that keep working | All 16 Claude Code hooks and the status line were failing: `~/.local/bin/pulsenotch-hook` was a symlink into the old `Notch/build/` folder, gone since the monorepo move, and it was only refreshed on Install. Now `HookHelperFile` keeps a real copy, refreshed atomically on every launch while anything uses it (removed when nothing does). Approval hooks get 300 + 15 s regardless of the slider (was 60 + 15, so a 2-min timeout was cut off at 75 s). `HookInstaller.needsUpdate` compares installed entries to expected ones → **Update…** in Settings › Agents (Figma 04b) and the menu-bar menu; Run checks reports helper/outdated problems. Tests: HookHealth (6), HookEndToEnd (real binary via `/bin/sh -c` with the installed command for every event of all three agents, Allow/Deny JSON, no-decision, app not running, observe never holds, status-line chain), Update… click. Live: this Claude Code session reached the app after relaunch. 369 tests |
| 1 Jan 2027 | F8 | Local signing applied | `make signing` created "PulseNotch Local Signing" in the login keychain (approved); `tccutil reset All app.pulsenotch`. Found: re-signing with `--options runtime` and a local certificate crashed the Debug app at launch (dyld: PulseNotch.debug.dylib "different Team IDs", library validation needs an Apple Team ID), so local re-signing leaves the hardened runtime off; releases get it with Developer ID + notarization. Post-action also signs Contents/MacOS/*.dylib and Frameworks. App, helpers and the ~/.local/bin hook copy now share designated requirement `certificate leaf = H"e3c8…2186"` |
| 1 Jan 2027 | F8 | Set-up window fits | Reported: the window kept its first height, so in "Almost there" (Accessibility row grows) Later/Allow all fell below the edge with no scrolling. Now the list scrolls and the footer is pinned; the window resizes to the measured content on every change (top edge kept, capped to the screen); the titlebar safe-area inset is ignored (it added ~32 pt on top of the 44 pt padding). Also Calendars stayed "To allow": the request used a temporary EKEventStore; now one retained store + logged errors. Test: real SetupWindowController window grows while waiting and Skip this one is clicked. Live window checked against Figma 10 |
| 1 Jan 2027 | Repo | Website split out | The Mac app and the website are pushed separately: this repo (WISDOM-WOKE22/Pulse-notch) holds the Mac app, docs and CI; the website is WISDOM-WOKE22/Pulse-notch-site, checked out locally in web/ (ignored here). Local merge commit dropped before the first push; web-* make targets and the web CI job removed; README placeholders filled in |
