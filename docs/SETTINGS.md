# PulseNotch — Settings Specification

| | |
|---|---|
| **Version** | 1.0 (Draft) |
| **Expands** | [FEATURES.md](./FEATURES.md) F8 (Preferences window), F29 (quick menu); collects the settings listed in [AGENTS.md](./AGENTS.md), [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) §7 and [MUSIC.md](./MUSIC.md) §9. This file wins on conflict for layout and defaults. |
| **Design** | Figma → *Settings* page: Settings Kit, screens S01–S17 (S02b = light mode) |
| **Date** | 31 Dec 2026 |

---

## 1. Principles

1. **Works without opening Settings.** Every default is safe and useful. Settings is for tuning, not setup (setup is onboarding, F8).
2. **Changes apply at once.** No Save or Apply button. Appearance changes show live on the real island and in the preview on that page.
3. **Say what a setting does in one line.** Every row with a non-obvious effect has a one-line description underneath.
4. **Privacy settings default to off.** Anything that sends data off the Mac (crash reports, usage counts, Away Mode, lyrics lookups) is off until the user turns it on.
5. **One place per setting.** A setting lives on exactly one page. Other pages link to it ("Low and full warnings are set in Live Activities").
6. **Native look.** A standard macOS settings window: sidebar with coloured category icons, grouped rounded sections, standard switches, pop-up buttons, segmented controls and sliders. It follows the system accent colour and light/dark appearance unless the user overrides them.

---

## 2. Window

- **Size:** 860 × 640 pt by default, resizable taller. Sidebar 224 pt.
- **Opens from:** the menu bar icon → Settings… (⌘,), the island quick menu, or `pulsenotch://settings/<page>`.
- **Sidebar:**
  - traffic lights
  - search field
  - an app header (icon, "PulseNotch", version)
  - the page list in four groups:

| Group | Pages |
|---|---|
| App | General · Appearance · Interaction |
| What shows | Activities · Live Activities · Music · Agents · Calendar · Battery & HUDs |
| How you're told | Alerts & Sounds · Keyboard & Shortcuts |
| Trust & info | Privacy · Developer · Stats · About |

- **Toolbar:** back/forward arrows and the page title.
- **Rows:** label plus optional one-line description on the left; one control on the right. Dimmed rows mean "depends on the switch above".
- **Search (S16):**
  - matches row labels, descriptions and synonyms (e.g. "theme" → Appearance, "dark" → Settings window).
  - Non-matching pages dim in the sidebar.
  - Return opens the first result, scrolls to the row and flashes it for 1.2 s.

---

## 3. Pages and defaults

### S01 General
| Setting | Control | Default |
|---|---|---|
| Launch PulseNotch at login | Switch | On |
| Show menu bar icon | Switch | On (when off, right-click the island opens Settings) |
| Check for updates automatically | Switch + Check Now | On |
| Show the island on | Pop-up: Built-in display · Main display · All displays · Display with the pointer | Built-in |
| On displays without a notch | Segmented: Pill · Hide | Pill |
| Hide in full-screen apps | Switch | Off |
| Hug the camera island (F24) | Switch | On |
| Pause the island | Pop-up: Not paused · 15 min · 1 hour · Until tomorrow | Not paused (permission requests still show) |
| Presenting mode (F20) | Switch | Off |
| Language | Pop-up | System |
| Settings file | Export… / Import… (JSON, no secrets) | — |
| Restore defaults | Button + confirm (keeps hooks and connected sources) | — |

### S02 Appearance (theme)
| Setting | Control | Default |
|---|---|---|
| Live preview | The island as it will look, using the current song or agent | — |
| Island style | Cards: **Black** (blends into the notch) · **Glass** (translucent, background blur) · **Tinted** (dark tint from the album art or agent brand colour) | Black |
| Accent colour | Multicolour (follows macOS) · Blue · Purple · Pink · Red · Orange · Yellow · Green · Graphite | Multicolour |
| Settings window | Segmented: Auto · Light · Dark | Auto |
| Status colours | Read-only: Needs you amber, Running blue, Done green, Failed red (never themed, so meaning is stable) | — |
| Size | Cards: Minimal · Compact · Standard · Large (470 pt × 84 % / 560 × 92 % / 632 × 100 % / 720 × 110 %), plus Width (440–760 pt) and Height (80–115 % of each tab's own height) sliders, which switch to Custom. Content scales with the size, banners get narrower or wider too, and the closed island always matches the notch. Changing it opens the real island for a moment | Standard |
| Corner roundness | Slider | 62 % |
| Text size | Slider (90–130 %) | 100 % |
| Album-art glow | Switch | On |
| Edge glow when something needs you | Switch | On |
| Shadow under the island | Switch | On |
| Animation style | Segmented: **Lively** (bouncy springs) · **Calm** (no overshoot) · **Minimal** (fades only) | Lively |
| Animation speed | Slider (0.75×–1.5×) | 1× |
| Follow macOS Reduce Motion | Switch | On (forces Minimal) |

Rules:
- The **Black** island is pure `#000` so it merges with the physical notch. Glass and Tinted are never used for the compact island directly around the camera; the compact area stays black in every style.
- **Tinted** takes the dominant dark colour of the album art (music) or the agent's brand colour (agents), clamped to ≤ 35 % lightness so white text keeps ≥ 4.5:1 contrast.
- The accent colour affects buttons, switches, progress and selection only.

### S03 Interaction
| Setting | Control | Default |
|---|---|---|
| Open the island by | Segmented: Hovering · Clicking | Hovering |
| Hover shows (`interaction.hoverShows`) | Segmented: Strip · Whole island. The strip has the song and today's AI usage; a click opens Media or Agents › Usage. With no usage to show, the island opens as before | Strip |
| Hover delay | Slider 0–1000 ms | 150 ms |
| Close after the pointer leaves | Slider 0–1500 ms | 400 ms |
| Hover pre-pulse (F23) | Switch | On |
| Open a peek when you hover it | Switch | On |
| Swipe down on the notch to open / swipe up to close | Switches | On |
| Two-finger swipe sideways to skip tracks | Switch | On |
| Two-finger click for the quick menu | Switch | On |
| Scroll on the island to change volume | Switch | Off |
| Haptic feedback (F19) | Switch | Off |
| Hold to confirm risky actions | Switch | Off (the double Allow for destructive commands is always on) |
| Drop files on the notch / open when dragging near it | Switches | On |
| Keep files on the shelf for | Pop-up: 1 hour · 1 day · 1 week · Until removed | 1 day |
| Keyboard Mode (F27) | Shortcut | ⌃⌥K |
| Close the island with Esc | Switch | On |

### S04 Activities
- **Show in the island:** switches with category icons for Agents, Commands & CI, Music, Devices & connections, Battery & HUDs and Calendar. These mirror the quick menu (F29).
- **Priority:**
  - A drag-to-reorder list: Needs you (always first, locked) → Failed → Calls & meetings → Devices → Finished → Music → Battery → Commands.
  - While dragging, the row lifts with a shadow and an accent outline.
- **Timing:**
  - Peek duration: Short 2 s · Normal 4 s · Long 6 s.
  - Keep finished sessions: 1 hour.
  - Merge finishes within 3 s: On.

### S05 Live Activities
- **Per activity:** Peek · Silent · Off. The activities are AirPods & headphones, Other Bluetooth, AirPlay, AirDrop, Charging (Silent), Battery low & full, Focus changes (Silent), and Song identified.
- **Battery levels:**
  - Low at 20 %.
  - Critical at 10 %, with a red edge glow.
  - Fully-charged notice: On.
- **Behaviour:**
  - Play sounds: Off.
  - Show over full-screen apps: Off.
  - Respect Focus: On.
- **Hidden devices:** each has a **Show again** button.

### S06 Music
Defaults as in MUSIC.md §9. Sources are shown with their official logos (Source Tile):
- **Apple Music:** status plus Manage.
- **Spotify:** **Add key**, for the bring-your-own-key Up Next.
- **YouTube Music:** Connect app.
- **Everything else:** globe icon, Automatic.

Lyrics rows stay dimmed until **Show lyrics** is on.

### S07 Agents
- **Per agent:**
  - Each row has a segmented control: Off · Observe · Decide.
  - Decide is shown only where the agent supports answering (AGENTS.md §3.1).
  - Each agent shows its Agent Tile logo and its hook status.
  - Agents found but not set up show **Set up…**.
- **Usage:**
  - Count today's tokens and spend (`agents.dailyUsage`): On. Reads only token counts from Claude Code's and Codex's own logs.
  - Claude Code's limits: **Show limits…** / **Remove**, with a diff preview (status line relay, AGENTS.md §12).
- **Approvals:**
  - Decision timeout: 15–300 s, default 60 s.
  - "Risky commands need a second Allow" is shown as *Always on*, not a switch.
  - Deny with a reason: On.
- **In the island:**
  - Live step line: On.
  - Usage rings: On.
  - Plan progress ring: On.
- **Local API & checks:**
  - port
  - token (masked; Copy, Rotate)
  - Run checks, with a result chip.

### S08 Calendar
- **Calendars:** a checkbox per calendar, with its colour.
- **Next meeting:**
  - Show the next meeting: 10 minutes before.
  - Join button: On.
  - Ignore all-day events: On.
  - Ignore declined events: On.
  - Hide the island during calls and screen sharing: On.

### S09 Battery & HUDs
- **HUDs (need Accessibility):**
  - Volume, brightness and keyboard backlight switches.
  - HUD style: Bar · Ring · Number.
  - Accessibility status, with Open System Settings.
- **Battery:**
  - Show battery in the island: Always · When low · Never. Default: When low.
  - Stay while charging: On. The level stays in the notch until the Mac is unplugged; agents, commands and music come first.
  - Show percentage: On.
  - Charging animation: On.
  - Show connected devices' batteries: On.

### S10 Alerts & Sounds
- **Smart alerting (F12):**
  - Quiet when the agent's window is in front: On.
  - Respect Focus: On.
  - Remind about unanswered requests: After 2 minutes.
  - Merge finishes: On.
- **Sounds (F22):**
  - Play sounds: On.
  - Sound set: Soft.
  - Volume: 45 %.
  - Each event (Needs you, Finished, Failed) has its own sound and a Play preview.
- **Away Mode (F21):**
  - Off.
  - Service: ntfy or Pushover.
  - Include agent name: Off.
  - Send test notification.
  - The rows are dimmed until Away Mode is turned on.

### S11 Keyboard & Shortcuts
- **Anywhere:**

  | Action | Shortcut |
  |---|---|
  | Open or close the island | ⌃⌥N |
  | Next agent waiting | ⌃⌥Space |
  | Keyboard Mode | ⌃⌥K |
  | Presenting mode | ⌃⌥P |
  | Pause for 1 hour | none (record one) |

- **Permission card:**

  | Action | Shortcut |
  |---|---|
  | Allow | ⌘↩ (after the 400 ms arming delay) |
  | Deny | ⌘⌫ |
  | Answer in the terminal | ⌘T |
  | Previous / next request | ↑ ↓ |

- **While open:**

  | Action | Shortcut |
  |---|---|
  | Play/pause | Space |
  | Previous / next track | ← → |
  | Lyrics | L |
  | Switch tab | ⌘1–5 |

- **Recording a shortcut:** click a shortcut, and the field turns accent-coloured with "Press new shortcut…". Esc cancels and ⌫ clears it.
- **Conflicts:** a clash with macOS or another app shows an amber chip naming the other app, for example "Used by Raycast".

### S12 Privacy
- **Statement card:** "Everything stays on this Mac".
- **Screen:**
  - Hide content while sharing your screen: On.
  - Presenting mode: Off.
- **Data:**
  - Send crash reports: Off.
  - Send anonymous usage counts: Off. Before turning it on, the user sees the exact payload.
  - Clear agent history.
- **Permissions:** each permission shows Allowed or Not asked yet, with **Allow…**. A permission is requested only by the feature that needs it.

### S13 Developer
- **Command Watcher (F14):**
  - Automatic tracking: Off.
  - Shell.
  - Minimum duration: 10 s.
  - `pn` CLI status.
- **Integrations (F16):**
  - GitHub Actions
  - Xcode builds
  - MCP server (F15)

  Each can be installed or removed, with a byte-identical restore.
- **Diagnostics:**
  - Debug logging: Off, and never logs commands.
  - Simulate a session (`pn simulate` scenarios).
  - Show logs in Finder.

### S14 Stats (F17)
- **This week:** a bar chart of agent time per day, with waiting time stacked in amber.
- **Totals:**
  - Agent time
  - Waiting for you
  - Median time to answer
  - Requests answered from the notch
  - Top project
- **Daily summary:** a time to show it (6:00 PM) and an on/off switch.
- **Reset stats.**
- **Privacy:** all counts are local.

### S15 About
- **App:** icon, version, Check for Updates and Release Notes.
- **Update channel:** Stable · Beta.
- **Install updates automatically:** On.
- **More:** Licence, Help & feedback, Acknowledgements (Hugeicons, Simple Icons, mediaremote-adapter, Sparkle).

### S17 Island quick menu (F29)
The user opens it by right-clicking (or two-finger clicking) the island. It contains:
- Pause alerts for 1 hour, Presenting mode and Keyboard Mode.
- **Show in the island:** category toggles with icons, the same switches as S04.
- Show the island on ›, Settings… (⌘,) and Quit (⌘Q).

---

## 4. Interactions

- **Switch:**
  - Flips with a 150 ms spring.
  - The new setting applies on release.
  - VoiceOver reads "on/off".
- **Segmented controls:** the selected segment slides with a 200 ms spring.
- **Sliders:**
  - Show the value live, e.g. "150 ms".
  - Snap to ticks when ⇧ is held.
  - Hover delay and Close delay preview by pulsing the real island as you drag.
- **Dependent rows:** dim to 40 % and become non-interactive. The parent's description says what turns them on.
- **Destructive buttons** (Restore defaults, Reset stats, Clear history) ask for confirmation in a sheet, with the destructive button on the right.
- **Deep links:** `pulsenotch://settings/<page>#<row-id>` opens the page and flashes the row. Alerts and the island use these, e.g. "Battery settings" opens S05 at the battery row.
- **Keyboard:**
  - ⌘F focuses search.
  - ↑/↓ moves through sidebar pages.
  - ⌘[ / ⌘] go back and forward.
  - Tab moves between controls.

---

## 5. Storage

- **Where settings live:** settings are stored in `UserDefaults` (suite `app.pulsenotch`), keyed by row id (e.g. `appearance.islandStyle`).
- **Secrets:** the API token, the Spotify client ID and refresh token, and companion-app tokens are stored in the Keychain, never in the export file.
- **Export:** writes JSON with a `schemaVersion`. Import shows a diff of what will change before it applies anything.
- **Migrations:** run on launch. Unknown keys are kept so that a downgrade does not lose settings.

---

## 6. Acceptance criteria

- [ ] Every setting in §3 exists, with the listed default, on exactly one page.
- [ ] Changes take effect within 100 ms, with no Save button.
- [ ] The Appearance preview matches the real island pixel for pixel, for every style, size and accent.
- [ ] Glass and Tinted keep white text at ≥ 4.5:1 contrast on any album art.
- [ ] With Reduce Motion on, no spring overshoot is visible anywhere in the app.
- [ ] Search finds every row by its label or a listed synonym, and Return jumps to it and flashes it.
- [ ] Turning a category off in the quick menu updates S04 immediately, and the reverse.
- [ ] Everything that can send data off the Mac is off on a fresh install.
- [ ] Export → Import on a clean Mac reproduces the setup without any secrets in the file.
- [ ] The whole window works with VoiceOver and keyboard only.

---

## 7. Design coverage (Figma → *Settings*)

| Frame | Page |
|---|---|
| Settings Kit | 27 glyphs (Hugeicons free), 15 coloured category icons, Switch and Checkbox (Dark/Light × On/Off) |
| S01 | General |
| S02 / S02b | Appearance, dark and light (live preview, island style cards, accent, size, motion) |
| S03 | Interaction |
| S04 | Activities (category switches, drag-to-reorder priority, row being dragged) |
| S05 | Live Activities |
| S06 | Music (service logos) |
| S07 | Agents (agent logos, Off/Observe/Decide) |
| S08 | Calendar |
| S09 | Battery & HUDs |
| S10 | Alerts & Sounds |
| S11 | Keyboard & Shortcuts (recording state, conflict chip) |
| S12 | Privacy |
| S13 | Developer |
| S14 | Stats |
| S15 | About |
| S16 | Search results ("glow") and the flashed row |
| S17 | Island quick menu |

## 8. Open questions

1. Should Glass be allowed for the compact island, or only once it is expanded? The spec currently says only when expanded.
2. Should Settings be reachable when the menu bar icon is hidden *and* the island is paused? The current answer is: through the app in Finder or Spotlight, which opens Settings.
3. Should the update channel include Nightly for testers?
