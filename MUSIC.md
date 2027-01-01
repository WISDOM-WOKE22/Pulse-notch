# PulseNotch — Music Deep-Dive Specification

| | |
|---|---|
| **Version** | 1.0 (Draft) |
| **Expands** | [FEATURES.md](./FEATURES.md) F6 (Now Playing), plus the music activities in [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) (L12 Now playing, L13 Track changed, L14 Shazam) |
| **Scope change** | **Synced lyrics and Up Next are now in scope** (PRD §3 Non-Goals updated). |
| **Design** | Figma → *Music* page: Music Icons, **Music Logos + Source Tile**, screens M01–M08, motion frame M10 "Lyrics follow the song" |
| **Research date** | 31 Dec 2026. Music APIs change often; items marked **⚠︎ verify** must be re-checked before building. Sources are in §15. |

The Music module lets you see what's playing, control it, read the lyrics in time with the song, and see what's coming next, all from the notch, whatever app the music comes from.

---

## 1. Principles

1. **Follow whatever is playing.** System Now Playing is the base layer for every app, browsers included. Per-app connections only *add* detail.
2. **Show only what's true.** If a source can't tell us its queue, we show "From playlist" or nothing. We never pretend it's Up Next (the same rule as AGENTS.md §1, principle 6).
3. **Lyrics are opt-in and never stored.** They're fetched for the current song, kept in memory, and dropped when the song changes.
4. **The notch never fights the music app.** Every control goes to the source app, and the source app's state always wins.
5. **Glanceable first.** The live lyric line and the visualiser work in the compact island. The expanded island is for when you want more.

### 1.1 Source identity (logos)
- Every music source is shown with its **official logo**, the same way agents are (AGENTS.md §1.1):
  - Source Tile: 28 pt, 8 pt radius, graphite fill, brand-colour logo.
  - Source chip in the player header: 14 pt logo plus the app name.
- **Logos in the library:** Spotify, Apple Music, YouTube Music, TIDAL, SoundCloud, Deezer, Pandora, Shazam, Bandcamp, Apple Podcasts, Pocket Casts, Overcast, Last.fm, YouTube, VLC and Napster.
- **Source of the marks:** Simple Icons (`simple-icons`, CC0), stored as `Music Logo/*` components on the Figma *Music* page and shipped as PDF/SVG assets.
- **Usage rules:**
  - Logos identify the source only. Never recolour, stretch, animate or combine them with the PulseNotch mark.
  - TIDAL's black mark is shown in white on dark surfaces, as its brand allows.
  - Check each vendor's brand guidelines (Spotify, Apple Music, YouTube) before any logo appears in marketing.
  - Shazam's logo is shown only when the song really was identified through Shazam. Our own "identify song" feature (Live Activities L14) stays unbranded.
- **Unknown apps, browsers without a known service, and brands not in the library (e.g. Amazon Music)** use the neutral **globe** tile ("Other"), never a made-up glyph. The app's own icon may be shown instead when the app is installed (fetched from its bundle at runtime).
- **Mapping:** the source is picked by bundle id; for browsers it's picked by the tab's site (music.youtube.com → YouTube Music, open.spotify.com → Spotify, music.apple.com → Apple Music, soundcloud.com, tidal.com, deezer.com).

---

## 2. What each source can do

| Source | Now playing (title, art, progress) | Controls | Up Next | Lyrics | How |
|---|---|---|---|---|---|
| **Apple Music** (Music.app) | ✅ | ✅ play/pause, next, previous, seek, like, shuffle, repeat | ◐ **"From playlist" only**: Music.app doesn't expose Up Next to other apps | ✅ community lyrics (§5); Apple's own synced lyrics aren't available to third parties | System Now Playing + AppleScript + `com.apple.Music.playerInfo` notification |
| **Spotify** (desktop app) | ✅ | ✅ (AppleScript works without Premium) | ◐ **Real queue only with the user's own Spotify developer key** (§4.2) | ✅ community lyrics; see the Spotify policy note in §5.4 | System Now Playing + AppleScript + `com.spotify.client.PlaybackStateChanged`; optional Web API |
| **YouTube Music** in a browser | ✅ (browser Media Session) | ✅ | ❌ | ✅ | System Now Playing (source = the browser) |
| **YouTube Music** desktop apps (Pear Desktop, YTMDesktop) | ✅ | ✅ | ✅ **full queue** through the app's local API, if the user turns it on | ✅ | Local companion API on 127.0.0.1 (opt-in) |
| **Tidal, Deezer, SoundCloud, Amazon Music, podcasts, video** | ✅ | ✅ (basic) | ❌ (no public player API) | ✅ for music; off for podcasts and video | System Now Playing only |

Legend: ✅ supported · ◐ partial or conditional · ❌ not possible.

---

## 3. Architecture

```text
                       ┌──────────────── Music module ────────────────┐
 System Now Playing ──►│ NowPlayingReader (mediaremote-adapter stream) │──┐
 (all apps)            └───────────────────────────────────────────────┘  │
 Music.app ──AppleScript + notification──► AppleMusicSource ───────────┐  │
 Spotify ────AppleScript + notification──► SpotifySource ───┐           │  │
            └─optional Web API (PKCE)────► SpotifyQueue     │           ▼  ▼
 Pear / YTMDesktop ──local API (opt-in)──► YTMusicSource ───┴──► SourceMerger ─► PlaybackState (@Observable)
                                                                     │                 │
                                     LyricsService ◄──── track changed ─┘                 ▼
                                     (provider → parser → LyricTimeline)          Island UI: compact · peek · expanded
```

### 3.1 Readers
- **NowPlayingReader (base layer):** runs our own helper (`App/Helpers/NowPlaying`, same technique as the open-source `mediaremote-adapter`) in `stream` mode. Since macOS 15.4, apps without Apple's entitlement can't read MediaRemote directly; the helper goes through `/usr/bin/perl`, which can. It gives title, artist, album, artwork, duration, elapsed time + timestamp, playback rate, shuffle and repeat state, liked state, the source app's bundle id (and the parent bundle id for browser tabs), and queue *position* (index and count, not the songs). Commands: play, pause, toggle, next, previous, seek, shuffle, repeat. ⚠︎ verify on every new macOS release with the adapter's `test` command (exit 0 = OK).
- **Per-app sources** are chosen by `bundleIdentifier`. They add instant change events, more reliable controls, like/favourite and (where possible) the queue.
- **Fallback:** if the adapter's test fails, the module runs Music.app and Spotify through AppleScript only and shows "Limited mode: only Apple Music and Spotify" in Preferences.

### 3.2 SourceMerger
- One `PlaybackState` per playing app. The **most recently started** one owns the notch; others are shown as a switcher row in the expanded player (as on the Agents tab).
- Fields from a richer source override the base layer (e.g. Spotify's track id, Music.app's persistent id).
- Elapsed time is extrapolated locally from `elapsed + (now − timestamp) × rate`, so the scrubber and lyrics stay smooth between updates.

### 3.3 Distribution
MediaRemote access and Apple Events to other apps can't pass Mac App Store review. PulseNotch is already Developer ID + notarized only (PRD §3), so this changes nothing. Automation permission is asked per app (Music, Spotify) on first use, with an explanation sheet.

---

## 4. Up Next (queue)

### 4.1 Rules
- The **Up Next** tab appears only if the current source can supply a real queue. Otherwise it shows the honest fallback.
- **Apple Music:** show the rest of the current playlist under the header **"From playlist · <name>"**, with the note *"Music doesn't share its Up Next list, so songs you queued with Play Next won't show here."* (screen M05).
- **Browser and other apps:** the tab is hidden; the player footer shows only the "Up next" chip when the next song is known.
- Up to **20** songs are shown. The list refreshes on track change and every 10 s while the tab is open.

### 4.2 Spotify queue
- The only real queue source is the Spotify Web API (`GET /v1/me/player/queue`; adding a song with `POST /me/player/queue` needs Premium).
- Since Feb 2026, Spotify's Development Mode is capped at **5 users per app** and needs a Premium developer account. Extended access requires an established business with a large user base. **An indie app cannot ship a shared Spotify key to the public.**
- So the queue uses **"bring your own key"**: Preferences → Music → Spotify → *Add key* walks the user through creating their own free Spotify developer app (Client ID only, PKCE, redirect `http://127.0.0.1:<port>/callback`). ⚠︎ verify this is allowed under the Spotify Developer Terms before shipping.
- Without a key, Spotify works fully except Up Next, which shows *"Add your Spotify key to see the queue."*
- Polling is every 2 s while the notch is open, never in the background. On 429 we honour `Retry-After`; on `QUOTA_EXCEEDED` we stop and show a notice.

### 4.3 YouTube Music desktop apps
- **Pear Desktop** (formerly th-ch/youtube-music): its API Server plugin (port 26538) supplies the song, the full queue (read, reorder, remove), controls and a WebSocket of changes. It's off by default; our setup guide says to bind it to 127.0.0.1. The user approves the connection once, then we keep the token in the Keychain.
- **YTMDesktop:** its Companion Server (port 9863) uses a code + pop-up pairing. ⚠︎ verify the queue schema and that it's still maintained.
- These apps are unofficial; we connect only if the user turns them on, and we don't bundle or promote them.

### 4.4 Queue interactions
| Action | Where it works |
|---|---|
| Click a song → play it now | Spotify (Premium), Pear Desktop |
| Drag to reorder | Pear Desktop only (Spotify's API can't reorder) |
| "Add song" (search, then add) | Spotify (Premium), Pear Desktop |
| Clear | Pear Desktop only |
Actions that a source can't perform are hidden, not disabled.

---

## 5. Lyrics

### 5.1 Where lyrics come from
| Order | Source | Synced? | Notes |
|---|---|---|---|
| 1 | **Licensed provider** (Musixmatch or LyricFind) | Line and word | **Target for the paid release.** Quote-based pricing; requires attribution and their display tracking. ⚠︎ get quotes |
| 2 | Lyrics embedded in the file (Music.app `lyrics of current track`) | Plain | Only for the user's own files; usually empty for streamed songs |
| 3 | **LRCLIB** (community library, opt-in) | Line; word for some songs (`hasWordSync`) | Free, no key. Requires an identifying User-Agent (`PulseNotch/<version> (<product URL>)`), about 90 requests/min. **No licence is granted**, so it's opt-in with a clear notice (screen M08) |
Never used: Apple's or Spotify's internal lyrics endpoints, NetEase/QQ/Kugou scraping, Genius page scraping (all break terms or carry no licence).

### 5.2 Matching
- Query by title, artist, album and duration. Normalise titles first: strip `feat.`, `(Remastered 20xx)`, `- Live`, `(Radio Edit)` and similar.
- Accept a match only if its duration is within **±2 s**; otherwise try `/api/search` and pick the closest duration within ±3 s; otherwise show "No lyrics found".
- If the result is flagged `instrumental`, show the Instrumental state.
- Podcasts, audiobooks and video (no artist, or duration > 20 min) skip lyrics.

### 5.3 Timing
- Lyrics are parsed into one model regardless of format (LRC, enhanced LRC with `<mm:ss.xx>` word stamps, Apple TTML):
  `LyricTimeline { lines: [Line { start, end, text, words: [Word { start, end, text }]? }], offset }`
- The current line is found by binary search on the extrapolated elapsed time; the word fill interpolates within the current word.
- **Sync nudge:** −0.5 s / +0.5 s buttons, remembered per song for the session (the LRC `[offset:]` tag is honoured).
- Seeking or skipping recalculates immediately; pausing freezes the fill.

### 5.4 Legal and policy notes
- Showing song lyrics is a copyright licence matter. Unlicensed community lyrics in a **paid** app risk takedowns and publisher claims. **Before charging for the app, either license a provider or keep lyrics as an opt-in community feature with legal sign-off.**
- **Spotify's Developer Policy bans combining Spotify content with lyrics from other services.** So when the Spotify Web API (user key) is connected, PulseNotch **does not show third-party lyrics for Spotify songs**, unless they come from a provider licensed for this use. Lyrics for Spotify via AppleScript / Now Playing only (no Web API) need a legal check. ⚠︎ legal review.
- Attribution is shown in the lyrics footer (provider name; Musixmatch/LyricFind tracking per contract).

### 5.5 Caching
- In memory only, keyed by (artist, title, album, duration rounded to 2 s), LRU of 30 songs; misses and instrumentals are cached for 1 hour. Nothing is written to disk (licensed providers usually forbid it).

---

## 6. Where music appears in the notch

| Surface | Content | Screen |
|---|---|---|
| **Compact wings** | Album art (left), live visualiser tinted from the art (right) | Live Activities L12c |
| **Lyric line peek** (opt-in "Show lyrics in the compact island") | Art · current lyric line, centred under the notch · visualiser. The line cross-fades on each change | M01 |
| **Track changed peek** | New art slides over the old one; title + artist; 3 s | Live Activities L13 |
| **Up next peek** (10 s before the song ends, only if the next song is known) | "Up next · in 0:10", title, *Play now* | M06 |
| **Expanded → Player** | 128 pt art with glow, title, artist, like, more; scrubber; shuffle · previous · play/pause · next · repeat; footer: next-song chip, volume, AirPlay output, Lyrics, Up Next; source chip ("Spotify · MacBook Pro") | M02 |
| **Expanded → Lyrics** | Mini track header; previous line, **current line large with word fill**, next three lines fading; footer: provider/sync type, sync nudge, text size, translation (if the provider has it) | M03 |
| **Expanded → Up Next** | "Playing from <context>"; now playing row with live waveform; next songs with art, duration, drag handle; autoplay note; Clear / Add song | M04 (real queue) · M05 (Apple Music fallback) |
| **Preferences → Music sources** | Each source with what it can do (Now playing / Controls / Up Next / Lyrics) and its connect action | M07 |
| **Lyrics states** | Opt-in consent card; Not synced (plain lyrics scroll with progress); Instrumental; No lyrics found | M08 |

The expanded module has a **Player · Lyrics · Up Next** segmented control. It opens on the last tab used. Lyrics opens automatically if the user opened it for the previous song too.

The island background takes a soft glow from the album art's two dominant colours (k-means on the 64 px art, cached per album).

---

## 7. Interactions

| Gesture / key | Action |
|---|---|
| Click compact art | Open the expanded player |
| Two-finger horizontal swipe on the island | Next / previous track (F23) |
| Click the peek | Play / pause |
| Drag the scrubber | Preview time with a floating timestamp; seek on release |
| Click a lyric line | Seek to that line (sources that support seek) |
| Scroll the lyrics | Pause auto-follow; after 3 s idle it springs back to the current line |
| Space (expanded, Keyboard Mode) | Play / pause |
| ← / → | Previous / next track; ⇧← / ⇧→ seek ±10 s |
| L / U / P | Lyrics / Up Next / Player tab |
| ⌘C on a lyric line | Copy that line |
| Long-press the art | Show the source app picker when several apps are playing |

---

## 8. Motion

| Moment | Motion | Token |
|---|---|---|
| Lyric line change | The lines scroll up one row with a light spring (0.45 s, bounce 0.18); the new line fades to 100% and scales 0.86 → 1; the old line fades to 45% and scales back to 0.86 | `lyric.advance` |
| Word fill | A bright copy of the line is revealed left to right, linearly across each word's time span | `lyric.fill` (linear) |
| User scroll release | Springs back to the current line after 3 s | `island.grow` |
| Track change | Shared-element art slide (old art slides left and fades, new art comes in with a shadow) | `object.lift` |
| Play / pause | Glyph morph; the visualiser bars ease down to 30% height when paused | `content.fade` |
| Up next peek | Next art slides out from behind the current art | `object.drop` |
| Visualiser | Bars driven by a simulated rhythm (or real audio later, PRD Q5); never faster than 8 Hz | — |

**Reduce Motion:** the lines cross-fade instead of scrolling, the word fill becomes a whole-line highlight, and the visualiser freezes into a static icon.

The animated reference is the Figma frame **Motion · M10 Lyrics follow the song** (6 s timeline, verified by video export).

---

## 9. Settings (Preferences → Music)

| Setting | Default |
|---|---|
| Show music in the island | On |
| Show lyrics | **Off until the user opts in** (M08 consent card) |
| Lyrics in the compact island (lyric line peek) | Off |
| Up next peek 10 s before the end | On (only where the next song is known) |
| Track change peek | On |
| Album-art glow | On |
| Sources: Apple Music, Spotify (+ optional key), YouTube Music app, others | Automatic, each with a Connect action |
| Ignore apps (e.g. hide video players) | Empty list |

---

## 10. Performance & privacy
- The adapter stream is one long-lived helper process. CPU < 0.5% while playing, no polling of the base layer.
- AppleScript calls happen only on change events or on user action, never more than once per second.
- Artwork is downscaled to 256 px (expanded) and 64 px (compact), LRU of 20.
- Listening history is never recorded. Lyrics, queue and tokens stay in memory, except the Spotify key and companion-app token, which go in the Keychain.
- Lyrics requests send only title, artist, album and duration to the provider; no user identifiers.

---

## 11. Acceptance criteria
- [ ] Apple Music, Spotify and a browser playing YouTube Music all show the correct song, art and progress within 1 s of a change.
- [ ] Controls work for each source in §2; unsupported controls are hidden.
- [ ] Up Next shows a real queue for Spotify (with a user key) and Pear Desktop; Apple Music shows the "From playlist" fallback with its note; other sources hide the tab.
- [ ] With lyrics turned on, a song with synced lyrics highlights the current line within ±150 ms of the audio; word fill appears when word timings exist.
- [ ] Seeking, skipping and pausing update lyrics immediately.
- [ ] No lyrics are written to disk; turning lyrics off clears the cache.
- [ ] With the Spotify Web API connected, third-party lyrics are not shown for Spotify songs (policy rule §5.4).
- [ ] If the adapter fails its test, the module falls back to AppleScript for Music and Spotify without crashing.

---

## 12. Phasing
| Phase | Scope |
|---|---|
| **3** | Base layer + Apple Music + Spotify (AppleScript), player, compact, track-change peek, Up Next fallback for Apple Music |
| **3** | Lyrics (LRCLIB opt-in), lyric line peek, sync nudge |
| **3.5** | Spotify user-key queue; Pear Desktop / YTMDesktop queue |
| **Before paid launch** | Licensed lyrics provider contract (Musixmatch or LyricFind) and legal review of §5.4 |

---

## 13. Design coverage (Figma → *Music* page)
| Frame | Content |
|---|---|
| Music Logos | 16 official service logos (`Music Logo/*`) + **Source Tile** variant set (17 variants incl. Other/globe) |
| Music Icons | 25 Hugeicons (free) components: play, pause, next, previous, shuffle, repeat, heart, queue, lyrics, drag, more, volume, AirPlay, link, check, queue-add, ±15 s, karaoke, sparkle, globe, lock, translate, text size, album |
| M01 | Lyric line · live peek |
| M02 | Player · expanded (art glow, scrubber, controls, next-song chip, source chip) |
| M03 | Lyrics · synced, word by word (sync nudge, text size, translate) |
| M04 | Up Next · real queue (Spotify / YouTube Music app) |
| M05 | Up Next · Apple Music fallback ("From playlist" + honest note) |
| M06 | Up next peek · 10 s before the end |
| M07 | Music sources · capabilities per app + connect actions |
| M08 | Lyrics states · consent card, Not synced, Instrumental, No lyrics found |
| **Motion · M10** | Lyrics follow the song: line scroll with spring, word-by-word fill, active line scale, live visualiser, progress (6 s timeline) |

Album art in designs uses original generated covers for the made-up demo songs (*Album Covers* board); no real releases' artwork is used. In the app, the cover is whatever the player reports. Sources use their official logos (§1.1).

---

## 14. Open questions
1. **Lyrics licence:** Musixmatch vs LyricFind pricing for an indie Mac app; launch with LRCLIB opt-in only?
2. **Spotify:** is "bring your own key" allowed under the Developer Terms? Is showing lyrics next to Spotify playback acceptable if we don't use the Web API at all?
3. **mediaremote-adapter longevity:** Apple could block the perl route in any update. Is there a fallback beyond AppleScript for Music and Spotify?
4. **Real audio visualiser:** use ScreenCaptureKit audio capture (needs Screen Recording permission) or keep simulated bars (PRD Q5)?
5. **Translation:** only when the provider supplies translations, or offer on-device translation (Translation framework)?

## 15. Sources (checked 31 Dec 2026)
- mediaremote-adapter: https://github.com/ungive/mediaremote-adapter · boring.notch: https://github.com/TheBoredTeam/boring.notch
- Apple: SystemMusicPlayer (not on macOS): https://developer.apple.com/documentation/musickit/systemmusicplayer · WWDC26 "Meet the Now Playing framework": https://developer.apple.com/videos/play/wwdc2026/312 · ScriptingBridge forum reports: https://developer.apple.com/forums/thread/801357
- Spotify: queue: https://developer.spotify.com/documentation/web-api/reference/get-queue · Feb 2026 developer access: https://developer.spotify.com/blog/2026-02-06-update-on-developer-access-and-platform-security · redirect URIs: https://developer.spotify.com/documentation/web-api/concepts/redirect_uri · rate limits: https://developer.spotify.com/documentation/web-api/concepts/rate-limits · Developer Policy: https://developer.spotify.com/policy
- YouTube Music desktop: Pear Desktop (pear-devs/pear-desktop) · YTMDesktop companion: https://xeroxdev.github.io/ytmdesktop-ts-companion
- Logos: Simple Icons (CC0): https://github.com/simple-icons/simple-icons · Spotify brand guidelines: https://developer.spotify.com/documentation/general/design-and-branding/
- Lyrics: LRCLIB: https://lrclib.net/docs.md · LyricFind: https://en.wikipedia.org/wiki/LyricFind · LyricsKit: https://github.com/ddddxxx/LyricsKit
