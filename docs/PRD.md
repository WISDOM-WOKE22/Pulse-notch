# PulseNotch — Product Requirements Document (PRD)

| | |
|---|---|
| **Version** | 1.4 (Draft) |
| **Supersedes** | v1.2, v1.1 (PDF) |
| **Platform** | Native macOS (Apple Silicon primary; Intel in floating-pill mode only) |
| **Minimum OS** | macOS 14 Sonoma (required by `@Observable`, `PhaseAnimator`, `KeyframeAnimator`) |
| **Status** | Draft — open questions in §12 |
| **Companion docs** | [FEATURES.md](./FEATURES.md) — per-feature specs & acceptance criteria · [AGENTS.md](./AGENTS.md) — agent integrations deep-dive · [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) — system live activities deep-dive · [MUSIC.md](./MUSIC.md) — music, lyrics & Up Next deep-dive · [SETTINGS.md](./SETTINGS.md) — every setting, theme & interaction · [BLUEPRINT.md](./BLUEPRINT.md) — NotchNook / Alcove research · [BUILD_PLAN.md](./BUILD_PLAN.md) — build sessions & tracker |
| **Design** | [Figma — PulseNotch Design System v3](https://www.figma.com/design/oFhSxE7D3s4mamL4zbHRJf) |

### Changes from v1.3
- **v3 visual direction:** glass island (black top, translucent graphite bottom, concave shoulders), larger calmer type, capsule buttons with a warm orange Allow, and keycaps only in Keyboard Mode.
- **New F30 Module Tabs:** the expanded island shows one module at a time (Home, Agents, Commands, Media, Calendar), switched from a floating tab bar under the island.

### Changes from v1.2
- **Repositioned.** NotchNook Pro (2.0–3.0.5, Oct–Dec 2026) now ships agent tracking, Allow/Deny, usage limits and reply-from-notch, so agent *basics* no longer set PulseNotch apart. PulseNotch is now **the keyboard-first, open notch for developers**: it watches agents, builds, tests and CI, alerts only when it matters, and never phones home (see BLUEPRINT §5).
- **Promoted to P0 / Phase 2:** F11 Next-Waiting hotkey, F12 Smart Alerting, F14 Command Watcher, F15 MCP server. The GitHub Actions CI watcher (part of F16) moves to Phase 3.
- **New features F23–F29**, borrowed from proven competitor patterns: gestures and hover pre-pulse, camera-island anchoring, Device Connected peek, reply to agent, Keyboard Mode, session groups with archive, quick menu and per-category toggles.
- **Pricing terms** now include a 72 h trial, 3 Macs per licence and a 14-day refund, with an open-source core under consideration (Q10).
- **Visual direction v2:** pure-black island, layered surfaces and hairlines, violet used only for keyboard focus, and a keycap on every action (see Figma).
- Q3 (native island) is answered: anchor to the camera island.

### Changes from v1.1
- The differentiator is restated as **depth and openness of AI agent tracking**, not just its presence. Competitors already show basic agent status.
- The **AI Agent Hub moves to Phase 2**. Media moves to Phase 3.
- **Message Peeks removed** from the product scope.
- Media is marked **best-effort** because of MediaRemote restrictions.
- New sections: Goals & Non-Goals, Success Metrics, Activity Priority & Arbitration, Local API Security, Accessibility, Risks, Pricing, Open Questions.
- **14 new features (F9–F22)** that deepen the agent workflow, among them Approve/Deny from the notch, a Live Activity Line, a "Next Waiting Agent" hotkey, Smart Alerting, a usage meter, a Command Watcher and an MCP server. New tagline: *"Never alt-tab to babysit an agent again."*

---

## 1. Problem Statement
Developers who run several AI agents at once (Claude Code, Codex, Cursor) keep switching windows to check whether an agent is still working, waiting for permission, or finished. The same thing happens with long builds, test runs, deploys and CI pipelines. Waiting work sits idle, and the context switching breaks focus. Existing notch apps are mouse-driven toolboxes. Even the one that now tracks agents (NotchNook Pro) is closed, can't watch arbitrary commands or CI, and has no keyboard workflow.

At the same time, the macOS menu bar and system HUDs are fragmented. Media, battery, calendar and system feedback all live in different places.

## 2. Product Vision & Positioning
PulseNotch turns the MacBook notch (or a floating pill on non-notched and external displays) into a minimal **Command & Telemetry Island for everything running in your dev environment**: agents, commands, tests and CI. It is one calm, high-signal surface whose main job is to tell you **what needs you, and to let you deal with it from the keyboard without leaving your current app**. Media, system HUDs, battery and calendar are secondary layers on the same surface.

**Positioning statement:** *PulseNotch is the keyboard-first, open notch for developers. It watches agents, builds, tests and CI, alerts you only when it matters, and never phones home.*

**Four pillars** (each feature must serve at least one):
1. **Whole dev workflow:** agents, `pn run` commands, CI and anything that speaks the local API or MCP, not only chat agents.
2. **Keyboard-first:** every action has a visible shortcut; one hotkey reaches the most urgent item; Keyboard Mode (F27) drives the whole island.
3. **Open and scriptable:** a documented, versioned local API, an MCP server, App Intents, and possibly an open-source core (Q10).
4. **Calm and trustworthy:** silent when you're already looking at the work, zero telemetry by default, no API path that can approve anything.

**Tagline:** *Never alt-tab to babysit an agent again.*

### Competitive Landscape (December 2026 — details and sources in [BLUEPRINT.md](./BLUEPRINT.md))
| App | Model | Strengths | Gap PulseNotch exploits |
|---|---|---|---|
| **NotchNook Pro** (main rival) | $15–19 lifetime or $3/mo | Agent tracking for 6+ agents, Allow/Deny, progress ring, usage/limits, reply-from-notch, privacy mode, gestures, camera-island support | Closed; agents only (no commands or CI); mouse-driven; 30+ features make it busy; Pro needs Apple Silicon |
| Alcove | $12.99–14.99 one-time, 3 devices | The most polished, native-feeling animation and HUDs | No agent or developer features; settings-only configuration |
| Droppy | $9.99 one-time | Shelf, clipboard, calendar, basic Claude Code/Codex status | Broad toolbox (55+ extensions); agent status is shallow |
| Atoll | Free (OSS) | Media, lyrics, timers, stats, Claude/Codex usage | Dense UI; notched displays only |
| DynamicLake Pro | from $13.90 | Customisation, message peeks, non-notch support | No multi-provider agent tracking |
| Boring Notch | Free (OSS) | Media, visualiser, calendar, AirDrop shelf | No agent features; notarization issues reported |

**Apple's native moves:** the newest MacBook Pros (PROLED XDR) have a camera island instead of a notch, and NotchNook already grows out of it. PulseNotch **anchors to and grows out of the camera island** (F24) instead of competing with it. PulseNotch still wins on older Macs, external monitors and developer workflows.

## 3. Goals & Non-Goals

### Goals (v1.0)
1. Detect status for Claude Code, Codex CLI, Cursor **and any command wrapped with `pn run`** in **under 1 s**, and jump to the correct window or terminal in one click or one keystroke.
2. Provide an open, documented, secure local API so any script or agent can publish status.
3. Ship a polished, physics-based notch shell that never steals focus and never blocks the menu bar.
4. Replace the volume, brightness and battery feedback with notch-native HUDs.
5. Stay lightweight: under 1% idle CPU and under 60 MB RAM (measured as defined in §7).
6. Let users **resolve agent permission requests from the notch** (Approve/Deny) safely, without switching apps.
7. Let users **reach any waiting agent from the keyboard** with a single global hotkey.
8. **Alert only when it matters:** stay quiet when the user is already looking at the agent, and escalate when an agent has waited too long.
9. **Keyboard-first:** every island action has a visible shortcut, and the whole expanded island can be driven without a mouse (F27).
10. **Feel native on every Mac:** grow out of the camera island on the newest MacBook Pros, sit in the notch on others, and become a pill on external and non-notched displays; support trackpad gestures (F23, F24).

### Non-Goals (v1.0)
- File shelf, clipboard manager, AirDrop, file conversion. These are competitors' territory and add clutter.
- Message or notification peeks (Slack, WhatsApp, Telegram, iMessage).
- Timers, weather, widgets marketplace. (Synced lyrics and Up Next moved into scope on 31 Dec 2026, see [MUSIC.md](./MUSIC.md).)
- Mac App Store distribution (sandbox incompatible).
- Any cloud backend or account system.
- Status scraping from web-based chat UIs (ChatGPT, Gemini or Claude running in a browser).

## 4. Target Users & Personas
| Persona | Description | Primary need |
|---|---|---|
| **The Agent Wrangler** (primary) | Runs 2–5 CLI agents in parallel across terminals and IDEs | Know instantly which agent is blocked; jump to it |
| **The Automation Builder** | Writes scripts, CI watchers and custom agents | A simple local API and MCP server to push status to a glanceable surface |
| **The Keyboard Purist** | Lives in the terminal and editor; avoids the mouse | Reach and answer whatever is waiting without leaving the home row |
| **The Polish Seeker** (secondary) | Power user who wants an Apple-grade notch | Clean HUDs, media and battery without clutter |

## 5. Success Metrics
PulseNotch has **no automatic telemetry**. Metrics come from opt-in channels only.

| Metric | Target (90 days post-launch) | Source |
|---|---|---|
| Paid conversions | TBD (set with pricing) | Payment provider |
| Users with ≥1 agent integration enabled | ≥60% of active users | Opt-in anonymous ping (off by default) |
| Crash-free sessions | ≥99.5% | Opt-in crash reporting |
| Agent status latency (hook → notch) | p95 < 1 s | Internal benchmark suite |
| Idle CPU / RAM | <1% / <60 MB | Internal benchmark suite (§7) |
| Refund rate | <5% | Payment provider |
| Median time from "needs input" to the user's response | 30% lower than without PulseNotch (beta study) | Local stats (F17), shared voluntarily by beta testers |
| Approvals handled from the notch (F9) | ≥40% of permission requests among users who enable it | Opt-in anonymous ping (counts only) |
| Approve/Deny safety incidents | 0 approvals made without an explicit click or keypress | QA test suite + beta reports |

## 6. Core Functional Requirements (Summary)
Full specs and acceptance criteria are in **[FEATURES.md](./FEATURES.md)**.

| ID | Module | Priority | Phase |
|---|---|---|---|
| F1 | Island shell, states & motion language | P0 | 1 |
| F2 | Activity priority & arbitration | P0 | 1 |
| F3 | AI Agent Hub (hooks, local API, app detection, Jump to Window) | P0 | 2 |
| F4 | System HUDs: volume & brightness | P1 | 1 |
| F5 | Power & battery telemetry | P1 | 1 |
| F6 | Now Playing media (best-effort) | P1 | 3 |
| F7 | Calendar next-event & Join Meeting | P2 | 4 |
| F8 | Preferences, onboarding & permissions | P0 | 1–4 |

#### Agent workflow features (new in v1.2)
| ID | Feature | Tier | Priority | Phase |
|---|---|---|---|---|
| F9 | Approve / Deny from the notch | 1 | P0 | 2 |
| F10 | Live Activity Line (current tool or step per agent) | 1 | P0 | 2 |
| F11 | "Next Waiting Agent" global hotkey | 1 | **P0** ↑ | 2 |
| F12 | Smart Alerting (frontmost suppression, escalation, Focus-aware) | 1 | **P0** ↑ | 2 |
| F13 | Usage & rate-limit meter | 1 | P1 | 3 |
| F14 | Command Watcher (`pn run`, optional shell integration) | 2 | **P0** ↑ | **2** ↑ |
| F15 | PulseNotch MCP server | 2 | **P0** ↑ | **2** ↑ |
| F16 | Integration Kit (VS Code/Cursor extension, GitHub Actions, Xcode) | 2 | P2 (GitHub Actions watcher: **P1, Phase 3**) | Post-1.0 |
| F17 | Daily Summary & local stats | 2 | P2 | Post-1.0 |
| F18 | Shortcuts support (App Intents) | 2 | P2 | Post-1.0 |
| F19 | Trackpad haptic feedback | 3 | P3 | Post-1.0 |
| F20 | Privacy auto-hide during screen sharing and recording | 3 | P3 | Post-1.0 (spike first) |
| F21 | Away Mode: push to phone (opt-in) | 3 | P3 | Post-1.0 |
| F22 | Sound pack | 3 | P3 | Post-1.0 |

#### Interaction & parity features (new in v1.3, from [BLUEPRINT.md](./BLUEPRINT.md))
| ID | Feature | Pillar | Priority | Phase |
|---|---|---|---|---|
| F23 | Gestures (two-finger swipe down to open, horizontal swipe on media) & hover pre-pulse | Calm | P1 | 1 |
| F24 | Camera-island anchoring (PROLED XDR MacBook Pros) | Calm | P1 | 1 |
| F25 | Device Connected peek (Bluetooth audio + battery, output switch) | Calm | P2 | 3 |
| F26 | Reply to agent (free text and numbered quick replies) | Whole workflow | P1 | 2 |
| F27 | Keyboard Mode (drive the expanded island from the keyboard) | Keyboard-first | **P0** | 2 |
| F28 | Session groups & archive (Needs you / Running / Completed) | Calm | P1 | 2 |
| F29 | Island quick menu (right-click) & per-category activity toggles | Calm | P1 | 1 |
| F30 | Module tabs & glass island (v3 layout) | Calm · Keyboard-first | **P0** | 1 |

*Post-1.0 visual option:* a **Tinted** island surface that lets the wallpaper glow through. Pure black stays the default.

### 6.1 Activity Priority & Arbitration (new in v1.2)
Only one activity can own the compact peek at a time. The default priority, highest first:

1. **Transient system feedback**: volume or brightness adjustment (user-initiated, short-lived)
2. **Agent needs input**: permission request (with Approve/Deny, F9), question, or a watched command that failed (F14)
3. **Critical battery**: 10% or below
4. **Calendar**: meeting starting within 2 min
5. **Agent completed / watched command succeeded / CI passed** (transient, 5 s)
6. **Charging / full-charge events / Device connected** (F25, transient, 3 s)
7. **Low battery** (20% or below)
8. **Now Playing** (persistent, lowest)

Rules:
- Higher priority **preempts** the peek. A preempted persistent activity resumes afterwards; a preempted transient one is dropped if it has expired.
- Activities that can't be shown are kept as **indicator dots** on the idle shell, at most 3, coloured by type.
- The expanded hover view shows **all** current activities as stacked sections, ordered by the same priority.
- The user can reorder priorities 2–8 in Preferences. Priority 1 is fixed. Each category can also be switched off entirely, from Preferences or the island's quick menu (F29).
- Smart Alerting (F12) can **suppress** a peek, for example when the agent's window is already frontmost, or **escalate** one. It never changes the priority order.

## 7. Non-Functional Requirements

| Area | Requirement |
|---|---|
| **Performance** | Idle: <1% CPU averaged over 60 s, and <60 MB resident memory, with agents and battery enabled, media paused, on an M1 base model. Animations hold 60 fps (120 fps on ProMotion). |
| **Responsiveness** | Agent hook → visible status under 1 s (p95). Volume or brightness key → HUD under 50 ms. |
| **Focus safety** | No interaction may activate PulseNotch or take keyboard focus from the frontmost app, **except** Keyboard Mode (F27) and the reply field (F26). Both are explicitly invoked, and both hand focus back to the previous app on exit (esc, timeout or completed action). |
| **Keyboard coverage** | Every action in the island is reachable from the keyboard and shows its shortcut as a keycap. |
| **Menu bar safety** | While collapsed, the panel lets all clicks outside the physical notch pass through (`ignoresMouseEvents` toggled by hit-testing). |
| **App type** | Menu bar agent (`LSUIElement = true`), no Dock icon. |
| **Multi-display** | Repositions within 250 ms of `NSApplication.didChangeScreenParametersNotification`. |
| **Privacy** | All data stays on the device. No network calls except Sparkle update checks and, **if opted in**: crash reports, an anonymous ping, Away Mode push (F21) and GitHub Actions polling via the user's own `gh` CLI (F16). Agent labels, commands and calendar data are never logged. Local stats (F17) never leave the device. |
| **Safety (Approve/Deny)** | PulseNotch never auto-approves anything. Every approval shows the full tool name and command or arguments, needs an explicit click or keypress, and falls back to the agent's own terminal prompt if there is no answer before the timeout (F9). |
| **Permissions** | Requested only when the related module is enabled, with an explanation screen first. |
| **Accessibility** | Respects Reduce Motion (springs become 150 ms cross-fades), Increase Contrast and VoiceOver labels for every control. Status is never shown by colour alone: each state also has a shape or glyph. |
| **Reliability** | Each module is isolated. A failure in media or calendar must not crash the shell; modules restart with backoff. |
| **Localisation** | English at launch; all strings externalised. |

## 8. Technical Architecture

### 8.1 Stack
- **Swift + SwiftUI** for the UI, springs, `contentTransition(.numericText())`, `PhaseAnimator` and `KeyframeAnimator`.
- **AppKit** for window management with `NSPanel`.

### 8.2 Window Layer
- A borderless `NSPanel` with `.nonactivatingPanel`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`, and a window level above the menu bar.
- Hover is detected with a tracking area around the notch region. Clicks pass through outside the visible shell.

### 8.3 Notch Geometry
- Compute the notch from `screen.safeAreaInsets.top`, `auxiliaryTopLeftArea` and `auxiliaryTopRightArea`.
- If `safeAreaInsets.top == 0`, use the floating top-centre pill.
- Default display: the built-in display if it has a notch, otherwise the main display. Configurable (see FEATURES F1).

### 8.4 System Integrations
| Module | Approach | Notes / risk |
|---|---|---|
| Volume | CoreAudio default output device volume and mute property listeners | Covers keys, AirPods and Control Center changes |
| HUD suppression | `CGEventTap` on media-key `NSSystemDefined` events (requires Accessibility); PulseNotch sets volume and brightness itself | Changes made from Control Center can't be suppressed |
| Brightness | DisplayServices (private) on built-in displays; DDC/CI for external displays (P2) | Private API; no event for auto-brightness, so poll lightly (1 Hz) only while the HUD module is enabled |
| Battery | IOKit.ps: `IOPSCopyPowerSourcesInfo` plus `IOPSNotificationCreateRunLoopSource` | No polling |
| Media | MediaRemote through an adapter, with AppleScript fallback for Spotify and Apple Music | **Best-effort.** Third-party access was restricted in macOS 15.4+, and future OS releases may break it |
| Calendar | EventKit (`requestFullAccessToEvents`) | |
| Agents | Unix domain socket (primary) plus HTTP on 127.0.0.1 (secondary); CLI hook binary `pulsenotch-hook`; `NSWorkspace` app detection | See §8.5 |
| Approve/Deny (F9) | A blocking `pulsenotch-hook` call waits on the socket for the user's decision, then returns it in the agent's hook-response format (for example a Claude Code permission decision) | Hook response formats must be checked per agent; the hook timeout must be longer than PulseNotch's decision timeout |
| Global hotkey (F11) | Carbon `RegisterEventHotKey` | Needs no permission |
| Focus awareness (F12) | `INFocusStatusCenter` | Needs the Focus Status permission |
| Usage meter (F13) | Parses local agent session logs (for example `~/.claude/projects/**/*.jsonl`) with file-system events, no polling | Log formats are undocumented and may change; values shown as estimates |
| Command Watcher (F14) | `pn` CLI wraps the command in a pass-through PTY; optional zsh/bash/fish `preexec`/`precmd` integration | |
| MCP server (F15) | Bundled stdio binary `pulsenotch-mcp`, which forwards to the local socket | |
| Shortcuts (F18) | App Intents framework | |
| Haptics (F19) | `NSHapticFeedbackManager` | Only felt while a finger is on a Force Touch trackpad |
| Privacy hide (F20) | `NSWindow.sharingType = .none`, plus heuristics for detecting calls and screen sharing, plus a manual toggle | Whether newer macOS versions respect `.none` must be checked in a spike |
| Away Mode (F21) | Idle detection via `CGEventSourceSecondsSinceLastEventType` and screen-lock notifications; push via a user-configured ntfy or Pushover endpoint | Opt-in network use |
| Gestures (F23) | `scrollWheel` events with `phase`/`momentumPhase` on the panel's hover region (two-finger swipe down = expand; horizontal on media = track change) | Only while the pointer is over the island; never a global monitor |
| Camera island (F24) | Detect the camera-island geometry from `safeAreaInsets` and auxiliary areas on PROLED XDR models; anchor the shell to it | Geometry must be checked on real hardware |
| Device Connected (F25) | `IOBluetooth` connection notifications plus CoreAudio default-output changes; battery from the device's reported battery properties where available | Battery is best-effort; not all devices report it |
| Reply to agent (F26) | Where the agent's hook format supports a message (for example a deny-with-reason or a question answer), return it through `pulsenotch-hook`; otherwise type into the agent's terminal session via iTerm2/Terminal scripting | Terminal scripting needs the Automation permission; shown "Sent" only after the agent acknowledges |
| Keyboard Mode (F27) | A global hotkey (`RegisterEventHotKey`) makes the panel key temporarily; on exit, the previous app is reactivated | |

### 8.5 Local API Security
- The HTTP server binds to **127.0.0.1 only**, on a random high port written to `~/Library/Application Support/PulseNotch/api.json` (mode 0600).
- Every request requires a **bearer token** stored in the same file. Rotate it from Preferences.
- Requests with an `Origin` header are rejected, which blocks browser CSRF and DNS-rebinding attacks.
- The Unix socket is at `~/Library/Application Support/PulseNotch/pulse.sock` (mode 0600). It is the preferred transport and authenticates by file permissions.
- Payloads are size-limited (8 KB), labels truncated to 80 characters, and requests rate-limited to 20/s per agent.
- API schema: see FEATURES F3.4.
- **Approve/Deny decisions are accepted only from the PulseNotch UI process.** The API has no endpoint that can approve a request, so a local script can't approve a permission on the user's behalf. Each pending request carries a random one-time ID.

### 8.6 State Architecture
- `NotchStateStore` (`@Observable`) holds a set of active `Activity` values. An `ActivityArbiter` resolves which one owns the peek using the §6.1 rules.
- Each module is a `Service` that publishes `Activity` updates and has a lifecycle tied to whether its module is enabled.

### 8.7 Distribution
- Distributed outside the Mac App Store: a DMG from a direct download, plus a Homebrew Cask.
- Developer ID signing, notarization and stapling (`xcrun notarytool`, `xcrun stapler`) in CI.
- Sparkle 2 auto-updates with EdDSA-signed appcasts.

## 9. Phased Roadmap
| Phase | Scope | Exit criteria |
|---|---|---|
| **1 — Shell & System** | F1 shell, geometry and pill fallback; **F24 camera-island anchoring**; F2 arbiter; F4 volume and brightness HUDs; F5 battery; **F23 gestures & hover pre-pulse; F29 quick menu & category toggles**; F8 base menu-bar menu | Passes the focus and click-through test matrix; meets §7 idle targets; gestures never fire outside the island |
| **2 — Dev Workflow Hub** | F3 local API and socket, `pulsenotch-hook` CLI, Claude Code / Codex / Cursor integrations, app detection, Jump to Window; F9 Approve/Deny; F10 Live Activity Line; **F11 Next-Waiting hotkey; F12 Smart Alerting; F14 Command Watcher; F15 MCP server; F26 reply to agent; F27 Keyboard Mode; F28 session groups & archive** | p95 latency under 1 s; Jump to Window works in Terminal, iTerm2, VS Code and Cursor; Approve/Deny round-trip works for Claude Code with a safe timeout fallback; every action reachable from the keyboard; `pn run` adds less than 5 ms overhead |
| **3 — Media & Telemetry** | F6 Now Playing with controls, scrubbing and a simulated visualiser; F13 usage meter; **F16 GitHub Actions CI watcher; F25 Device Connected peek** | Works with Spotify and Apple Music; CI status within 60 s of a run changing state |
| **4 — Calendar & Ship** | F7 calendar and Join Meeting; F8 full Preferences and onboarding; notarization; Sparkle; website | Private beta of ≥50 users; crash-free sessions ≥99.5% |
| **Post-1.0** | Rest of F16 Integration Kit; F17 Daily Summary; F18 Shortcuts; F19 haptics; F20 privacy auto-hide; F21 Away Mode; F22 sound pack; Tinted surface; DDC external brightness; more agents; plugin SDK | — |

*Quick wins:* F19 (haptics) and F22 (sound pack) are each under a day of work and can be pulled into Phase 4 if there's slack.

**Public beta** begins at the end of Phase 2, so the differentiator gets validated early.

## 10. Risks & Mitigations
| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| A macOS update breaks the MediaRemote workaround | High | Medium | AppleScript fallback; media marked best-effort; hide the module gracefully if unavailable |
| Apple's camera island makes notch apps less relevant on new Macs | Medium | High | Grow out of the camera island (F24); focus on developer workflows Apple doesn't cover; support external and older displays |
| Private brightness API breaks | Medium | Low | Detect failure and leave the system HUD in place |
| Agent CLIs change their hook formats | Medium | Medium | Version adapters per agent; the generic API is the stable contract |
| NotchNook Pro already ships agent tracking, Allow/Deny and reply | **Certain** | High | Don't compete on agent basics alone: lead with `pn run`, CI, MCP, keyboard workflow, open API, privacy and better licence terms (§11); ship Phase 2 as the public beta |
| Competitors copy the keyboard and command-watching features | Medium | Medium | Open, documented API and community integrations; consider an open-source core (Q10); move fast |
| Keyboard Mode or the reply field leaves focus in the wrong app | Medium | Medium | Always reactivate the previously frontmost app on exit; automated focus tests in the Phase 2 exit criteria |
| Event tap is disabled after a timeout | Medium | Medium | Watch for `tapDisabledByTimeout` and re-enable; keep the callback minimal |
| Approve/Deny approves something harmful (misclick, spoofed request) | Low | **High** | Show the full command; no approve endpoint in the API (§8.5); 400 ms arming delay before the Approve button works; never auto-approve; Deny is the default keyboard action; per-agent opt-in |
| A blocking hook stalls the agent if PulseNotch hangs | Low | High | Hook-side timeout; on any error, return "ask", which falls back to the terminal prompt |
| Usage-log formats change | High | Low | Version the parsers; hide the meter when parsing fails; label values as estimates |
| Screen-capture exclusion stops working in new macOS releases | Medium | Medium | Heuristics plus a manual "Presenting" toggle and hotkey |

## 11. Pricing (Proposal)
- **Free tier:** shell, HUDs, battery, gestures, and **one** agent integration plus `pn run` for a single command at a time.
- **Pro (one-time, about $12–15):** unlimited agents and commands, local API, MCP server, media, calendar, priority customisation, Approve/Deny, reply to agent, CI watcher, usage meter, Integration Kit, Daily Summary, Away Mode.
- The Next-Waiting hotkey, Keyboard Mode, Live Activity Line and Smart Alerting stay **free**, because they define the product and drive adoption.
- **Licence terms that beat both rivals:** a **72 h full trial**, **3 Macs per licence** and a **14-day no-questions refund**.
- **No subscription in v1.** This matches market expectations for notch apps.
- **Open-source core under consideration (Q10):** an OSS shell and API with a paid Pro layer would undercut NotchNook's closed model.

*To be confirmed: see Q1.*

## 12. Open Questions
1. **Pricing:** confirm freemium versus paid-only, and the price point.
2. **Brand:** do a trademark and domain check on "PulseNotch".
3. ~~**Native island:** on Macs with Apple's camera island, should PulseNotch hide, sit alongside it, or switch to pill mode?~~ **Resolved in v1.3:** anchor to and grow out of the camera island (F24).
4. **Intel:** is pill-only support on Intel worth the testing cost, given Intel Macs stop at macOS 26?
5. **Visualiser:** simulated (no permission needed) or real audio-tap (needs a permission and costs CPU)? v1.2 proposes simulated.
6. **Chat apps:** ChatGPT, Claude, Gemini and Grok desktop apps can only be detected as running or focused. Is that worth showing, or should they rely on the API?
7. **Approve/Deny scope:** should "Always allow this tool" be offered from the notch, or only one-time Approve/Deny? v1.2 proposes one-time only.
8. **Shell integration:** should automatic command tracking (F14) be offered during onboarding, or only in Preferences?
9. **Away Mode providers:** ntfy and Pushover only, or also a generic webhook?
10. **Open-source core:** publish the shell, local API and `pn` CLI as open source with a paid Pro app, or keep everything closed?
11. **Reply delivery:** where an agent's hook can't carry a message, is terminal scripting (Automation permission) acceptable, or should reply be limited to agents with native support?
12. **Keyboard Mode hotkey:** `⌃⌥⇧Space` by default, or let onboarding ask the user to choose one?
