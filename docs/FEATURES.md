# PulseNotch — Feature Specifications

| | |
|---|---|
| **Version** | 1.4 (Draft) |
| **Companion to** | [PRD.md](./PRD.md) · [BLUEPRINT.md](./BLUEPRINT.md) |
| **Design** | [Figma — PulseNotch Design System v3](https://www.figma.com/design/oFhSxE7D3s4mamL4zbHRJf) (Screens page shows every state below; v3 components on the *Island v3* page) |
| **Format** | Each feature has: Overview → User Stories → Behaviour → Specs → Acceptance Criteria → Edge Cases |

**Priority key:** P0 = launch blocker · P1 = launch target · P2 = nice-to-have for 1.0 · P3 = post-1.0

## Feature Index
| ID | Feature | Priority | Phase |
|---|---|---|---|
| [F1](#f1--island-shell-states--motion) | Island Shell, States & Motion | P0 | 1 |
| [F2](#f2--activity-priority--arbitration) | Activity Priority & Arbitration | P0 | 1 |
| [F3](#f3--ai-agent-hub-core-differentiator) | AI Agent Hub | P0 | 2 |
| [F4](#f4--system-huds-volume--brightness) | System HUDs: Volume & Brightness | P1 | 1 |
| [F5](#f5--power--battery-telemetry) | Power & Battery Telemetry | P1 | 1 |
| [F6](#f6--now-playing-media-best-effort) | Now Playing Media | P1 | 3 |
| [F7](#f7--calendar--join-meeting) | Calendar & Join Meeting | P2 | 4 |
| [F8](#f8--preferences-onboarding--permissions) | Preferences, Onboarding & Permissions | P0 | 1–4 |
| **Agent workflow features** | | | |
| [F9](#f9--approve--deny-from-the-notch) | Approve / Deny from the Notch | P0 | 2 |
| [F10](#f10--live-activity-line) | Live Activity Line | P0 | 2 |
| [F11](#f11--next-waiting-agent-hotkey) | "Next Waiting Agent" Hotkey | **P0** | 2 |
| [F12](#f12--smart-alerting) | Smart Alerting | **P0** | 2 |
| [F13](#f13--usage--rate-limit-meter) | Usage & Rate-Limit Meter | P1 | 3 |
| [F14](#f14--command-watcher) | Command Watcher | **P0** | **2** |
| [F15](#f15--pulsenotch-mcp-server) | PulseNotch MCP Server | **P0** | **2** |
| [F16](#f16--integration-kit) | Integration Kit (GitHub Actions watcher: P1, Phase 3) | P2 | Post-1.0 |
| [F17](#f17--daily-summary--local-stats) | Daily Summary & Local Stats | P2 | Post-1.0 |
| [F18](#f18--shortcuts-support-app-intents) | Shortcuts Support (App Intents) | P2 | Post-1.0 |
| [F19](#f19--trackpad-haptic-feedback) | Trackpad Haptic Feedback | P3 | Post-1.0 |
| [F20](#f20--privacy-auto-hide-screen-sharing) | Privacy Auto-Hide (Screen Sharing) | P3 | Post-1.0 |
| [F21](#f21--away-mode-push-to-phone) | Away Mode (Push to Phone) | P3 | Post-1.0 |
| [F22](#f22--sound-pack) | Sound Pack | P3 | Post-1.0 |
| **Interaction & parity features (v1.3)** | | | |
| [F23](#f23--gestures--hover-pre-pulse) | Gestures & Hover Pre-Pulse | P1 | 1 |
| [F24](#f24--camera-island-anchoring) | Camera-Island Anchoring | P1 | 1 |
| [F25](#f25--device-connected-peek) | Device Connected Peek | P2 | 3 |
| [F26](#f26--reply-to-agent) | Reply to Agent | P1 | 2 |
| [F27](#f27--keyboard-mode) | Keyboard Mode | P0 | 2 |
| [F28](#f28--session-groups--archive) | Session Groups & Archive | P1 | 2 |
| [F29](#f29--island-quick-menu--category-toggles) | Island Quick Menu & Category Toggles | P1 | 1 |
| [F30](#f30--module-tabs--glass-island-v3) | Module Tabs & Glass Island (v3 layout) | P0 | 1 |

---

## Global Design Tokens

> **v3 visual direction (supersedes the v2 rows below where they conflict).** The expanded island is a **glass surface**: pure black at the top (merging into the hardware notch through concave 16 pt shoulders), fading to translucent graphite at the bottom with a 40 pt background blur, so the wallpaper glows through. Bottom radius 40 (expanded) / 20 (compact). Content is organised into **modules** reached from a **floating tab bar** below the island (F30). Buttons are **capsules**; the one action that needs you (Allow, Re-run) is **warm orange `#F4A264`** with dark text (`color/action/allow-bg`); secondary actions are glass (`color/surface/glass-strong`, white 14%); Join is green. Type is larger and calmer: module titles 17 pt semibold, step rows and messages 13 pt. Keycaps appear only in Keyboard Mode (F27), not on every surface.

| Token | Value |
|---|---|
| Shell fill | `#000000` matte (`color/surface/island`). Optional Tinted surface post-1.0 |
| Layered surfaces | `surface/elevated` (cards), `surface/inset` (code, inputs), `surface/selected` (keyboard-selected row), separated by 1 pt `border/hairline` (white 8%) plus a 1 pt top-edge highlight on cards |
| Typography | SF Pro (Text / Rounded for numerals), white at 100% / 60% / 35% opacity. **SF Mono for anything technical**: commands, model names, elapsed times, counts. Overline group headers (10 pt, +0.8 tracking, uppercase) |
| Colour usage | Status colour only for state; album art; **violet `#8B7CFF` only for keyboard focus and brand** |
| Status: running | Blue `#0A84FF` + progress ring (arc) on the agent glyph; dot with halo |
| Status: needs input | Amber `#FF9F0A` + attention badge on the glyph; pulsing dot with halo |
| Status: done | Green `#30D158` + full ring + checkmark |
| Status: error | Red `#FF453A` + full ring + exclamation glyph |
| Status: idle | Grey hollow ring (shape differs from every other state) |
| Keycaps | Every actionable control shows its shortcut as a keycap (dark on the island, light inside white primary buttons). `esc` is spelled out rather than drawn as ⎋ |
| Focus ring | 1 pt violet border + 3 pt violet glow at 24% — used **only** for keyboard selection (F27) and the focused reply field (F26) |
| Corner style | Continuous curvature (squircle); concentric radii: expanded island 32 → card 18 → row 14 → button 10 → badge 6 → keycap 4 |
| Expanded island | 440 pt wide; header row uses the wings beside the camera housing; groups Needs you / Running / Completed; footer with summary (mouse) or key hints (keyboard) |
| Spring: expand | `.spring(response: 0.34, dampingFraction: 0.72)` |
| Spring: collapse | `.spring(response: 0.25, dampingFraction: 0.85)` |
| Content reveal | opacity 0→1, scale 0.94→1.0, delayed 40 ms after shell |
| Reduce Motion | All springs become a 150 ms ease-in-out cross-fade; no scale or bounce |

---

## F1 — Island Shell, States & Motion
**Priority:** P0 · **Phase:** 1

### Overview
A borderless, non-activating panel that blends into the hardware notch (or shows a floating pill on displays without one) and morphs between states with spring physics.

### User Stories
- As a user, I want the island to look like part of the hardware when nothing is happening, so it never distracts me.
- As a user, I want hovering to reveal more detail without taking my keyboard focus, so I can keep typing.
- As a user on an external monitor, I want a floating pill, so I get the same features.

### States
| State | Size (notched) | Trigger | Content |
|---|---|---|---|
| **Idle** | Exactly matches the notch | No activity | Empty, or up to 3 indicator dots (F2) |
| **Compact Peek** | Notch width + ~2×60 pt wings | Activity becomes active | Left wing: source icon. Right wing: status, percentage, waveform or countdown |
| **Expanded** | 440 pt wide (grows with content, max 520 pt tall) | Hover ≥120 ms, click, two-finger swipe down, or Keyboard Mode | Header in the camera wings; grouped sections; footer |

### Behaviour
- **Hover pre-pulse (F23):** as soon as the pointer enters the notch region, the shell grows ~4 pt down and ~6 pt sideways with a soft spring, signalling it's alive before the full expand.
- **Hover entry:** a 120 ms debounce, then the expand spring. The shell drops downward and stretches slightly sideways. A **two-finger swipe down** on the island also expands it (F23).
- **Staggered reveal:** inner content appears 40 ms after the shell.
- **Magnetic hover:** buttons scale to 1.06 and get a 10% white highlight on hover, without taking focus.
- **Collapse:** the pointer leaves the expanded bounds plus an 8 pt margin for 300 ms, then the collapse spring runs.
- **Click-through:** in Idle and Compact states, only the visible shell takes mouse events. Everything else passes to the menu bar.
- **Display selection:** default is the built-in notched display, otherwise the main display. Preferences offers: Built-in only / Main display / All displays / Display with the cursor.
- **Full-screen apps:** the island stays visible over full-screen Spaces (`.fullScreenAuxiliary`). Preferences can hide it in full screen.
- **Pill fallback:** on displays with no notch, a 180×32 pt rounded pill sits 6 pt below the top edge. It appears only when there is activity, unless "Always show pill" is on.

### Acceptance Criteria
- [ ] Idle shell matches the physical notch to within 1 pt on all notched MacBook models (14" and 16" from 2021 on, Air from 2022 on).
- [ ] Hovering and clicking any control never changes `NSWorkspace.frontmostApplication`.
- [ ] Menu bar items next to the notch stay clickable in Idle and Compact states.
- [ ] The panel does not appear in Cmd + ` cycling, Mission Control window lists or the Dock.
- [ ] The island repositions within 250 ms after the lid closes, a display is connected or the resolution changes.
- [ ] With Reduce Motion on, no spring or scale animation plays.
- [ ] Animations hold ≥60 fps (≥120 fps on ProMotion) in Instruments.

### Edge Cases
- Menu bar auto-hide is on: the island still shows at the notch position.
- A notched display is set to a "scaled" resolution: recompute the geometry from the new safe-area values.
- Clamshell mode with only an external monitor: pill mode on that external display.
- Several notched displays (Sidecar or others): follow the display-selection preference.

---

## F2 — Activity Priority & Arbitration
**Priority:** P0 · **Phase:** 1

### Overview
Decides which activity owns the compact peek when several happen at once.

### User Stories
- As a user, when I press volume while music is playing, I want the volume HUD to take over briefly and then return to music.
- As a user, I never want to miss an agent that's waiting for me, even when other things are happening.

### Default Priority (highest first)
| # | Activity | Type | Default duration |
|---|---|---|---|
| 1 | Volume / brightness adjustment | Transient | 1.5 s after last change |
| 2 | Agent needs input | Sticky | Until resolved or dismissed |
| 3 | Critical battery (≤10%) | Transient + dot | 6 s, then a red dot |
| 4 | Meeting starts in ≤2 min | Sticky | Until start + 5 min, or dismissed |
| 5 | Agent completed / command succeeded / CI passed | Transient | 5 s |
| 6 | Charging connected / fully charged / device connected (F25) | Transient | 3 s |
| 7 | Low battery (≤20%) | Transient + dot | 4 s, then an amber dot |
| 8 | Now Playing | Persistent | While playing |

### Rules
1. A higher-priority activity preempts the peek. When it ends, the next-highest active activity takes over.
2. A transient activity that is preempted and expires while hidden is dropped. Sticky and persistent activities are never dropped.
3. Activities that are active but not shown appear as **indicator dots** on the idle or compact shell. At most 3 are shown, ordered by priority, with a "+N" badge beyond that.
4. **Hysteresis:** after a preemption ends, wait 250 ms before switching again, to avoid flicker.
5. The expanded view lists every active activity in priority order.
6. In Preferences the user can reorder items 2–8 and set per-activity "Don't show in peek" (expanded view only), or switch a category off entirely (F29).

### Acceptance Criteria
- [ ] Music playing + volume press → volume HUD → returns to music 1.5 s after the last key press.
- [ ] Agent needs input + volume press → volume HUD → returns to the agent peek (not music).
- [ ] An activity left waiting longer than its duration is not shown late.
- [ ] Unit tests cover every pairwise preemption across the 8 activity types.

---

## F3 — AI Agent Hub (Core Differentiator)
**Priority:** P0 · **Phase:** 2

### Overview
Real-time status for concurrent AI agents, collected from hooks, a local API and app detection, with one-click navigation back to the agent.

> **Full detail lives in [AGENTS.md](./AGENTS.md):** per-agent integration matrix, normalized event model, session state machine, step/checklist rules, live-activity lifecycle, approval flow and timeouts, reply ladder, multi-agent behaviour, usage sources, failure modes and testing. Where this section and AGENTS.md differ, AGENTS.md wins.

### User Stories
- As an Agent Wrangler, I want to see at a glance which of my agents is running, waiting or done.
- As an Agent Wrangler, when an agent needs permission, I want the notch to alert me and take me to the exact terminal tab in one click.
- As an Automation Builder, I want to post status from any script with one `curl` or socket write.
- As a user, I want to know how long each agent has been running.

### F3.1 Supported Integrations
| Agent | Method | States available | v1.0 |
|---|---|---|---|
| **Claude Code** | Hooks (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `TaskCreated/Completed`, `SubagentStart/Stop`, `Stop`, `StopFailure`, `SessionEnd`) → `pulsenotch-hook` | all states, steps, checklist, Allow/Deny | ✅ |
| **OpenAI Codex CLI** | Hooks (`~/.codex/hooks.json`, incl. `PermissionRequest`) → `pulsenotch-hook` | all states, steps, Allow/Deny | ✅ |
| **Cursor** | Cursor hooks (`~/.cursor/hooks.json`, `failClosed:true` on held hooks) → `pulsenotch-hook` | running, needs input, done, Allow/Deny via held shell/MCP hooks | ✅ |
| **GitHub Copilot CLI** | Hooks (`~/.copilot/hooks/`, incl. `permissionRequest`) → `pulsenotch-hook` | all states, steps, Allow/Deny | ✅ |
| **Gemini CLI · OpenCode · Amp** | Hooks / TS plugins | status + steps; Allow/Deny for OpenCode and Amp | Phase 3 |
| **Any script / agent** | Local API (F3.4) | Any | ✅ |
| ChatGPT, Claude, Gemini and Grok desktop apps | `NSWorkspace` detection | Open or focused only | ⚠️ Optional, off by default |
| Web-based chat UIs | — | Not supported | ❌ |

*Event names were checked on 31 Dec 2026 (sources in AGENTS.md §19) and must be re-checked when each adapter is built.*

### F3.2 One-Click Setup
- Preferences → Agents shows a list of detected tools, each with an **"Install hook"** button.
- Installing writes the hook entry into the tool's config file (for example `~/.claude/settings.json`). It shows a diff first, backs up the original, and is fully reversible with "Remove hook".
- `pulsenotch-hook` is a small bundled CLI binary, symlinked to `/usr/local/bin`, or `~/.local/bin` if that isn't writable.

### F3.3 Agent Session Model
```text
Session {
  id: String            // agent-provided or derived from agent + pid
  agent: String         // "claude-code" | "codex" | "cursor" | custom
  status: running | needs_input | done | error | idle
  label: String?        // ≤80 chars, e.g. "Refactoring auth..."
  model: String?        // e.g. "opus", "gpt-5"
  cwd: String?          // project directory; shows the folder name
  pid: Int?             // used for Jump to Window
  tty: String?          // used for Jump to Window
  app_bundle_id: String? // host app, e.g. com.googlecode.iterm2
  started_at, updated_at: Date
}
```
- Sessions with no update for 30 minutes are marked stale and greyed out. They are removed after 2 hours, or when their PID exits.
- Completed sessions stay listed for 10 minutes.

### F3.4 Local API
**Transports:**
- Unix socket `~/Library/Application Support/PulseNotch/pulse.sock` (preferred)
- HTTP `127.0.0.1:<port>`. The port and token are in `api.json` (mode 0600).

**Endpoints:**
| Method | Path | Purpose |
|---|---|---|
| `POST` | `/v1/sessions` | Create or update a session (upsert by `id`) |
| `DELETE` | `/v1/sessions/{id}` | End a session |
| `GET` | `/v1/sessions` | List active sessions |
| `GET` | `/v1/health` | Health check |

**Example:**
```bash
curl -s -X POST "http://127.0.0.1:$PORT/v1/sessions" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"id":"deploy-42","agent":"ci","status":"running","label":"Deploying staging..."}'
```
**CLI shortcut:** `pulsenotch-hook push --agent ci --status done --label "Deploy finished"`

**Security:** bearer token required for HTTP; any request with an `Origin` header is rejected; 8 KB body limit; 20 requests/s per agent; labels are plain text and never rendered as markup.

### F3.5 UI
- **Compact peek:** left wing shows the agent glyph. Right wing shows the status dot, plus a count badge if more than one agent is waiting.
- **Expanded card:** one row per session: agent glyph, project folder, label, model badge, status dot, elapsed time (`mm:ss`, then `h:mm`), and a **Jump** button.
- **Needs input:** the island pulses amber once. An optional sound is available (off by default).

### F3.6 Jump to Window
Resolution order:
1. If `tty` is known and the host is Terminal or iTerm2, use AppleScript to select the tab or session that owns that TTY.
2. If `app_bundle_id` and `cwd` are known for VS Code or Cursor, activate the app and open the folder with the `code` / `cursor` CLI, which focuses the existing window.
3. If `pid` is known, walk up the parent processes to the GUI app and activate it.
4. Otherwise, activate the most recent app for that agent.

Automation permission (Apple Events) is requested on first use for each terminal app.

### Acceptance Criteria
- [ ] A Claude Code permission prompt reaches the notch as "needs input" in under 1 s (p95).
- [ ] Jump selects the correct tab in Terminal and iTerm2 when 5+ tabs are open.
- [ ] Hook install and uninstall round-trips leave the config file byte-identical to the original.
- [ ] HTTP requests with no token, a wrong token or an `Origin` header are rejected with 401/403.
- [ ] 10 concurrent sessions render without dropped frames.
- [ ] Killing an agent process removes its session within 5 s.

### Edge Cases
- The same agent runs in several tabs: each gets its own session ID (derived from PID or TTY).
- An agent runs over SSH: the API still works if the user forwards the socket. Document this; no special support.
- PulseNotch isn't running: `pulsenotch-hook` exits 0 silently with a 200 ms timeout, so it never blocks the agent.

---

## F4 — System HUDs: Volume & Brightness
**Priority:** P1 · **Phase:** 1

### Overview
Notch-native HUDs for volume and brightness, which optionally replace the macOS system indicator.

### User Stories
- As a user, I want volume and brightness feedback at the notch, with exact percentages.
- As a user, I want the default macOS HUD hidden so I don't see two indicators.

### Behaviour
**Volume:**
- **Triggers:** volume and mute keys, and any change to the default output device's volume (AirPods, Control Center, apps). Detected with CoreAudio property listeners.
- **UI:** left wing shows an SF Symbol that changes with level: `speaker.slash.fill` (muted or 0), then `speaker.wave.1.fill` (1–33%), `speaker.wave.2.fill` (34–66%), `speaker.wave.3.fill` (67–100%). It uses symbol effects. The right side shows an elastic bar and `NN%` with `.contentTransition(.numericText())`.
- Shows the output device name (for example "AirPods Pro") for 1 s when the device changes.

**Brightness:**
- **Triggers:** brightness keys; ambient or manual changes on the built-in display.
- **UI:** `sun.min.fill` → `sun.max.fill`, with ray scale tied to the level, a bar and `NN%`.

**Shared:**
- **Edge bounce:** pressing at 0% or 100% triggers a 6 pt horizontal rubber-band nudge.
- **Auto-dismiss:** 1.5 s after the last change.
- **System HUD suppression** (optional, off by default): a `CGEventTap` catches media-key events, and PulseNotch applies the volume or brightness step itself (1/16 steps; Option+Shift gives 1/64 fine steps, matching macOS).

### Specs
- Suppression requires the Accessibility permission. Explain this before asking.
- If the event tap is disabled (`tapDisabledByTimeout` or `ByUserInput`), re-enable it immediately. After 3 failures within 60 s, turn suppression off and notify the user.
- Volume changes from Control Center can't be suppressed, so both HUDs may appear. Document this.
- External display brightness via DDC/CI is post-1.0.
- Ambient brightness has no change event, so poll at 1 Hz only while the brightness HUD is enabled and the display is awake.

### Acceptance Criteria
- [ ] Key press → HUD visible in under 50 ms.
- [ ] With suppression on, the macOS HUD never appears for key-driven changes.
- [ ] Volume steps match macOS exactly (16 steps, and 64 with modifiers).
- [ ] If the private brightness API is unavailable, the brightness HUD turns itself off and the system HUD is left alone.
- [ ] Holding the key keeps the HUD open; it dismisses 1.5 s after release.

---

## F5 — Power & Battery Telemetry

> Live-activity behaviour, visuals and motion for this feature: [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) (wins on conflict).
**Priority:** P1 · **Phase:** 1

### User Stories
- As a laptop user, I want a clear but gentle warning before my battery runs out.
- As a user, I want satisfying confirmation that charging started.

### Behaviour
| Event | Trigger | UI | Duration |
|---|---|---|---|
| **Low battery** | Crosses ≤20% on battery power | Amber pulsing battery outline, `18% • ~42m left` | 4 s, then an amber micro-dot |
| **Critical battery** | Crosses ≤10% | Red pulsing outline, `9% • ~14m left` | 6 s, then a red micro-dot |
| **Charging connected** | Switches to AC power | Magnetic "snap" spring, glowing green bolt, liquid-fill bar, `Charging • 64%` | 5 s, then it stays until unplugged and makes room for anything else that is live (Settings: Stay while charging) |
| **Fully charged** | Reaches 100% on AC (or the charge limit, if Optimized Charging holds it at 80%) | Green pulse, `Fully Charged • 100%` | 3 s |
| **Unplugged** | AC → battery | Brief `On Battery • 2h 10m` | 2 s |

### Specs
- Uses `IOPSNotificationCreateRunLoopSource`, with no polling.
- Time remaining comes from `IOPSGetTimeRemainingEstimate`. Show "Calculating…" while the estimate is unknown.
- Each threshold alert fires once per discharge cycle and resets when plugged in.
- Thresholds can be changed in Preferences.
- Not shown on desktop Macs (no internal battery).

### Acceptance Criteria
- [ ] The plug-in animation starts within 300 ms of connecting power.
- [ ] Hovering over the 20% and 10% thresholds does not cause repeated alerts.
- [ ] The micro-dot clears when power is connected.
- [ ] When charging is paused at 80% by Optimized Charging, "Fully Charged" shows the actual percentage.

---

## F6 — Now Playing Media (Best-Effort)

> Full spec, including **synced lyrics, Up Next and per-source capabilities**: [MUSIC.md](./MUSIC.md) (wins on conflict). Live-activity visuals: [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md).
**Priority:** P1 · **Phase:** 3

### User Stories
- As a user, I want to see and control what's playing without opening the music app.
- As a user, I want a subtle visual cue that music is playing.

### Behaviour
- **Compact:** left wing shows album art (rounded 6 pt). Right wing shows the visualiser bars. A **horizontal two-finger swipe** on the island skips to the next or previous track (F23); tapping the peek toggles play/pause.
- **Expanded:** album art (64 pt), title, artist, a scrubbable progress bar with elapsed and remaining time, Previous / Play-Pause / Next, and the source app icon. Clicking the art opens the source app.
- **Visualiser:** **simulated** by default (rhythmic bars animated while playing, tinted from the album art). Real audio-reactive bars may come later (see PRD Q5).

### Sources
| Source | Method | Support level |
|---|---|---|
| Spotify | MediaRemote adapter → AppleScript fallback | Supported |
| Apple Music | MediaRemote adapter → AppleScript fallback | Supported |
| Browsers (YouTube etc.) | MediaRemote adapter only | Best-effort |
| Other apps | MediaRemote adapter only | Best-effort |

### Specs
- If MediaRemote is unavailable, the module runs in **AppleScript-only mode** and Preferences shows a notice explaining the limits.
- Album art is downscaled to 128 px and cached (LRU, 20 items) to stay within the memory budget.
- The scrub bar sends the seek only when the drag ends.

### Acceptance Criteria
- [ ] Spotify and Apple Music: metadata, art, play/pause, next/previous and seek all work.
- [ ] A track change updates the UI within 1 s.
- [ ] If MediaRemote fails, there is no crash and the fallback starts automatically.
- [ ] While paused, the visualiser does not animate and uses no CPU.

---

## F7 — Calendar & Join Meeting
**Priority:** P2 · **Phase:** 4

### User Stories
- As a user, I want a quiet heads-up before meetings, and a one-click Join button.

### Behaviour
- **Expanded view:** shows the next event today: title, time, calendar colour dot, and a countdown (`In 12 min`).
- **Compact peek:** 2 minutes before the start (configurable), shows `Standup • 2m` and a Join button.
- **Join Meeting:** finds Zoom, Google Meet, Microsoft Teams and Webex links in the event's URL, location and notes fields. It opens native app URL schemes when the app is installed (`zoommtg://`, `msteams://`), otherwise the browser.
- All-day events are ignored. Declined events are hidden.
- The user chooses which calendars to include.

### Specs
- EventKit with `requestFullAccessToEvents()`. Refresh on `EKEventStoreChanged` and on a timer at the next event boundary. No fixed polling.

### Acceptance Criteria
- [ ] Join opens the correct meeting for Zoom, Meet, Teams and Webex test events.
- [ ] Countdown is accurate to within 1 minute; the peek appears at T-2 min (±5 s).
- [ ] With no calendar permission, the module shows an "Enable" call to action and never crashes.

---

## F8 — Preferences, Onboarding & Permissions
**Priority:** P0 · **Phase:** 1–4

### Onboarding (first launch)
1. **Welcome:** a short animated preview of the island.
2. **Pick modules:** toggles for Agents, HUDs, Battery, Media and Calendar. Agents and Battery are on by default.
3. **Permissions:** one window (Figma › Settings v2 · 10) lists the permissions the enabled modules need, each with a one-sentence reason. **Allow all** asks for them one after another (in-app prompts first, Accessibility last, detected automatically once switched on). Shown once; reopened from Settings › Privacy or `pulsenotch://setup`. A launch never prompts; builds keep the same signature (`make signing`, Developer ID for releases) so macOS keeps every answer.
4. **Agent setup:** detects installed agent CLIs and offers "Install hook".
5. **Done:** the island plays a demo "agent done" animation.

### Permissions Matrix
| Permission | Needed by | When requested |
|---|---|---|
| Accessibility | F4 HUD suppression; optional agent app detection | When suppression is turned on |
| Automation (Apple Events) | F3 Jump to Window (Terminal, iTerm2); F6 AppleScript fallback | First Jump, or first fallback use, per app |
| Calendars (Full Access) | F7 | When Calendar is enabled |
| Focus Status | F12 Focus-aware alerting | When "Respect Focus" is turned on |
| Automation (Apple Events) | F20 call-app detection (optional) | When heuristic detection is turned on |
| None | F9, F10, F11, F13, F14, F15, F17, F18, F19, F21, F22 | — |

### Preferences Window
> Full spec with every page, control and default, including **Appearance (theme)** and **Interaction**: [SETTINGS.md](./SETTINGS.md) (wins on conflict).

| Tab | Contents |
|---|---|
| **General** | Launch at login, display selection, hide in full screen, always show pill, camera-island anchoring (F24), gestures on/off (F23), Reduce Motion override |
| **Activities** | Category on/off (mirrors the quick menu, F29), priority order (drag to reorder), per-activity peek on/off, durations, Completed retention and archive (F28), Device Connected peek (F25) |
| **Agents** | Detected tools and hook install/remove, API port and token (copy / rotate), session timeout; Approve/Deny per-agent opt-in and timeout (F9); Live Activity Line on/off (F10); usage meter (F13); MCP server install (F15) |
| **Alerts** | Smart Alerting rules and escalation (F12), haptics (F19), sound pack and volume (F22), Away Mode (F21) |
| **Shortcuts & Keys** | Next-Waiting hotkey and Approve/Deny keys (F11), Keyboard Mode hotkey and key map (F27), reply delivery method (F26), Presenting-mode hotkey (F20), link to Shortcuts actions (F18) |
| **Developer** | Command Watcher and shell integration (F14), Integration Kit installers (F16) |
| **Stats** | Daily Summary and weekly view, reset stats (F17) |
| **System** | Volume and brightness HUD on/off, suppression toggle, battery thresholds |
| **Media** | Enable, visualiser style, allowed sources |
| **Calendar** | Calendars to include, lead time |
| **Privacy** | Opt-in crash reports, opt-in anonymous ping, privacy auto-hide during screen sharing (F20), "data stays local" statement |
| **About** | Version, check for updates (Sparkle), licence, acknowledgements |

### Menu Bar Menu
The menu bar menu has three items: Open Notch (Close Notch while it is open), Settings… and Quit PulseNotch. Everything else is in Settings.

### Acceptance Criteria
- [ ] No permission prompt appears before its module is enabled.
- [ ] Denying any permission turns off only the affected feature and shows a re-enable path.
- [ ] Every preference applies immediately, without a relaunch.


---

# Agent Workflow Features

> **Theme:** *Never alt-tab to babysit an agent again.* Since NotchNook Pro now covers agent basics, the moat is Tier 2 (F14–F18), which widens PulseNotch to the whole developer workflow, plus the keyboard-first features (F11, F27). Tier 1 (F9–F13) keeps agent handling at parity or better; Tier 3 (F19–F22) adds polish and trust.

---

## F9 — Approve / Deny from the Notch
**Priority:** P0 · **Phase:** 2 · **Tier:** 1

### Overview
When an agent asks for permission to run a tool, the island shows exactly what it wants to do, with **Approve** and **Deny** buttons. The user decides without leaving their current app. If they don't answer in time, the request falls back to the agent's own terminal prompt.

### User Stories
- As an Agent Wrangler, I want to approve a safe command like `npm test` from the notch, so the agent keeps going without me switching windows.
- As a cautious user, I want to see the **full** command before approving, so I never approve something I didn't read.
- As a user, if I ignore the request, I want the agent to ask in its terminal as usual, so nothing gets stuck.

### Behaviour
1. The agent fires a permission hook. `pulsenotch-hook approve` sends the request over the socket and **blocks**, waiting for a decision.
2. The island peeks in amber: `Claude Code wants to run Bash`. It auto-expands to the **approval card** if the user has turned on "Expand approvals automatically" (off by default; otherwise hover to expand).
3. **Approval card:**
   - Agent glyph, project folder, tool name
   - The full command or arguments in monospace, scrollable, with no truncation. File paths are shown relative to the project.
   - A **risk hint** for patterns like `rm -rf`, `sudo`, `curl … | sh`, `git push --force` and writes outside the project. Shown as a red label; it never blocks the user.
   - A **reply field** (F26) to send the agent an instruction instead of a plain yes/no.
   - Buttons, each with its keycap: **Deny** (default keyboard action) · **Allow** · **Open in Terminal** (Jump to Window)
4. **Arming delay:** Approve only becomes clickable 400 ms after the card appears, to prevent misclicks.
5. Once decided, the hook returns the decision in the agent's own format, and the card collapses with a ✓ or ✕.
6. **Timeout:** 60 s by default (adjustable from 15 to 300 s). On timeout, the hook returns "ask" and the normal terminal prompt appears. The island returns to a plain "needs input" state.

### Keyboard (only while the approval card is showing)
| Key | Action |
|---|---|
| ⌃⌥Return | Approve (after the arming delay) |
| ⌃⌥esc | Deny |
| ⌃⌥J | Open in Terminal |

*These are global shortcuts that are only registered while a card is visible, so plain Return and Esc keep working in the user's current app.*

### Supported Agents
| Agent | Mechanism | v1.0 |
|---|---|---|
| Claude Code | Permission / `PreToolUse` hook returning an allow or deny decision | ✅ |
| Cursor | Pre-execution hooks returning allow or deny | ✅ (if the hook supports a decision) |
| Codex CLI | `PermissionRequest` hook returning `decision.behavior` allow/deny; no decision = normal prompt | ✅ |
| Custom agents | Not available through the API (see Security) | ❌ |

*The exact hook names and response schemas must be checked against each tool's current documentation in Phase 2.*

### Security
- The local API has **no** endpoint that can approve. Decisions come only from a click or keypress in the PulseNotch UI.
- Each pending request has a random one-time ID. A decision is accepted only by the hook process that created that request.
- PulseNotch has no "approve all" and no auto-approve. "Always allow" is out of v1 scope (PRD Q7).
- Per-agent opt-in: Approve/Deny is off until the user enables it for that agent.
- Approvals are recorded only as counts in local stats (F17). Commands are never stored.

### Acceptance Criteria
- [ ] A Claude Code permission request appears in the notch in under 1 s and the decision reaches the agent in under 300 ms.
- [ ] Approve can't be triggered within 400 ms of the card appearing.
- [ ] On timeout, quitting PulseNotch, or a crash, the agent falls back to its terminal prompt within 1 s of the deadline. It is never stuck.
- [ ] The hook's configured timeout is always longer than PulseNotch's decision timeout; the installer enforces this.
- [ ] Commands of up to 10,000 characters display in full (scrollable).
- [ ] No HTTP or socket request can produce an "allow" decision.
- [ ] Several pending approvals queue one after another, with a "1 of 3" counter.

### Edge Cases
- The user answers in the terminal first: the card closes as "Resolved in terminal".
- Two agents request at once: they queue in arrival order, with an option to jump between them.
- The screen is locked: no card is shown; the request times out to the terminal (Away Mode, F21, can notify).

---

## F10 — Live Activity Line
**Priority:** P0 · **Phase:** 2 · **Tier:** 1

### Overview
Every agent row shows a live one-line description of what the agent is doing right now, taken from tool-use hooks. For example: `Editing src/auth.ts`, `Running npm test`, `Reading 4 files`, `Searching "TODO"`.

### User Stories
- As an Agent Wrangler, I want to know what each agent is doing, not just that it's "running", so I can tell when one is going off track.

### Behaviour
- Before each tool call, the hook sends `{tool, summary}`. PulseNotch turns it into a readable line:

| Tool type | Template |
|---|---|
| File edit or write | `Editing <relative path>` |
| File read | `Reading <file>` or `Reading N files` (grouped within 2 s) |
| Shell | `Running <first 40 chars of command>` |
| Search | `Searching "<pattern>"` |
| Web | `Fetching <domain>` |
| Sub-agent or task | `Delegating: <description>` |
| Unknown | `Using <tool name>` |

- Shown in the expanded row under the label. Optionally shown in the compact right wing when exactly one agent is running ("Show activity in peek", off by default).
- **Mini timeline:** clicking a row reveals the last 10 steps with relative times. They're kept in memory only and cleared when the session ends.
- Updates are throttled to at most 4 per second per agent, and text changes use a soft cross-fade.

### Acceptance Criteria
- [ ] The activity line updates within 500 ms of the tool call.
- [ ] Paths are shown relative to the project folder, and secrets that look like tokens (`sk-…`, `ghp_…`, `AKIA…`) are masked.
- [ ] Nothing from the timeline is written to disk.
- [ ] A burst of 50 tool calls in 1 s causes no dropped frames.

---

## F11 — "Next Waiting Agent" Hotkey
**Priority:** P0 (↑ from P1 in v1.3) · **Phase:** 2 · **Tier:** 1

### Overview
A global keyboard shortcut that jumps straight to the agent that has been waiting longest for input. Pressing it again moves to the next one.

### User Stories
- As a keyboard-driven developer, I want one shortcut that takes me to whichever agent needs me, without hunting through windows.

### Behaviour
- **Default:** ⌃⌥Space (rebindable; conflicts are detected when binding).
- **Order:** needs-input agents, longest-waiting first. If none are waiting, the most recently completed agent. If there are none of either, the island briefly shakes ("Nothing waiting").
- Activates the agent's window or tab using Jump to Window (F3.6).
- Pressing again within 3 s moves to the next waiting agent (a cycle).
- **⌃⌥⇧Space** opens the expanded island in **Keyboard Mode**, now a feature of its own: see [F27](#f27--keyboard-mode).

### Specs
- Registered with Carbon `RegisterEventHotKey`, so no Accessibility permission is needed.

### Acceptance Criteria
- [ ] The hotkey works from any app, including full-screen apps.
- [ ] Jumping lands on the correct terminal tab in 95%+ of attempts in Terminal and iTerm2.
- [ ] After keyboard mode closes, focus returns to the previously frontmost app.
- [ ] Conflicts with system or other apps' shortcuts are reported when binding.

---

## F12 — Smart Alerting
**Priority:** P0 (↑ from P1 in v1.3) · **Phase:** 2 · **Tier:** 1

### Overview
Rules that decide **whether and how loudly** to alert, so PulseNotch interrupts only when it's useful.

### User Stories
- As a user, I don't want the notch pulsing about an agent I'm already looking at.
- As a user, if an agent has waited 10 minutes, I want a stronger nudge.
- As a user in a Focus mode, I want only important alerts.

### Rules
| Rule | Default | Behaviour |
|---|---|---|
| **Frontmost suppression** | On | If the agent's host window (or tab, where it can be detected) is frontmost, the status updates silently, with no peek or pulse |
| **Escalation level 1** | 2 min waiting | Repeat the amber pulse, plus a haptic (F19) if enabled |
| **Escalation level 2** | 10 min waiting | Pulse + sound (F22) if enabled + Away Mode push (F21) if enabled |
| **Focus-aware** | Off | While a Focus is active, only needs-input alerts are shown; completions become silent dots |
| **Quiet hours** | Off | A time range where only needs-input alerts are shown |
| **Batching** | On | Several completions within 3 s are combined into one peek: "3 agents finished" |
| **Per-agent mute** | — | Mute an agent from its row's context menu (until the session ends, or for 1 h) |

### Specs
- Focus state comes from `INFocusStatusCenter` and needs the Focus Status permission.
- The frontmost check uses `NSWorkspace.frontmostApplication` plus PID ancestry. Tab-level checks use AppleScript for Terminal and iTerm2 when Automation is allowed.

### Acceptance Criteria
- [ ] With the agent's terminal tab frontmost, a "done" event causes no peek.
- [ ] Escalation timers reset when the agent leaves needs-input.
- [ ] Without the Focus Status permission, the Focus rule is shown as unavailable rather than failing silently.
- [ ] Five completions within 2 s produce exactly one batched peek.

---

## F13 — Usage & Rate-Limit Meter
**Priority:** P1 · **Phase:** 3 · **Tier:** 1

### Overview
Shows each agent's token usage and an estimate of when the current usage window resets, read from local session logs.

### User Stories
- As a heavy Claude Code user, I want to see how close I am to my usage limit and when it resets, so I can plan my work.

### Behaviour
- **Expanded view footer:** for each agent, a slim meter: `Claude Code · 1.2M tokens this window · resets in ~2h 14m`.
- **Optional compact indicator:** a small ring around the agent glyph that fills as usage grows. Turns amber at 80% of a user-set budget.
- **Budget:** the user can enter a token budget per window. PulseNotch has no way to read actual plan limits, so the percentage is shown only when a budget is set.
- **Data sources:** Claude Code session logs (`~/.claude/projects/**/*.jsonl`) and Codex session logs (`~/.codex/sessions`). *Formats must be checked; parsers are versioned.*
- Values are labelled **"estimate"**. The 5-hour window is inferred from the first message after an idle gap.

### Specs
- Watches the log directories with file-system events and parses incrementally from the last read position. No polling.
- Parsing runs on a low-priority background queue. Budget: under 0.5% CPU while active.

### Acceptance Criteria
- [ ] Token totals are within 2% of a reference script's totals over the same logs.
- [ ] Unknown log formats hide the meter, with a "format not recognised" note in Preferences, and never crash.
- [ ] Parsing a 500 MB log history at first launch completes in under 30 s on a background thread, with no UI impact.

---

## F14 — Command Watcher
**Priority:** P0 (↑ from P1) · **Phase:** 2 (↑ from 3) · **Tier:** 2

### Overview
Tracks any long-running terminal command in the notch, not just AI agents.

### User Stories
- As a developer, I want to start a 4-minute build, switch to something else, and have the notch tell me when it passes or fails.

### Behaviour
**Explicit wrapper:**
```bash
pn run cargo build --release
pn run -l "Integration tests" npm run test:e2e
```
- `pn run` runs the command in a pass-through PTY, so colours, prompts and Ctrl-C all behave normally. It reports start, end, exit code and duration.
- The session appears as a "shell" agent with a running ring and an elapsed timer.
- Exit code 0 → green "done" peek: `cargo build ✓ 4m 12s`.
- Non-zero → red error peek: `npm test ✕ exit 1 · 2m 03s`, treated as needs-input priority (PRD §6.1).

**Automatic shell integration (opt-in):**
- Installs `preexec`/`precmd` hooks for zsh, bash and fish.
- Any command running longer than the threshold (30 s by default) is tracked automatically.
- An ignore list skips interactive commands by default: `vim`, `nvim`, `less`, `man`, `ssh`, `top`, `htop`, `tmux`, `claude`, `codex` and similar.

### Specs
- `pn` is the same binary as `pulsenotch-hook`, under another name.
- If PulseNotch isn't running, the command runs unchanged and `pn` adds no output.
- Wrapper overhead is under 5 ms at start and has no effect on throughput.

### Acceptance Criteria
- [ ] Ctrl-C, Ctrl-Z, terminal resizing and colour output behave exactly as without `pn`.
- [ ] `pn run`'s exit code always equals the wrapped command's exit code.
- [ ] Shell integration can be installed and removed, leaving the rc files byte-identical after removal.
- [ ] Commands shorter than the threshold produce no notch activity.

---

## F15 — PulseNotch MCP Server
**Priority:** P0 (↑ from P1) · **Phase:** 2 (↑ from 3) · **Tier:** 2

### Overview
A bundled MCP server that lets any MCP-capable agent report its own status and progress with no hook setup.

### User Stories
- As an Automation Builder using an agent without hooks, I want it to update the notch itself.
- As a Claude Code user, I want the agent to post meaningful progress like "Step 3/5: migrating schema".

### Tools Exposed
| Tool | Parameters | Effect |
|---|---|---|
| `pulsenotch_set_status` | `status` (running / needs_input / done / error), `label?` | Updates this agent's session |
| `pulsenotch_progress` | `step`, `total?`, `label` | Shows a step counter (`3/5`) and a progress bar in the row |
| `pulsenotch_notify` | `message` (≤80 chars) | A one-off transient peek |

*There is deliberately no tool that can approve anything (see F9 Security).*

### Behaviour
- The binary is `pulsenotch-mcp` (stdio transport) and forwards calls to the local socket.
- One-click install from Preferences → Agents (for example by running the agent's own "add MCP server" command, after showing the user the exact command).
- Session identity: the agent name comes from the MCP client info, and the session is matched to the parent PID.

### Acceptance Criteria
- [ ] Works with Claude Code as a stdio MCP server.
- [ ] A tool call shows up in the notch in under 500 ms.
- [ ] If PulseNotch isn't running, tool calls return success with a "PulseNotch not running" note and never error the agent.
- [ ] Rate-limited to the same 20 requests/s per agent as the API.

---

## F16 — Integration Kit
**Priority:** P2 · **Phase:** Post-1.0 · **Tier:** 2 · *The GitHub Actions watcher is pulled forward to **P1, Phase 3** (CI peek in the design).*

### Overview
Ready-made integrations for the developer tools around the agents.

### Components
| Integration | What it reports | How |
|---|---|---|
| **VS Code / Cursor extension** | Task and build finished, test run results, debug session stopped at a breakpoint; precise "Jump to Window" for the integrated terminal | Extension sends to the local socket |
| **GitHub Actions watcher** | Workflow runs for the current repo and branch: queued → running → ✓/✕ | Uses the user's own `gh` CLI; polls every 30 s **only while a run is in progress**; opt-in |
| **Xcode** | Build succeeded or failed, test results | A Behaviors script calling `pn push` (installable from Preferences) |
| **Generic recipes** | Docker builds, Makefile targets, deploy scripts | Documented `pn push` snippets |

### Acceptance Criteria
- [ ] The VS Code extension's Jump focuses the exact integrated-terminal instance.
- [ ] The GitHub watcher stops polling within 1 minute after the run finishes, and does nothing if `gh` isn't authenticated.
- [ ] Every integration can be removed from Preferences.

---

## F17 — Daily Summary & Local Stats
**Priority:** P2 · **Phase:** Post-1.0 · **Tier:** 2

### Overview
A short, satisfying summary of the agents' work, stored only on this Mac.

### Behaviour
- **Expanded-view footer** (today): `Agents ran 3h 12m · waited on you 24m · 14 tasks done`.
- **End-of-day peek** (optional, default 6 pm, shown only if there was agent activity): a 5 s summary.
- **Preferences → Stats:** a weekly bar chart of agent run time against waiting time, the top projects, approvals made (count only), and the median response time to needs-input.
- **Insight line:** for example "You responded to agents 30% faster this week."

### Specs
- A local SQLite database at `~/Library/Application Support/PulseNotch/stats.sqlite`. It stores **only** timestamps, durations, agent type, project folder name and counts. No labels, commands or file paths.
- Kept for 90 days by default; "Reset stats" deletes everything.

### Acceptance Criteria
- [ ] No network call is ever made by the stats code.
- [ ] The database never contains command text or labels (checked by an automated test).
- [ ] The summary numbers match the raw session durations to within 1 minute.

---

## F18 — Shortcuts Support (App Intents)
**Priority:** P2 · **Phase:** Post-1.0 · **Tier:** 2

### Overview
PulseNotch actions in Apple Shortcuts, Spotlight and Siri.

### Intents
| Intent | Parameters | Result |
|---|---|---|
| Push Status | agent, status, label | Creates or updates a session |
| Jump to Next Waiting Agent | — | Same as F11 |
| Get Active Sessions | filter by status | A list of sessions (for automations) |
| Pause Island | duration | Hides the island temporarily |
| Toggle Presenting Mode | on/off | F20 |
| Get Today's Summary | — | F17 numbers as text |

*There is deliberately no "Approve" intent.*

### Acceptance Criteria
- [ ] All intents appear in the Shortcuts app and run without opening any window.
- [ ] Intents work from Spotlight and Siri on macOS 14+.

---

## F19 — Trackpad Haptic Feedback
**Priority:** P3 · **Phase:** Post-1.0 (quick win) · **Tier:** 3

### Behaviour
- A single subtle haptic tap when an agent enters needs-input, and on F12 escalation level 1.
- An optional soft double-tap when an approval (F9) is confirmed.
- Uses `NSHapticFeedbackManager.defaultPerformer` with the `.generic` pattern.
- Haptics can only be felt while a finger is resting on a Force Touch trackpad. Preferences says so.
- Off by default; one toggle in Preferences → Alerts.

### Acceptance Criteria
- [ ] Never fires more than once every 2 s.
- [ ] Respects Focus and Quiet Hours rules (F12).

---

## F20 — Privacy Auto-Hide (Screen Sharing)
**Priority:** P3 · **Phase:** Post-1.0 (spike first) · **Tier:** 3

### Overview
Keeps agent labels, commands, track names and meeting titles from showing up on screen shares and recordings.

### Behaviour (layered)
1. **Capture exclusion:** the island window uses `sharingType = .none`, so it doesn't appear in screenshots, recordings or shared screens. *A spike must confirm whether current macOS versions still respect this for ScreenCaptureKit-based capture.*
2. **Heuristic detection:** while a known call app is sharing its screen (Zoom, Teams, Meet in a browser, FaceTime), switch to **Presenting mode**.
3. **Manual toggle:** in Settings and the island quick menu, with a hotkey (default ⌃⌥P) and a Shortcuts intent.

### Presenting mode
- The island still works, but **content is redacted**: labels show as `Agent · running`, commands as `••••`, media as "Now Playing".
- A small eye-slash glyph shows in the left wing.

### Acceptance Criteria
- [ ] The manual toggle redacts all text in under 100 ms.
- [ ] If capture exclusion is found not to work on a macOS version, Preferences says so clearly and heuristic or manual mode is suggested.

---

## F21 — Away Mode (Push to Phone)
**Priority:** P3 · **Phase:** Post-1.0 · **Tier:** 3

### Overview
When the user is away from the Mac and an agent is waiting, a push notification goes to their phone.

### Behaviour
- **Trigger:** an agent enters needs-input or error, **and** the user has been idle for at least N minutes (default 5) or the screen is locked.
- **Providers:** ntfy (public or self-hosted topic) or Pushover (user key). These are user-configured; PulseNotch runs no server.
- **Default payload:** `PulseNotch: an agent needs your input`, with no labels or commands. "Include agent name and label" is a separate opt-in.
- **Rate limit:** at most 1 push per agent per 10 min, and 6 per hour overall.
- A "Send test notification" button is in Preferences.

### Specs
- Idle time comes from `CGEventSourceSecondsSinceLastEventType`. Lock state comes from the `com.apple.screenIsLocked` / `com.apple.screenIsUnlocked` distributed notifications.
- Credentials are stored in the Keychain.
- Off by default. This is one of only a few opt-in network features (PRD §7 Privacy).

### Acceptance Criteria
- [ ] No push is sent while the user is active at the Mac.
- [ ] The default payload contains no project name, label or command.
- [ ] Network failures are retried at most twice and never block the UI.

---

## F22 — Sound Pack
**Priority:** P3 · **Phase:** Post-1.0 (quick win) · **Tier:** 3

### Behaviour
- Three short, distinct, tasteful sounds (each under 0.6 s, under 50 KB AIFF):

| Event | Character |
|---|---|
| Needs input | Soft two-note rising chime |
| Done | Single warm "tock" |
| Error | Low muted double-tone |

- A volume slider (independent of system volume, scaled to it), a per-event on/off, and a preview button.
- Silent when the system output is muted, during a Focus (if F12 Focus-aware is on), in Quiet Hours, and in Presenting mode (F20).
- Off by default.

### Acceptance Criteria
- [ ] Sounds play within 50 ms of the event.
- [ ] Never more than one sound every 2 s; simultaneous events play only the highest-priority sound.

---

# Interaction & Parity Features (v1.3)

> Patterns proven by NotchNook and Alcove (see [BLUEPRINT.md](./BLUEPRINT.md) §3), adapted to PulseNotch's four pillars: whole dev workflow, keyboard-first, open, calm. Every state below is drawn on the Figma **Screens** page.

---

## F23 — Gestures & Hover Pre-Pulse
**Priority:** P1 · **Phase:** 1

### Overview
Trackpad gestures as a second way to drive the island, plus a small "pre-pulse" that shows the island noticed the pointer before it fully expands.

### User Stories
- As a trackpad user, I want to swipe down on the notch to open it, without waiting for the hover delay.
- As a music listener, I want to swipe sideways on the island to change tracks.

### Behaviour
| Gesture (pointer over the island) | Action |
|---|---|
| Pointer enters the notch region | **Pre-pulse:** shell grows ~4 pt down / ~6 pt sideways (spring response 0.2), then expands normally after 120 ms |
| Two-finger swipe down | Expand immediately |
| Two-finger swipe up (expanded) | Collapse |
| Horizontal two-finger swipe on the media peek | Next / previous track (F6) |
| Horizontal swipe on an agent peek | Cycle through waiting sessions (same order as F11) |

- Gestures are read from `scrollWheel` events (`phase` / `momentumPhase`) delivered to the panel while the pointer is over it. No global event monitor.
- A gesture needs ≥24 pt of travel to fire; momentum scrolling never triggers a second action.

### Acceptance Criteria
- [ ] Gestures never fire when the pointer is outside the island.
- [ ] Scrolling in the app beneath the menu bar is never captured.
- [ ] With Reduce Motion on, the pre-pulse is replaced by a 100 ms brightness change.

---

## F24 — Camera-Island Anchoring
**Priority:** P1 · **Phase:** 1

### Overview
On the newest MacBook Pros (PROLED XDR) with Apple's camera island, PulseNotch **grows out of the camera island** instead of fighting it. Answers PRD Q3.

### Behaviour
- Detect the camera-island geometry from `safeAreaInsets` and the auxiliary top areas. The idle shell matches the island exactly (radius 15, fully rounded).
- Compact peeks extend the island sideways along the camera line; the expanded island drops down from it, keeping its top corners rounded to the island shape.
- Any Apple Live Activity takes precedence on its own side: PulseNotch moves its peek to the free wing or into the indicator dots.
- On classic notched Macs the shell uses the notch; with no notch, the floating pill (F1).

### Acceptance Criteria
- [ ] Idle shell matches the camera island to within 1 pt on supported models (to be checked on hardware).
- [ ] Never overlaps an active Apple Live Activity.

---

## F25 — Device Connected Peek
**Priority:** P2 · **Phase:** 3

### Overview
When Bluetooth audio (AirPods, headphones, speakers) connects, the island briefly shows the device name and battery.

### Behaviour
- Transient peek for 3 s at arbitration priority 6: left wing device icon, right wing name + battery % (green; amber ≤20%).
- Expanded section: per-bud and case battery where reported, and an **output switcher** listing the current CoreAudio output devices.
- Sources: `IOBluetooth` connection notifications and CoreAudio default-output changes. Battery is best-effort: hidden when the device doesn't report it.

### Acceptance Criteria
- [ ] The peek appears within 1 s of the device becoming the audio output.
- [ ] No Bluetooth permission prompt unless the module is enabled.

---

## F26 — Reply to Agent
**Priority:** P1 · **Phase:** 2

### Overview
Answer an agent's question, or give an instruction instead of a plain Allow/Deny, without leaving your current app.

### User Stories
- As an Agent Wrangler, when an agent asks "staging or production?", I want to answer from the notch.
- As a user, I want to deny a command **and** say what to do instead, in one step.

### Behaviour
- **Question card:** the agent's question, up to 3 numbered **quick replies** (press 1–3) when the agent offers options, and a free-text reply field.
- **Approval card (F9):** the reply field is under the command; submitting text sends "deny + instruction".
- **Delivery:** through the hook response where the agent supports a message; otherwise typed into the agent's terminal session via iTerm2/Terminal scripting (Automation permission, asked only when first used).
- The card shows **"Sent"** only after the agent acknowledges (next hook event or terminal echo); otherwise "Couldn't deliver — Open in Terminal".
- The reply field is the only control besides Keyboard Mode that takes key focus; esc or sending hands focus back.

### Acceptance Criteria
- [ ] Replies reach Claude Code in under 500 ms where its hook supports a message.
- [ ] Reply text is never logged or stored.
- [ ] Focus always returns to the previously frontmost app after sending or cancelling.

---

## F27 — Keyboard Mode
**Priority:** P0 · **Phase:** 2

### Overview
Drive the whole expanded island from the keyboard. This is PulseNotch's signature: NotchNook and Alcove are mouse- and trackpad-driven.

### Behaviour
- **Enter:** ⌃⌥⇧Space (rebindable), or press any key while the island is hovered. The island expands, becomes key temporarily, and the most urgent row is selected (violet focus ring).
- **Footer** switches from the daily summary to live key hints.

| Key | Action |
|---|---|
| ↑ / ↓ | Move selection (wraps) |
| ↩ | Jump to the selected session's window (F3.6) |
| A | Allow the selected permission request (F9 rules: 400 ms arming, full command visible) |
| D | Deny |
| R | Focus the reply field (F26) |
| 1–3 | Pick a quick reply on a question card |
| ⌫ | Archive the selected completed session (F28) |
| ⌃1 … ⌃9 | Jump straight to the session with that number (shown as a keycap on each row) |
| esc | Leave Keyboard Mode and hand focus back |

- Leaves automatically after 10 s with no key press.

### Acceptance Criteria
- [ ] Every action in the expanded island is reachable without a mouse.
- [ ] Focus returns to the previously frontmost app on every exit path (esc, timeout, Jump, app switch).
- [ ] VoiceOver announces the selected row and its status.

---

## F28 — Session Groups & Archive
**Priority:** P1 · **Phase:** 2

### Overview
The expanded island groups sessions (agents, `pn run` commands, CI runs) into **Needs you**, **Running** and **Completed**, so the urgent work is always at the top.

### Behaviour
- Group headers use the Overline style with a count. **Completed** collapses to its header after 3 items and offers **Archive all**.
- Completed sessions stay for 30 min by default (5 min to "until archived"); archived sessions move to the Daily Summary (F17) as counts only.
- Each row: agent glyph (progress ring + attention badge), project, model badge (mono), Live Activity Line (F10), elapsed time, and its ⌃N keycap.

### Acceptance Criteria
- [ ] A session moves between groups within 250 ms of a status change, with a soft reorder animation.
- [ ] Archive is undoable for 5 s.

---

## F29 — Island Quick Menu & Category Toggles
**Priority:** P1 · **Phase:** 1

### Overview
Right-click (or two-finger click) the island for a small menu of common settings, instead of digging into Preferences (fixes a frequent Alcove complaint).

### Behaviour
- **Quick menu:** Pause alerts for 1 h · Presenting mode (F20) · Keyboard Mode · per-category toggles (Agents, Commands, CI, Media, Battery, Calendar, HUDs, Devices) · Preferences… · Quit.
- **Category toggles** switch an activity type off entirely (no peek, no dot, no expanded section) and mirror the toggles in Preferences → Activities.
- The menu is a standard `NSMenu`, so it is keyboard- and VoiceOver-accessible.

### Acceptance Criteria
- [ ] The menu opens in under 100 ms and never activates PulseNotch.
- [ ] Turning a category off takes effect immediately and persists across launches.

---

## F30 — Module Tabs & Glass Island (v3 layout)
**Priority:** P0 · **Phase:** 1 (shell) / per-module phases for content

### Overview
The expanded island shows **one module at a time** instead of one long stacked list. A floating tab bar 12 pt below the island switches modules. Each module is designed for its content: a checklist for agents, a transport for media, a month view for calendar.

### Modules (tab order)
| Tab | Icon | Content | Feature refs |
|---|---|---|---|
| **Home** | house | One glass tile per module; the urgent one outlined in amber | F2 |
| **Agents** | sparkles | **Progress** view: agent tile + name + project, step checklist (Step Row), and on the right a Permission Card (F9) or Reply Card (F26). **Usage** view: rings per agent (F13). Toggles in the module header | F3, F9, F10, F13, F26, F28 |
| **Commands** | terminal | `pn run` commands and CI runs as glass rows with progress bars; failures outlined in red with Log / Re-run | F14, F16 |
| **Media** | play | Now Playing player; the output button reveals the Output list | F6, F25 |
| **Calendar** | calendar | Agenda (calendar-tinted cards, Join) on the left, month grid on the right; + adds an event, ↗ opens Calendar | F7 |

### Behaviour
- Opening the island lands on the **most relevant module**: Agents if anything needs you, otherwise the last module used, otherwise Home.
- Tabs: click, ⌃⌥1–5, or a two-finger horizontal swipe on the tab bar. The active tab shows its label in a glass capsule; the others are icon-only. A blue count badge marks unseen items.
- The island resizes to each module's content with the expand spring; the tab bar follows it.
- **Live activities (compact)** keep using the wings around the camera; a permission request becomes a one-line card with Deny / Allow (no expansion needed).
- Reduce Transparency → Solid surface (pure black, no blur).

### Acceptance Criteria
- [ ] Switching modules animates in under 250 ms and never takes keyboard focus.
- [ ] The tab bar never overlaps the island and stays centred under it on every display size.
- [ ] With Reduce Transparency on, no blur or translucency is used.
- [ ] Every module is reachable from the keyboard (⌃⌥1–5, and arrows in Keyboard Mode).
