# PulseNotch — Live Activities Deep-Dive Specification

| | |
|---|---|
| **Version** | 1.0 (Draft) |
| **Expands** | [FEATURES.md](./FEATURES.md) F1 (Island), F2 (Arbiter), F4 (HUDs), F5 (Battery & Charging), F6 (Now Playing), F7 (Devices), F12 (Smart Alerting), F18 (Focus), F21 (Away Mode); agent activities live in [AGENTS.md](./AGENTS.md) |
| **Design** | Figma → *Live Activities* page (Device Art, Motion tokens, activity screens L01–L22, animated "AirPods connect" timeline) |
| **Date** | 31 Dec 2026. APIs marked **⚠︎ verify** are private, undocumented or changed recently and need a spike before they're relied on. |

A **live activity** is anything the island shows *by itself*, without the user opening it: a device connecting, the Mac charging, a song changing, a file arriving. This document lists every activity, what triggers it, how it looks in each island size, how it moves, and how activities compete for the notch.

---

## 1. Principles

1. **Physical, not flashy.** The island behaves like a soft object: it grows from the notch, overshoots a little, and settles. Motion explains *where something came from* (a device "drops in", a file "lands"), never decoration for its own sake.
2. **One idea per peek.** A peek says one thing in under a second of reading: *AirPods Pro connected · 82%*. Details live in the expanded view.
3. **Real objects, real numbers.** Devices are drawn as objects (case, buds, headphones), with live battery rings. No generic Bluetooth glyphs for devices we can draw.
4. **Quiet by default.** Short peeks (2–4 s), no sound unless the user turns it on, and nothing ever steals keyboard focus.
5. **Interruptible.** Every animation can be cut off mid-way by a higher-priority activity, a hover, or a click, and blends into the new state instead of restarting.
6. **Reduce Motion is a first-class design.** Every animation in §6 has a still, cross-fade version.

---

## 2. Island sizes (recap of F1/F30)

| Size | Width × height (14" MBP) | Used for |
|---|---|---|
| **Closed** | notch width × notch height | Nothing showing |
| **Compact** | notch + two wings (left 36–44, right 36–64) | Ongoing state: charging, now playing, timer, recording |
| **Peek** | 360–520 × 64–104 | A moment: device connected, track changed, AirDrop received |
| **Expanded** | 632 × 220–420 (glass, tab bar below) | The user hovered/clicked: full controls |

Transitions between sizes always animate width and height together with the shoulder curves following (Island Surface component).

---

## 3. Activity catalogue

Priority uses the F2 arbiter (1 = highest). **Peek** = how long the peek stays before collapsing to compact (or closed).

| # | Activity | Trigger | Source API | Priority | Peek | Compact afterwards |
|---|---|---|---|---|---|---|
| L01 | **AirPods / earbuds connected** | Audio device connects | IOBluetooth connect notification + CoreAudio default-output change; battery ⚠︎ (§4.1) | 3 | 4 s | 60 s: case glyph + lowest bud % ring |
| L02 | **AirPods case opened nearby** | Case lid opens near the Mac | ⚠︎ no public API (BLE proximity adverts); Phase 3 spike | 3 | 4 s | — |
| L03 | **Headphones connected** (over-ear) | as L01 | as L01 | 3 | 4 s | 60 s |
| L04 | **Other Bluetooth device connected** (keyboard, mouse, trackpad, controller, speaker) | Device connects | IOBluetooth; HID battery from IORegistry `BatteryPercent` | 4 | 3 s | — |
| L05 | **Device disconnected** | Device disconnects | IOBluetooth disconnect notification | 5 | 2 s | — |
| L06 | **Device battery low** (≤ 20 %, ≤ 10 %) | Battery crosses threshold | as L01/L04 | 3 | 5 s | amber dot until charged |
| L07 | **Charging started** | AC attached | IOKit `IOPSNotificationCreateRunLoopSource` | 4 | 3 s | Wings: bolt + % (until unplugged, if "Show charging" on) |
| L08 | **Unplugged** | AC removed | IOKit | 5 | 2 s | — |
| L09 | **Battery full** | 100 % or "charge limit reached" (80 % optimized) | IOKit `IOPSGetPowerSourceDescription` | 5 | 3 s | — |
| L10 | **Battery low** (20 %, 10 %, 5 %) | Crosses threshold on battery power | IOKit | 2 | 6 s (10 % and 5 % stay until hovered) | red wing |
| L11 | **Low Power Mode on/off** | `NSProcessInfo.isLowPowerModeEnabled` changes | Foundation (public) | 5 | 2 s | — |
| L12 | **Now playing** | Playback starts | MediaRemote ⚠︎ (restricted since macOS 15.4; use the adapter approach in F6) + AppleScript fallback for Music/Spotify | 6 | 3 s | Wings: album art + live waveform |
| L13 | **Track changed** | Track id changes | as L12 | 6 | 2.5 s | as L12 |
| L14 | **Shazam: listening / found** | User triggers (⌃⌥S, click, or Shortcut) | ShazamKit `SHManagedSession` (macOS 14+), mic permission | 2 while listening | until result (max 12 s) | result card 6 s |
| L15 | **AirPlay out** (Mac → speaker/TV) | Default output becomes an AirPlay device | CoreAudio `kAudioDevicePropertyTransportType == AirPlay` (public) | 5 | 3 s | Wings: AirPlay glyph + device name while playing |
| L16 | **AirPlay to this Mac** (receiver) | Another device starts streaming to the Mac | ⚠︎ no public API; candidate: watch the AirPlay receiver's audio session/process. Phase 3 spike | 4 | 4 s | Wings: source device + waveform |
| L17 | **AirDrop received** | File lands in Downloads from AirDrop | FSEvents on `~/Downloads` + quarantine/`kMDItemWhereFroms` check ⚠︎ verify the marker | 4 | 5 s | — |
| L18 | **AirDrop send (drop zone)** | User drags a file onto the notch | `NSSharingService(named: .sendViaAirDrop)` (public) | 1 (user action) | while dragging | progress ring until sent |
| L19 | **Focus changed** | Focus on/off | `INFocusStatusCenter` (F18) | 5 | 2 s | — |
| L20 | **Volume / brightness HUD** | Keys pressed | F4 | 1 | 1.2 s | — |
| L21 | **Camera / microphone in use** | Any app starts capture | CoreMediaIO / CoreAudio "device is running somewhere" (public) | 3 | 2 s | green/orange dot in the right wing while active |
| L22 | **Timer / Pomodoro finished** | Timer ends | internal | 2 | until dismissed | — |

Agent, command and CI activities follow AGENTS.md and F16 and slot into the same arbiter.

### 3.1 Arbitration rules (in addition to F2)
- A peek of priority *p* interrupts any peek of priority > *p*; the interrupted one **requeues** if it still matters (battery low, AirDrop) or is dropped if stale (track changed).
- Two compact activities at once (Split Island): the first keeps both wings; the second gets its own small bubble just right of the island, one glyph only (music = album cover). Click or hover it to open its module. Banners and the open island tuck it away. A third shows as a dot. Charging is announced for 5 s, then ranks after everything else: it keeps the island alone or beside music, takes the bubble beside an agent or a command, and is the dot when two others are live.
- **Coalescing:** several device events within 1.5 s merge into one peek (*AirPods Pro + Magic Keyboard connected*). Track changes within 2 s show only the last track.
- **Suppression:** no peeks in full-screen apps unless priority ≤ 2; no peeks while screen sharing (F12); presenter mode hides media and AirDrop names.

---

## 4. Activity specs

### 4.1 L01 AirPods / earbuds connected — the hero animation
**Content.** Device art (open case with buds for earbuds; headphones art for over-ear), device name, three battery rings **L · R · Case** (or one ring for headphones), and the audio route (*Playing through AirPods Pro*).

**Peek layout (520 × 104).** Left: device art 72 × 72 on a soft radial glow. Middle: *Connected* (caption), *AirPods Pro* (headline). Right: three 32 pt rings with % inside, labels *L R* and a case glyph under them.

**Expanded (hover the peek, 632 × 260).** Larger art (open case, buds lifted), rings 48 pt, *Charging* bolt on any ring that is charging, and actions: **Use as output** (if not already), **Disconnect**, **Bluetooth settings**. Listening-mode control (Noise cancellation / Transparency) is **not in 1.0**: only private API exists ⚠︎.

**Battery source.** Left/right/case % are exposed by the Bluetooth stack but not through a documented API ⚠︎. 1.0 reads them the same way the Bluetooth menu does (IOBluetooth device properties), falls back to `system_profiler SPBluetoothDataType` parsing (slow, run off the main thread, max once per 60 s), and hides rings it can't read: the peek then shows only *Connected*. Never show a made-up number.

**Animation (total 1.6 s, Reduce Motion = cross-fade 200 ms):**
| t (s) | What moves | Spec |
|---|---|---|
| 0.00 | Island grows from closed to peek size | width/height spring (`island.grow`: response 0.42, damping 0.78) |
| 0.12 | Case drops in from the notch | translateY −36 → 0, scale 0.6 → 1, opacity 0 → 1, spring `object.drop` (0.5, 0.68) — slight bounce |
| 0.45 | Lid swings open | lid scaleY 0 → 1 from its bottom edge (2.5-D hinge), ease-out 0.28 s |
| 0.60 | Buds lift out and tilt | each bud translateY 0 → −10, rotate ∓12°, staggered 60 ms, spring (0.45, 0.6); then a slow float ±2 px, 2.4 s loop while the peek is open |
| 0.70 | Text slides in | opacity + translateX 8 → 0, 0.22 s |
| 0.80 | Rings fill | trim 0 → value, 0.6 s ease-out, staggered 80 ms; number counts up |
| 1.60 | Settled | LED pulses once (case charging = amber, else green) |
| 4.00 | Collapse to compact | buds drop back, lid closes (reverse, 0.3 s), island shrinks to compact wings |

**Disconnect (L05):** case lid closes, case slides up into the notch, island closes (0.6 s).

**Low battery (L06):** the low bud **shakes** gently (rotate ±4°, 3 cycles, 0.36 s), ring turns amber/red.

### 4.2 L03/L04 Other devices
- Over-ear headphones use the headphones art; it **settles on** with a small squash (scaleY 0.92 → 1) as if placed on a desk.
- Keyboard, mouse, trackpad, controller, speaker use larger Hugeicons glyphs (40 pt) inside a glass tile: there's no realistic art for every vendor and we don't draw other brands' products. They slide in from the left wing.
- Battery ring when available; *Low battery* state per L06.

### 4.3 L07–L11 Power
- **Charging started:** a lightning bolt **draws itself** (path trim 0 → 1, 0.35 s), then the % counts up to the current value; a single green sweep runs along the island's bottom edge (gradient, 0.6 s). Compact: bolt left wing, `82%` right wing, both in green.
- **Time to full** (*Full in 1 h 12 m*) shows in the peek when IOKit reports it; "Optimized charging, holding at 80 %" when the limit is active.
- **Unplugged:** bolt fades, % turns white; 2 s.
- **Battery full:** ring completes with a soft green glow pulse; *Battery full · you can unplug*.
- **Battery low 20 %:** amber ring, *20 % · about 1 h 05 left*; **10 % / 5 %:** red, island edge glow breathes (opacity 0.4 ↔ 0.8, 2 s) until hovered. Action: **Battery settings** (opens System Settings). Low Power Mode cannot be switched on without admin rights, so we only link to it.

### 4.4 L12–L13 Media
- **Now playing peek:** album art (48 pt, 10 pt radius) **flips in** (rotateY 90° → 0, uses 3-D transform where available, else scaleX), title + artist, mini waveform.
- **Track changed:** old art slides out left while the new art slides in from the right (shared-element, 0.35 s); text cross-fades with an 8 px vertical slide.
- **Compact:** art left wing, live waveform right wing; waveform bars take colours from the album art (two dominant colours, contrast-checked).
- **Expanded:** Media Player component (F6) with scrubber, ±10 s, output picker (L15).

### 4.5 L14 Shazam
- **Listening:** the island turns into a pill with the Shazam-style concentric rings expanding from the centre (3 rings, 1.2 s period) and *Listening…*. Rings scale to the mic input level. Cancel with esc or click.
- **Found:** rings collapse into the album art (scale + morph, 0.4 s), then title, artist, **Open in Music**, **Copy**, **Add to Shazam library** (if available through ShazamKit's library API).
- **Not found** after 12 s: *Couldn't recognise that* with **Try again**.
- We don't use the Shazam logo; the activity uses our own *waveform-search* icon and says "Recognising song". Requires mic permission, asked on first use.

### 4.6 L15–L16 AirPlay
- **AirPlay out:** a screen-and-triangle AirPlay-style glyph (Hugeicons *airplay* 28:268) **beams** three arcs outward once; *Playing on Living Room*. Compact: glyph + device name in the right wing.
- **AirPlay to this Mac:** source device tile (*Ana's iPhone*) + *is playing on this Mac* + waveform. Spike first (⚠︎).

### 4.7 L17–L18 AirDrop
- **Received:** a file thumbnail (QuickLook, 56 pt) **drops** into the island with a small bounce and a "landing" ripple; *IMG_2041.heic from iPhone*; actions **Open**, **Show in Finder**, drag the thumbnail out to move it. Multiple files → stacked thumbnails with a count.
- **Drop zone:** while a file is dragged near the notch (within 60 pt), the island opens a drop target with two zones: **AirDrop** and **Shelf** (F8). Hovering a zone enlarges it and fires a light haptic on Force Touch trackpads. Dropping on AirDrop opens the system AirDrop sheet; progress shows as a ring around the zone.

### 4.8 L21 Camera & mic indicator
- Right wing shows a 6 pt dot (green = camera, orange = mic) plus the app's icon on hover. It never hides when another activity owns the peek: it moves to the far right of the wing.

---

## 5. Interactions available on every live activity

| Gesture | Effect |
|---|---|
| Hover (200 ms) | Pre-pulse (scale 1.02), peek timer pauses |
| Hover 600 ms or click | Expand to the activity's expanded view |
| Swipe up on the island / esc | Dismiss this activity (it won't re-peek for the same event) |
| Swipe left/right | Cycle through current activities (F1) |
| Drag a thumbnail/art out | AirDrop files, album art (to share link) |
| ⌃⌥Space | Keyboard Mode: focus the activity's first action (F27) |
| Right-click | "Don't show for this device/app", settings shortcut |

---

## 6. Motion tokens

Named springs used everywhere (SwiftUI `.spring(response:dampingFraction:)`; Figma uses `CUSTOM_SPRING` with the same feel):

| Token | Response | Damping | Use |
|---|---|---|---|
| `island.grow` | 0.42 | 0.78 | Island size changes |
| `island.shrink` | 0.36 | 0.9 | Collapse (no bounce) |
| `object.drop` | 0.50 | 0.68 | Devices, files, art entering |
| `object.lift` | 0.45 | 0.60 | Buds lifting, cards rising |
| `content.fade` | 0.22 s ease-out | — | Text, secondary content |
| `ring.fill` | 0.60 s ease-out | — | Battery/progress rings |
| `attention.shake` | 0.36 s, 3 cycles ±4° | — | Low battery, error |
| `attention.breathe` | 2 s ease-in-out loop | — | Critical battery glow |

Rules: maximum one bounce; nothing loops forever except breathing for critical states and the bud float while the user is looking; all loops stop when the island is not visible (screen locked, full-screen).

**Reduce Motion:** springs → 0.2 s cross-fades; no translation, rotation, shake or breathing; rings appear filled; the bolt appears drawn.

---

## 7. Settings (Preferences → Live Activities)

Per activity: **On / Off**, **Peek / Silent (compact only)**, sound (off by default), and duration (Short 2 s · Normal · Long 6 s). Per device: *Don't show for this device*. Global: *Play sounds*, *Haptics on drop zones*, *Respect Focus* (F18), *Show in full-screen apps*.

---

## 8. Performance & privacy

- Animations run on Core Animation / SwiftUI at display refresh (ProMotion 120 Hz); the island never drops below 60 fps during a peek (Instruments budget: < 4 ms per frame on M1).
- Device art ships as vector PDF symbols layered for animation; no 3-D engine in 1.0.
- Bluetooth polling is event-driven; the `system_profiler` fallback runs at most once a minute and only while a battery is on screen.
- File names (AirDrop), track titles and device names stay in memory only. Presenter mode hides them.

---

## 8.1 Design coverage (Figma → *Live Activities* page)

| Frame | Activity | Notes |
|---|---|---|
| Device Art board | Earbud, Case Closed / Lid / Body / Open, Headphones | Original layered vector art; every part is a separate layer so it can be animated |
| Live Icons board | 22 stroke icons (keyboard, mouse, controller, speaker, AirDrop, bolt, wave, tv, phone…) | White strokes, recolourable |
| L01 / L01e | AirPods connected: peek + expanded hero (buds float above the open case) | L/R/Case battery rings |
| L01c | Two devices connected in one burst (coalesced) | §3.1 coalescing |
| L03 / L04 | Headphones; Magic Keyboard (generic device tile) | |
| L05 / L06 | Disconnected (dimmed closed case); left AirPod 9% (red ring, tilted bud) | |
| L07 / L07c | Charging peek; charging compact wings | |
| L08 / L09 / L10 | Unplugged; battery full; battery 10% (red edge glow + Battery Settings) | |
| L12 / L12c / L13 | Now playing peek; compact wings; track change (art hand-off) | Gradient placeholders, never real album art in design files |
| L14 | Shazam listening (concentric rings) → found (Copy / Open in Music) | No Shazam logo |
| L15 / L16 | AirPlay sending to TV; AirPlay to this Mac | |
| L17 / L17p / L18 | AirDrop received; receiving 3 files (progress ring); drag-to-notch drop zones (AirDrop / Shelf) | |
| L19 / L21 / L22 | Focus on; camera & mic in use dots; timer done | |
| **Motion · L01 AirPods connect** | Real Figma keyframe timeline, 5.2 s | Follows §4.1 exactly: notch → spring grow → case drops → lid opens → buds lift & tilt (60 ms stagger) and float → text → rings fill clockwise (80 ms stagger) → LED ripple at 1.6 s → at 4.0 s case flies into the left wing and the island collapses to compact (case + 82%). Verified by video export. |

## 9. Open questions

1. **AirPods battery:** confirm a stable way to read L/R/case % on macOS 15/26 without private API; otherwise accept the `system_profiler` fallback.
2. **AirDrop received marker:** confirm which attribute reliably marks an AirDrop file (quarantine agent vs `kMDItemWhereFroms`).
3. **AirPlay receiver detection (L16):** is there any public signal? If not, drop L16 from 1.0.
4. **MediaRemote** restrictions on macOS 15.4+ and 26: which adapter approach is acceptable for notarization?
5. **Case-open proximity (L02):** likely private BLE; keep out of 1.0 unless a public path exists.
6. **3-D art:** if we want true 3-D rotation later, commission an original model (not a vendor product replica) and render with SceneKit/RealityKit.
