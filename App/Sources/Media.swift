import AppKit
import Carbon.HIToolbox
import PNCore
import PNDesign
import PNMedia
import PNShell
import PNSystem
import SwiftUI

/// Music wiring (M3): Now Playing, lyrics, Up Next, Music sources, song identification.
@MainActor
@Observable
final class MediaController {
    let hub = MediaHub()
    @ObservationIgnored lazy var service = MediaService(hub: hub)
    let recognizer = SongRecognizer()
    let lyrics = LyricsService(provider: DemoAwareLyrics(LRCLIBProvider(version: Bundle.main.shortVersion)))
    /// Debug demo only: a fixed queue instead of asking a provider.
    var demoQueue: QueueState?
    let ui = MediaUIState()
    @ObservationIgnored let spotifyAuth = SpotifyAuth()
    @ObservationIgnored private let appleQueue = AppleMusicPlaylistQueue(runner: NSAppleScriptRunner())
    @ObservationIgnored private let pear = PearDesktopQueue()
    @ObservationIgnored private lazy var spotifyQueue = SpotifyQueue(auth: spotifyAuth)

    var queue: QueueState = .unavailable
    var capabilities: QueueCapabilities = []
    var spotifyConnected = false
    var ytmCompanion = false { didSet { refreshQueue() } }
    var showingSources = false
    @ObservationIgnored private var queueTask: Task<Void, Never>?
    @ObservationIgnored private var lyricTicker: Task<Void, Never>?
    @ObservationIgnored private var lastQueueKey: String?
    @ObservationIgnored private var lastLyricsKey: String?

    private var router: QueueRouter {
        QueueRouter(appleMusic: appleQueue, spotify: spotifyConnected ? spotifyQueue : nil, pearDesktop: pear, pearDesktopEnabled: ytmCompanion)
    }

    func start() {
        hub.observe(trackChange: { [weak self] state in self?.trackChanged(state) }, change: { [weak self] in self?.ownerChanged() })
        hub.onShowSources = { [weak self] in self?.showingSources = true }
        hub.start()
        Task { spotifyConnected = await spotifyAuth.isConnected }
        startLyricTicker()
    }

    /// Lyrics opt-in (M08 consent) — default off.
    func setLyrics(_ on: Bool) {
        lyrics.enabled = on
        if on, let s = hub.owner { lyrics.load(for: s.track, source: s.source, isSong: hub.hasLyrics(s), spotifyWebAPIConnected: spotifyConnected) }
    }

    private func trackChanged(_ s: PlaybackState) {
        if lyrics.enabled { lyrics.load(for: s.track, source: s.source, isSong: hub.hasLyrics(s), spotifyWebAPIConnected: spotifyConnected) }
        refreshQueue()
    }

    private func ownerChanged() {
        let key = hub.owner.map { "\($0.bundleID)|\($0.track.key)" }
        if key != lastQueueKey { refreshQueue() }
        // The site (so: song or video?) can become known after the song itself.
        let lyricsKey = hub.owner.map { "\($0.track.key)|\($0.source)|\(hub.hasLyrics($0))" }
        if lyricsKey != lastLyricsKey {
            lastLyricsKey = lyricsKey
            if lyrics.enabled, let s = hub.owner {
                lyrics.load(for: s.track, source: s.source, isSong: hub.hasLyrics(s), spotifyWebAPIConnected: spotifyConnected)
            }
        }
    }

    func refreshQueue() {
        queueTask?.cancel()
        guard let s = hub.owner else {
            queue = .unavailable; capabilities = []; service.nextUp = nil; service.canPlayNext = false; lastQueueKey = nil
            return
        }
        lastQueueKey = "\(s.bundleID)|\(s.track.key)"
        if let demoQueue {
            queue = demoQueue; capabilities = [.playNow, .reorder, .remove]
            service.nextUp = demoQueue.items.first; service.canPlayNext = true
            return
        }
        let r = router
        // Never send Apple Events to Music before the user allowed Automation (no surprise prompt).
        if r.route(for: s) == .appleMusic, hub.automation[s.bundleID] != .granted {
            queue = .failed("Connect Music in Music sources to see the rest of the playlist.")
            capabilities = []; service.nextUp = nil; service.canPlayNext = false
            return
        }
        capabilities = r.capabilities(for: s)
        if case .fixed(let st) = r.route(for: s) { queue = st } else if queue.items.isEmpty { queue = .loading }
        queueTask = Task { [weak self] in
            let st = await r.queue(for: s)
            guard !Task.isCancelled, let self else { return }
            self.queue = st
            self.service.nextUp = st.items.first
            self.service.canPlayNext = self.capabilities.contains(.playNow)
        }
    }

    /// Current lyric line for the compact island (M01), only when that option is on.
    private func startLyricTicker() {
        lyricTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                guard self.service.lyricsInCompact, self.lyrics.enabled, let s = self.hub.owner, s.isPlaying,
                      let t = self.lyrics.timeline, t.isSynced, let i = t.lineIndex(at: s.elapsed(at: Date())), !t.lines[i].isGap
                else { if self.service.lyricLine != nil { self.service.lyricLine = nil }; continue }
                self.service.lyricLine = t.lines[i].text
            }
        }
    }

    // MARK: Queue actions

    func perform(_ op: @escaping @Sendable (any QueueProvider) async throws -> Void) {
        guard let s = hub.owner, let p = router.provider(for: s) else { return }
        Task {
            do { try await op(p) } catch { Log.media.error("Queue action failed: \(String(describing: error), privacy: .public)") }
            try? await Task.sleep(for: .milliseconds(400))
            refreshQueue()
        }
    }

    func playNext() {
        if capabilities.contains(.playNow), let item = queue.items.first { perform { try await $0.playNow(item) } }
        else { hub.send(.next) }
    }

    // MARK: Spotify key (bring your own, PKCE; MUSIC.md §4.2)

    func addSpotifyKey() {
        let alert = NSAlert()
        alert.messageText = "Add your Spotify key"
        alert.informativeText = "Create a free app at developer.spotify.com, add the redirect http://127.0.0.1/callback, then paste its Client ID. It's kept in your Keychain. PulseNotch only reads your queue; lyrics are then turned off for Spotify songs, as Spotify's rules require."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "Client ID"
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let id = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        Task {
            await spotifyAuth.setClientID(id)
            do {
                try await spotifyAuth.signIn { url in await MainActor.run { _ = NSWorkspace.shared.open(url) } }
                spotifyConnected = await spotifyAuth.isConnected
                if let s = hub.owner { lyrics.load(for: s.track, source: s.source, isSong: hub.hasLyrics(s), spotifyWebAPIConnected: spotifyConnected) }
                refreshQueue()
            } catch {
                Log.media.error("Spotify sign-in failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    func removeSpotifyKey() {
        Task {
            await spotifyAuth.signOut()
            await spotifyAuth.setClientID(nil)
            spotifyConnected = false
            refreshQueue()
        }
    }
}

extension AppDelegate {
    func setUpMedia() {
        let m = media
        MediaRenderers.register(in: shared.renderers, hub: m.hub)
        m.recognizer.sink = store
        m.start()
        supervisor.register(m.service)
        applyMediaSettings()
        store.registerActionHandler(prefix: SongRecognizer.activityID) { _, action in m.recognizer.handle(action) }
        store.registerActionHandler(prefix: MediaService.upNextID) { _, action in
            if action.id == "playNow" { m.playNext() }
        }
        store.registerActionHandler(prefix: "media.") { [unowned self] _, _ in
            island.setExpanded(true); shared.select("media")
        }
        // ⌃⌥S (identify the song, S43) is a global shortcut from Settings (SettingsBridge).
    }

    func applyMediaSettings() {
        let m = media
        m.service.showInIsland = settings[Settings.musicInIsland]
        m.service.trackChangePeek = settings[Settings.trackChangePeek]
        m.service.upNextPeek = settings[Settings.upNextPeek]
        m.service.lyricsInCompact = settings[Settings.lyricsInCompact]
        m.hub.ignoredApps = Set(settings[Settings.ignoredMusicApps])
        m.ytmCompanion = settings[Settings.youTubeMusicCompanion]
        m.hub.onlineCovers = settings[Settings.onlineCovers]
        if m.lyrics.enabled != settings[Settings.lyricsEnabled] { m.setLyrics(settings[Settings.lyricsEnabled]) }
        supervisor.setEnabled(true, serviceID: m.service.id)
    }

    func observeMediaSettings() {
        for key in [Settings.musicInIsland, Settings.trackChangePeek, Settings.upNextPeek, Settings.lyricsInCompact,
                    Settings.lyricsEnabled, Settings.youTubeMusicCompanion, Settings.onlineCovers] {
            let stream = settings.changes(of: key)
            settingsTasks.append(Task { @MainActor [weak self] in for await _ in stream { self?.applyMediaSettings() } })
        }
        let stream = settings.changes(of: Settings.ignoredMusicApps)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in stream { self?.applyMediaSettings() } })
    }

    var volumeControl: VolumeControl {
        VolumeControl(get: { [unowned self] in Double(volume.volume ?? 0) }, set: { [unowned self] in volume.setVolume(Float($0)) })
    }
}

/// The Media module: player / lyrics / Up Next (M02–M05), Music sources (M07).
struct MediaModule: View {
    let media: MediaController
    let settings: SettingsStore
    let volume: VolumeControl

    var body: some View {
        if media.showingSources {
            MusicSourcesView(hub: media.hub, spotifyKeyConnected: media.spotifyConnected,
                             ytmCompanion: Binding(get: { settings[Settings.youTubeMusicCompanion] },
                                                   set: { settings[Settings.youTubeMusicCompanion] = $0 }),
                             onAddSpotifyKey: media.addSpotifyKey, onRemoveSpotifyKey: media.removeSpotifyKey,
                             onClose: { media.showingSources = false })
        } else {
            MediaModuleView(hub: media.hub, ui: media.ui, volume: volume, glow: settings[Settings.albumArtGlow],
                            upNextAvailable: media.queue != .unavailable, nextUp: media.queue.items.first,
                            lyrics: {
                                LyricsView(hub: media.hub, lyrics: media.lyrics,
                                           onEnable: { settings[Settings.lyricsEnabled] = true },
                                           onNotNow: { media.ui.tab = .player })
                            },
                            upNext: {
                                UpNextView(hub: media.hub, state: media.queue, capabilities: media.capabilities,
                                           onPlayNow: { item in media.perform { try await $0.playNow(item) } },
                                           onRemove: { item in media.perform { try await $0.remove(item) } },
                                           onMove: { a, b in media.perform { try await $0.move(from: a, to: b) } },
                                           onClear: { media.perform { try await $0.clear() } },
                                           onAddKey: media.addSpotifyKey, onRefresh: media.refreshQueue)
                            })
        }
    }
}

/// Home tile: art + title, or "Nothing playing".
struct MediaHomeTile: View {
    let media: MediaController
    let presenting: Bool

    var body: some View {
        if let s = media.hub.owner {
            HStack(spacing: PN.Space.sm) {
                ArtworkView(media.hub.artwork?.small, size: 30, radius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(presenting ? "Now Playing" : s.track.title).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                    Text(presenting ? "" : s.track.artist).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                }
            }
        } else {
            Text(media.hub.limitedMode ? "Limited mode" : "Nothing playing").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
        }
    }
}

/// Wraps the real provider; tracks with a `pulsenotch.demo` id get invented lyrics (debug demo).
struct DemoAwareLyrics: LyricsProvider {
    let base: any LyricsProvider
    init(_ base: any LyricsProvider) { self.base = base }
    var attribution: String { base.attribution }
    func lookup(_ track: Track) async throws -> LyricsResult {
        guard track.id?.hasPrefix("pulsenotch.demo") == true else { return try await base.lookup(track) }
        let lines = ["Streetlights hum a quiet tune", "We drive until the morning's soon", "Neon on the water line",
                     "Every signal feels like mine", "Hold the glow a little longer", "Afterglow, we're getting stronger",
                     "", "Coastline fading into blue", "Every mile comes back to you"]
        var lrc = ""
        for (i, l) in lines.enumerated() { let t = 70 + Double(i) * 5; lrc += String(format: "[%02d:%05.2f]%@\n", Int(t) / 60, t.truncatingRemainder(dividingBy: 60), l) }
        return LyricsParser.parseLRC(lrc, duration: track.duration).map { .synced($0) } ?? .notFound
    }
}
