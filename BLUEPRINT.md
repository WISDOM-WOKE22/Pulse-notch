# PulseNotch — Competitor Blueprint: NotchNook & Alcove

| | |
|---|---|
| **Researched** | 31 Dec 2026 |
| **Purpose** | Use NotchNook and Alcove as a blueprint: what to adopt, what to avoid, and where PulseNotch still differs |
| **Companion docs** | [PRD.md](./PRD.md) · [FEATURES.md](./FEATURES.md) |

> **Rule for using this blueprint:** borrow *interaction patterns and product lessons*, never their branding, names, artwork, icons or exact visual design. PulseNotch keeps its own identity and design system.

---

## 0. Headline finding: our core differentiator is now taken

**NotchNook Pro 3.0 (14 Dec 2026) already ships most of PulseNotch's Tier-1 agent features.** From lo.cafe's changelog:

| PulseNotch feature | NotchNook Pro status | Since |
|---|---|---|
| F3 Agent status tracking | ✅ "Follow Claude Code and Codex sessions step by step" | v2.0 (28 Oct 2026) |
| F9 Approve / Deny from the notch | ✅ "Deny and Allow right on the card"; full command shown on approval requests (Advanced mode); "Allowed"/"Denied" confirmation | v2.0 → v3.0.3 |
| F10 Live activity line | ✅ Step-by-step session view; model, plan and subagents | v3.0 |
| Needs-input indicator | ✅ "A raised hand shows when an agent needs you" | v2.0.18 |
| Closed-notch progress | ✅ Progress ring in the closed notch | v3.0 |
| F13 Usage & limits meter | ✅ Session/weekly limits with reset times; tokens and estimated cost per day/agent | v2.0.12 / v3.0 |
| F20 Privacy during screen share | ✅ "Privacy mode that hides prompts and commands for screen sharing" | v3.0 |
| Reply to an agent from the notch | ✅ Reply goes into the session's Terminal/iTerm tab | v3.0.1 |
| Multi-agent support | ✅ Claude Code, Codex (CLI + app), Cursor, GitHub Copilot CLI, Antigravity CLI, Grok CLI | v3.0 |
| One-click hook setup | ✅ "Claude Code or Codex connects with one click" | v2.0.12 |

Alcove has **no** AI agent features in any source we read.

**Implication:** the PRD's positioning ("the notch app that tracks every agent… and lets you act on it") no longer stands out against NotchNook. PulseNotch needs a new answer to "why not NotchNook?", see §5.

---

## 1. NotchNook (lo.cafe): profile

| | |
|---|---|
| **Versions** | **Pro** (rebuilt from scratch, launched 28 Oct 2026, latest 3.0.5 on 22 Dec 2026) and **Classic** (the original app) |
| **Platform** | Pro: macOS 14.6+, **Apple silicon only**. Classic: Apple silicon + Intel. A separate Windows app also exists |
| **Price** | Pro $15 lifetime (promo; normally $19) or $3/mo. Classic $10–15 lifetime or $2/mo |
| **Trial / licence** | 48 h, all features, no card · 1 licence = 2 Macs · 7-day refund |
| **Scope** | "30+ features around the notch": a full toolbox |

### Features (Pro)
- **Workspaces:** Music (with synced lyrics), Calendar (join buttons for Meet/Zoom/Teams/Webex), Clipboard, Prompter, AI agents
- **Files:** Tray (drop files on the notch, drag them out later), Drop Area, Pocket, AirDrop target, video downloads, file converter
- **In the Nook:** to-dos, timers and Pomodoro, notes, weather, AI usage, camera Mirror, Shortcuts
- **Around the notch:** Live Activities, AirPods and Bluetooth cards, battery, volume and brightness HUD ("a cleaner replacement for the system pop-up"), WhatsApp messages, Lock Screen
- **Glass or Classic:** "let your wallpaper glow through the notch, or keep it solid black like the camera housing"
- **New MacBook Pro (PROLED XDR):** "the notch now grows out of the camera island"; Live Activities sit on the camera line (v2.0.16)
- **Every display:** on screens without a notch, "a small handle at the top opens the same Nook, and each display gets its own"; the user picks which screens get it

### Interaction model
- **Hover:** the notch "lightly pulse[s] outward, with a drop shadow"
- **Open:** click, or a **two-finger swipe down** on the trackpad; it expands "before gently bouncing back into place"
- **Close:** moving the pointer away makes it "quickly return to its former shape"
- **Drag and drop:** dragging a file over the notch reveals the Tray and AirDrop targets; hovering a tray item shows a delete X
- **Live Activity click:** clicking the compact Spotify activity plays or pauses *without* expanding
- **Agents Advanced mode:** a larger panel with Progress, Overview, Usage, Limits & Providers pages; finished sessions stay under **Completed** until archived

### Strengths (reviews)
- "So well designed that it seamlessly fits with macOS" (iMore)
- Animations give "a sense of presence on your display"; the Tray is the favourite feature (Digital Trends)
- Very fast release cadence (about 20 releases in 8 weeks)

### Weaknesses (reviews and user complaints)
- Feature sprawl: our original PDF called the UI "busy with many tabs"
- Widgets were rearranged by "repeatedly clicking arrows", not drag and drop (2024)
- External displays and screen sharing: icons get cut off; battery drain after one update; media detected only at startup (Setapp reviews)
- **Pro excludes Intel Macs**
- Pro v2.0.13 added a daily *anonymous usage report* (opt-out), which weakens its privacy story

---

## 2. Alcove: profile

| | |
|---|---|
| **Developer** | Henrik Ruscon (also makes Klack) · direct download, Stripe checkout |
| **Platform** | macOS 15+ |
| **Price** | One-time, all future updates included; $12.99 on the homepage now ($16.99 in early-2025 reviews) |
| **Trial / licence** | 72 h trial · 3 devices at once · 14-day refund, "no reason required" |
| **Scope** | Deliberately narrow: a polished Dynamic Island, not a toolbox |

### Features
- Fluid transitions, instant notifications, Live Activities, swipe gestures, customisable HUDs, **Lock Screen widgets** (interactive)
- HUDs for audio, brightness, battery; Music controls; **connectivity** (output devices, AirPods)
- Per-category notification toggles: **Battery, Connectivity, Focus, Display, Sound**
- Settings: launch at login, hide menu bar icon, Now Playing options, Lock Screen content picker

### Interaction model
- Hover into the notch area; **tap to enlarge** (full track info and controls)
- **Trackpad swipes on the island** change tracks (horizontal; one reviewer also swipes down)

### Strengths
- Most "native-feeling" of the group, with fluid motion and a clean, stable build
- Small, focused scope done very well
- No data collection, generous licence (3 devices, 14-day refund)

### Weaknesses
- The island "often covers" app menus; on external monitors in full screen it covers toolbars (user comments)
- Changing an island action means going into Settings each time
- No file shelf, no agents, limited calendar; seen as pricey for a menu-bar utility
- FAQ admits it "relies on private APIs… sold 'as is'"

---

## 3. What to adopt

### From NotchNook
| Pattern | Adopt as | PulseNotch feature |
|---|---|---|
| **Two-finger swipe down to open** | Second way to expand besides hover (trackpad users) | F1 |
| **Hover pre-pulse + shadow** before full expand | "Intent" state: a 2–4 pt swell at hover start; full expand after the 120 ms debounce | F1 |
| **Handle on non-notch displays, per-display choice** | Already in F1; add "each display gets its own island" | F1 |
| **Solid vs glass surface option** | Optional "Tinted" surface (blurred wallpaper) as a post-1.0 preference; default stays pure black | F1 / Design |
| **Grow from the camera island on new PROLED MacBook Pros** | Answers PRD Q3: on Macs with Apple's island, anchor to it rather than fighting it | F1 |
| **Click compact activity = primary action** (play/pause) without expanding | Compact peek tap targets: media = play/pause, agent needs-input = open approval | F1 / F6 / F9 |
| **Completed list + archive** | Expanded view gets a collapsible "Completed" group | F3 |
| **Advanced agents panel** (bigger, more pages) | "Agent Console": a larger detached panel, see §5 | F3 |
| **Reply to agent from notch** | Add text-reply for agent questions (sent to the TTY) | F9 (extend) |
| **Licence model:** 48 h trial, no card, 2 Macs | Use a trial (72 h, see Alcove) | Pricing |
| **Public changelog with weekly cadence** | Ship a public changelog from beta | Ops |

### From Alcove
| Pattern | Adopt as | PulseNotch feature |
|---|---|---|
| **Narrow scope, maximum polish** | Confirms our non-goals; don't chase NotchNook's 30+ features | Strategy |
| **Horizontal swipe on island = next/previous track** | Gesture in the media peek | F6 |
| **Per-category notification toggles** | Preferences → Activities: per-category on/off (Agents, Battery, Connectivity, Focus, Display, Sound, Calendar, Media) | F8 / F2 |
| **Connectivity HUD** (AirPods/output device connected, AirPods battery) | New compact peek type, "Device Connected" | F4 (extend) |
| **Lock Screen presence** | Post-1.0 research: agent "needs input" on the lock screen | Backlog |
| **Generous licence** (3 devices, 14-day refund) | Beat NotchNook's 2 Macs / 7 days | Pricing |

### Avoid (their weaknesses become our requirements)
| Their problem | Our requirement (already in or added to the PRD) |
|---|---|
| Island covers app menus and full-screen toolbars (Alcove) | Click-through outside the shell; hide-in-full-screen option (F1, PRD §7) |
| Icons cut off on external displays / screen share (NotchNook) | Geometry re-check on display change and while sharing (F1, F20) |
| Battery drain after updates (NotchNook) | Performance budget enforced in CI (PRD §7) |
| Media detected only at startup (NotchNook) | Live MediaRemote/AppleScript re-attach (F6) |
| Actions editable only in Settings (Alcove) | Right-click on the island for quick settings: mute agent, pause island, switch display |
| Default-on usage telemetry (NotchNook Pro) | Zero telemetry by default, opt-in only (PRD §5) |

---

## 4. Competitive matrix (Dec 2026)

| | **NotchNook Pro** | **Alcove** | **PulseNotch (current PRD)** |
|---|---|---|---|
| Agent tracking | ✅ 6+ agents | ❌ | ✅ 3 + any via API |
| Approve / Deny | ✅ | ❌ | ✅ |
| Usage / limits | ✅ | ❌ | ✅ |
| **Open local API / MCP / Command Watcher / CI** | ❌ not advertised | ❌ | ✅ **unique** |
| **Smart alerting (frontmost suppression, escalation)** | ❌ not advertised | ❌ | ✅ **unique** |
| **Keyboard-first (next-waiting hotkey, keyboard mode)** | ❌ not advertised | ❌ | ✅ **unique** |
| **Safety (risk hints, arming delay, no-approve API)** | Partial (full command shown) | — | ✅ stronger |
| HUD replacements | ✅ | ✅ (best) | ✅ |
| Files / clipboard / notes / to-dos | ✅ | ❌ | ❌ (non-goal) |
| Lock Screen | ✅ | ✅ | ❌ (backlog) |
| Intel Macs | ❌ (Pro) | ? (macOS 15+) | ✅ pill mode |
| Telemetry | Opt-out daily report | None | **None by default** |
| Price | $15–19 lifetime / $3 mo | $12.99 lifetime | $12–15 (proposed) |

---

## 5. Where PulseNotch can still win

Given NotchNook's lead on agent basics, the real gaps are:

1. **Developer workflow beyond chat agents:** Command Watcher (`pn run`), CI and GitHub Actions, MCP server, open local API, Shortcuts. NotchNook advertises none of these. The pitch becomes *"the notch for everything running in your dev environment"*, not just AI agents.
2. **Keyboard-first and focus-respecting:** the next-waiting hotkey, keyboard mode and Smart Alerting (silent when you're already looking at the agent). NotchNook is mouse- and trackpad-driven.
3. **Open and scriptable:** a documented, versioned API that anyone can build on, plus community integrations. A possible open-source core would undercut NotchNook's closed model and pull in contributors (Atoll and Boring Notch show demand for OSS, but neither has agents).
4. **Trust and safety:** zero telemetry by default, risk hints, a 400 ms arming delay, and no API path that can approve anything. Valuable for security-conscious teams.
5. **Calm minimalism:** Alcove-grade polish and narrow scope versus NotchNook's 30+ features.
6. **Reach:** Intel Macs (pill mode) and macOS 14, both excluded by NotchNook Pro or Alcove.

**Recommended new positioning (draft):**
> *PulseNotch is the keyboard-first, open notch for developers. It watches agents, builds, tests and CI, alerts you only when it matters, and never phones home.*

---

## 6. Proposed changes to the PRD and Features (pending decision)

| Change | Why |
|---|---|
| Re-centre positioning on **developer workflow + keyboard + open API**, with agents as one input among several | Agent basics no longer differentiate |
| Promote **F14 Command Watcher, F15 MCP, F11 Hotkey, F12 Smart Alerting** to P0 / Phase 2 | These are the unique features |
| Add **gesture set**: two-finger swipe down to open; horizontal swipe on media for next/previous track | Expected interaction parity with NotchNook and Alcove |
| Add **hover pre-pulse** intent state to the motion spec | Makes hover feel responsive before the full expand |
| Add **camera-island anchoring** for PROLED XDR MacBook Pros | Answers PRD Q3; NotchNook already does it |
| Add **Device Connected** peek (AirPods/output device + battery) | Parity with both apps |
| Add **reply-to-agent** text field in the approval/question card | Parity with NotchNook 3.0.1 |
| Add **Completed** group with archive in the expanded agent list | Parity |
| Add **per-category activity toggles** | Alcove pattern; matches F2 |
| Add **right-click quick menu** on the island | Fixes Alcove's "Settings-only" complaint |
| Pricing: **72 h trial, 3 Macs, 14-day refund**; consider a **free / open-source core** | Beat both on terms; counter NotchNook's head start |
| Optional **Tinted surface** (post-1.0) | NotchNook's Glass option is popular; keep pure black as the default |

---

## Sources
- NotchNook official page: https://lo.cafe/notchnook
- NotchNook changelog (v2.0–3.0.5): https://lo.cafe/changelog/
- "What happened to NotchNook" (Pro vs Classic): https://lo.cafe/journal/what-happened-to-notchnook/
- Digital Trends review (Jul 2024): https://digitaltrends.com/computing/macbook-notch-redeemed
- iMore review (Jul 2024): https://www.imore.com/apps/mac-apps/this-dollar25-app-gives-my-macbook-pro-a-dynamic-island-and-it-was-worth-every-penny
- Setapp NotchNook reviews: https://setapp.com/apps/notchnook/customer-reviews
- Mac Observer, best notch apps 2026: https://www.macobserver.com/news/the-best-notch-apps-for-your-macbook-in-2026-making-the-most-of-an-underlooked-feature/
- Alcove official site: https://tryalcove.com · FAQ: https://tryalcove.com/faqs
- Macsources Alcove review (Jan 2025): https://macsources.com/alcove-for-mac-a-truly-native-looking-mac-app/
- ifun.de Alcove article (Jan 2025): https://www.ifun.de/alcove-bringt-das-dynamic-island-auf-den-mac-246561/
- Product Hunt Alcove: https://www.producthunt.com/products/alcove-2
- AlternativeTo Alcove: https://alternativeto.net/software/alcove/about

*Notes:* Alcove's changelog didn't render (it's script-loaded), so its latest features (v1.7) may go beyond what's listed here. NotchNook's product page still says 2.0.14 while its changelog shows 3.0.5. Prices changed during 2025–2026; check them before publishing anything.
