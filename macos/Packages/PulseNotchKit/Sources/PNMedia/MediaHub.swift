import AppKit
import Observation
import PNCore

/// Merges every reader into one `PlaybackState` per app and picks the one that owns the notch
/// (MUSIC.md §3.2): the most recently *started* playing app; otherwise the last paused one.
@MainActor
@Observable
public final class MediaHub {
    public private(set) var states: [String: PlaybackState] = [:]
    public private(set) var artwork: Artwork?
    /// True when the adapter isn't available: only Music and Spotify are followed.
    public private(set) var limitedMode = true
    public private(set) var automation: [String: AppleScriptBridge.Permission] = [:] {
        // Automation allowed after the first load (the permission check is async): fetch the real cover.
        didSet { if oldValue != automation { retryArtworkIfBetter() } }
    }
    /// Settings › Music › "Find missing covers online" (off by default: sends title and artist to Apple).
    public var onlineCovers = false { didSet { if onlineCovers, !oldValue { retryArtworkIfBetter() } } }
    /// Players known only from their sound output (any app or browser tab, Figma Any Media), maybe
    /// with a title read from the app; a richer reader (Music, Spotify, the helper) replaces them.
    public private(set) var soundOnly: Set<String> = []
    /// True when the owner's artwork is the app's own icon (no real artwork): drawn as an icon.
    public private(set) var artworkIsAppIcon = false
    /// Bundle ids the user chose to ignore (Settings → Music).
    public var ignoredApps: Set<String> = [] { didSet { states = states.filter { !ignoredApps.contains($0.key) } } }

    /// Fired when the owner's song changes (not on pause/resume).
    @ObservationIgnored public var onTrackChange: ((PlaybackState) -> Void)?
    /// Fired on any owner change, including progress and play state.
    @ObservationIgnored public var onChange: (() -> Void)?
    @ObservationIgnored private var trackObservers: [(PlaybackState) -> Void] = []
    @ObservationIgnored private var changeObservers: [() -> Void] = []
    /// Extra listeners (the service owns `onTrackChange` / `onChange`; the app adds its own here).
    public func observe(trackChange: ((PlaybackState) -> Void)? = nil, change: (() -> Void)? = nil) {
        if let trackChange { trackObservers.append(trackChange) }
        if let change { changeObservers.append(change) }
    }
    private func notifyChange() { onChange?(); changeObservers.forEach { $0() } }
    /// Opens Music sources (M07) from the player's ··· menu; set by the app.
    @ObservationIgnored public var onShowSources: (() -> Void)?
    /// Debug demo player: controls update the state locally and never reach an app.
    public nonisolated static let demoBundleID = "app.pulsenotch.demo"

    @ObservationIgnored let notifications = PlayerNotificationReader()
    @ObservationIgnored let adapter: AdapterReader
    @ObservationIgnored let audio = AudioOutputReader()
    @ObservationIgnored private var lastTitleRead: [String: Date] = [:]
    @ObservationIgnored private var outputPlaying: Set<String> = []
    @ObservationIgnored let bridge = AppleScriptBridge.shared
    @ObservationIgnored let artworkCache = ArtworkCache()
    @ObservationIgnored private var lastOwnerTrack: String?
    /// What the last artwork load could use, and a counter so a slower, older load never wins.
    @ObservationIgnored private var artworkSources: ArtworkSources?
    @ObservationIgnored private var artworkGeneration = 0
    @ObservationIgnored private var enrichTask: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastEnrich: [String: Date] = [:]
    @ObservationIgnored private var adapterBundle: String?
    @ObservationIgnored var now: () -> Date = Date.init

    /// Paused players stay on the island this long.
    nonisolated public static let pausedRetention: TimeInterval = 30 * 60

    public init(adapter: AdapterReader = AdapterReader()) {
        self.adapter = adapter
    }

    // MARK: Lifecycle

    public func start() {
        notifications.onChange = { [weak self] parsed, positionKnown in
            guard let self else { return }
            switch parsed {
            case .state(let s): apply(s, positionKnown: positionKnown); enrich(s.bundleID)
            case .stopped(let b): remove(bundleID: b)
            }
        }
        notifications.start()
        if adapter.isAvailable {
            adapter.onState = { [weak self] s in self?.adapterUpdate(s) }
            adapter.onUnavailable = { [weak self] in self?.adapterUpdate(nil); self?.limitedMode = true }
            adapter.start()
            limitedMode = false
        }
        audio.onChange = { [weak self] snap in self?.applyOutput(snap) }
        audio.start()
        // A player that was already playing before we started: ask it once, if permitted.
        for b in ["com.apple.Music", "com.spotify.client"] { refreshPermission(b); enrich(b, force: true) }
    }

    public func stop() {
        notifications.stop()
        adapter.stop()
        audio.stop()
        enrichTask.values.forEach { $0.cancel() }
    }

    // MARK: Merging

    public var owner: PlaybackState? { Self.pickOwner(Array(states.values), now: now()) }

    /// Other apps with something loaded, newest first (the switcher row).
    public var others: [PlaybackState] {
        let o = owner?.bundleID
        return states.values.filter { $0.bundleID != o }.sorted { $0.startedAt > $1.startedAt }
    }

    nonisolated static func pickOwner(_ all: [PlaybackState], now: Date) -> PlaybackState? {
        if let playing = all.filter(\.isPlaying).max(by: { $0.startedAt < $1.startedAt }) { return playing }
        return all.filter { now.timeIntervalSince($0.timestamp) < pausedRetention }.max(by: { $0.timestamp < $1.timestamp })
    }

    /// Merges a reader's report into that app's state.
    /// - Parameter positionKnown: false for Music's notification, which has no position.
    public func apply(_ incoming: PlaybackState, positionKnown: Bool = true, fromSound: Bool = false) {
        guard !ignoredApps.contains(incoming.bundleID) else { return }
        if fromSound { soundOnly.insert(incoming.bundleID) } else { soundOnly.remove(incoming.bundleID) }
        let at = now()
        var s = incoming
        if let old = states[s.bundleID] {
            // Readers name the same song differently (Music's notification, its script and the system
            // helper each have their own id), so title + artist also count; the first id is kept.
            let sameSong = !s.track.artist.isEmpty && old.track.title == s.track.title && old.track.artist == s.track.artist
            let sameTrack = old.track.key == s.track.key || sameSong
            if s.source == .other, old.track.title == s.track.title { s.source = old.source } // site known from the tab
            if sameTrack {
                if old.track.key != s.track.key { s.track.id = old.track.key }
                if s.track.album.isEmpty { s.track.album = old.track.album }
                s.artwork = s.artwork ?? old.artwork
                s.artworkURL = s.artworkURL ?? old.artworkURL
                s.liked = s.liked ?? old.liked
                s.shuffle = s.shuffle ?? old.shuffle
                s.repeatMode = s.repeatMode ?? old.repeatMode
                s.capabilities.formUnion(old.capabilities)
                if s.track.duration == 0 { s.track.duration = old.track.duration }
                if !positionKnown { s.elapsed = old.elapsed(at: at); s.timestamp = at }
            }
            s.startedAt = (!sameTrack || (!old.isPlaying && s.isPlaying)) ? at : old.startedAt
        } else {
            s.startedAt = s.isPlaying ? at : s.timestamp
        }
        states[s.bundleID] = s
        ownerChanged()
    }

    public func remove(bundleID: String) {
        soundOnly.remove(bundleID)
        guard states.removeValue(forKey: bundleID) != nil else { return }
        ownerChanged()
    }

    // MARK: Any app making sound (Figma Any Media)

    static let scriptedMusic: Set<String> = ["com.apple.Music", "com.spotify.client"]

    /// Apps making sound that no richer reader covers: "Safari is playing" until a title is known.
    func applyOutput(_ snap: AudioOutputTracker.Snapshot) {
        outputPlaying = snap.playing
        let heard = snap.playing.union(snap.paused)
        for id in heard where !Self.scriptedMusic.contains(id) && id != Self.demoBundleID {
            if states[id] != nil, !soundOnly.contains(id) { continue } // Music, Spotify or the helper has it
            let playing = snap.playing.contains(id)
            if var s = states[id] {
                if s.isPlaying != playing {
                    let at = now()
                    s.elapsed = s.elapsed(at: at); s.timestamp = at; s.isPlaying = playing; s.rate = playing ? 1 : 0
                    apply(s, fromSound: true)
                }
            } else {
                apply(PlaybackState(bundleID: id, track: Track(title: "\(audio.name(of: id)) is playing", id: "sound:\(id)"),
                                    isPlaying: playing, timestamp: now(), capabilities: []), fromSound: true)
            }
            if playing { readTitle(id) }
        }
        for id in soundOnly where !heard.contains(id) { remove(bundleID: id) }
    }

    /// The owner is video (Netflix in a tab, the TV app, VLC…): wide poster.
    public var ownerIsVideo: Bool { owner?.source.isVideo == true }

    /// Lyrics make sense for songs only: not video, not a player known only from its sound.
    public func hasLyrics(_ s: PlaybackState) -> Bool { s.isSong && !soundOnly.contains(s.bundleID) }

    /// App name for a player ("Safari"), for labels and the Open button.
    public func appName(_ bundleID: String) -> String {
        if let n = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName { return n }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return audio.name(of: bundleID)
    }

    /// Whether "Show what's playing" can help: we know only the sound, and the app can tell us more.
    public func canAskForTitle(_ s: PlaybackState) -> Bool {
        soundOnly.contains(s.bundleID) && s.track.id?.hasPrefix("sound:") == true
            && PlayerTitleReader.canRead(s.bundleID) && automation[s.bundleID] != .granted
    }

    /// Whether "Show album art" can help: Music or Spotify is playing, only its icon shows, and
    /// Automation (which gives the cover) hasn't been allowed yet.
    public func canAskForArtwork(_ s: PlaybackState) -> Bool {
        Self.scriptedMusic.contains(s.bundleID) && owner?.bundleID == s.bundleID
            && (artwork == nil || artworkIsAppIcon) && automation[s.bundleID] != .granted
    }

    /// Reads the tab title / current item from an app the user allowed (never prompts), every 3 s.
    func readTitle(_ bundleID: String, force: Bool = false) {
        guard PlayerTitleReader.canRead(bundleID) else { return }
        let t = now()
        if !force, let last = lastTitleRead[bundleID], t.timeIntervalSince(last) < 3 { return }
        lastTitleRead[bundleID] = t
        let name = appName(bundleID)
        Task.detached { [weak self] in
            let permission = AppleScriptBridge.permission(for: bundleID)
            let read = permission == .granted ? await PlayerTitleReader.read(bundleID, appName: name) : nil
            await MainActor.run {
                guard let self else { return }
                self.automation[bundleID] = permission
                guard var s = read else { return }
                guard self.soundOnly.contains(bundleID) else {
                    // The helper has the song; the tab only adds which site it's on.
                    guard var known = self.states[bundleID], known.source == .other, s.source != .other,
                          known.track.title.localizedCaseInsensitiveContains(s.track.title)
                            || s.track.title.localizedCaseInsensitiveContains(known.track.title) else { return }
                    known.source = s.source
                    self.apply(known)
                    return
                }
                // Browsers can't say whether the tab is paused: the sound output decides.
                if !PlayerTitleReader.canControl(bundleID) { s.isPlaying = self.outputPlaying.contains(bundleID) }
                self.apply(s, fromSound: true)
            }
        }
    }

    func adapterUpdate(_ s: PlaybackState?) {
        guard var s else {
            if let b = adapterBundle { remove(bundleID: b) }
            adapterBundle = nil
            return
        }
        if let b = adapterBundle, b != s.bundleID, !["com.apple.Music", "com.spotify.client"].contains(b) { remove(bundleID: b) }
        adapterBundle = s.bundleID
        if s.source == .other, MusicSource.isBrowser(s.bundleID) {
            // An installed web app is named after its site ("YouTube Music").
            let name = appName(s.bundleID)
            s.source = MusicSource.allCases.first { $0 != .other && $0.displayName == name } ?? .other
        }
        let newTitle = states[s.bundleID]?.track.title != s.track.title
        apply(s)
        if newTitle, states[s.bundleID]?.source == .other { readTitle(s.bundleID, force: true) }
    }

    private func ownerChanged() {
        let o = owner
        if o?.track.key != lastOwnerTrack {
            lastOwnerTrack = o?.track.key
            if let o { onTrackChange?(o); trackObservers.forEach { $0(o) } }
            loadArtwork()
        } else {
            retryArtworkIfBetter(notify: false)
        }
        notifyChange()
    }

    // MARK: Artwork

    /// Cover sources a player's state offers. Players often report the title first and the cover a
    /// moment later (Spotify's URL comes from AppleScript, Music's bytes only once Automation is known
    /// to be allowed), so a richer set of sources loads again instead of leaving the app icon up.
    struct ArtworkSources: Equatable {
        var track: String
        var data = false, url = false, script = false, online = false
        /// Which bytes: players may send the previous song's cover first, then the right one.
        var dataID = 0

        /// True when `self` can do something `old` couldn't, for the same track.
        func adds(over old: ArtworkSources?) -> Bool {
            guard let old, old.track == track else { return true }
            return (data && (!old.data || dataID != old.dataID)) || (url && !old.url) || (script && !old.script) || (online && !old.online)
        }
    }

    func sources(for o: PlaybackState) -> ArtworkSources {
        ArtworkSources(track: o.track.key, data: o.artwork != nil, url: o.artworkURL != nil,
                       script: o.bundleID == "com.apple.Music" && automation[o.bundleID] == .granted,
                       online: onlineCovers && CoverLookup.canLookUp(o, soundOnly: soundOnly.contains(o.bundleID)),
                       dataID: o.artwork?.hashValue ?? 0)
    }

    /// Loads again when the cover is missing or only the app icon, and a new source has appeared.
    private func retryArtworkIfBetter(notify: Bool = true) {
        guard let o = owner else { return }
        let src = sources(for: o)
        // A real cover is only replaced by different bytes for the same song.
        guard artwork == nil || artworkIsAppIcon || src.dataID != (artworkSources?.dataID ?? 0), src.adds(over: artworkSources) else { return }
        loadArtwork(keepCurrent: true)
        if notify { notifyChange() }
    }

    /// - Parameter keepCurrent: keep showing the current image (the app icon) until a better one is ready.
    private func loadArtwork(keepCurrent: Bool = false) {
        guard let o = owner else { artwork = nil; artworkSources = nil; return }
        let src = sources(for: o)
        artworkSources = src
        artworkGeneration += 1
        let generation = artworkGeneration
        var key = "\(o.track.artist)\u{1F}\(o.track.album.isEmpty ? o.track.title : o.track.album)"
        if src.data { key += "\u{1F}\(src.dataID)" }
        if let a = artworkCache.cached(key) { artwork = a; artworkIsAppIcon = false; return }
        if !keepCurrent { artwork = nil; artworkIsAppIcon = false }
        let bridge = bridge, cache = artworkCache, coverMayFollow = adapter.isAvailable && !keepCurrent && !src.data
        Task {
            // Each source in turn; bytes that don't decode fall through to the next one.
            var art: Artwork?
            if let data = o.artwork { art = await cache.process(data, key: key) }
            if art == nil, let url = o.artworkURL, let data = try? await URLSession.shared.data(from: url).0 {
                art = await cache.process(data, key: key)
            }
            if art == nil, src.script, let data = await bridge.musicArtwork() { art = await cache.process(data, key: key) }
            if art == nil, src.online, let url = await CoverLookup.find(title: o.track.title, artist: o.track.artist),
               let data = try? await URLSession.shared.data(from: url).0 {
                art = await cache.process(data, key: key)
            }
            var isIcon = false
            if art == nil, coverMayFollow { // the helper's cover is usually right behind: don't flash the icon
                try? await Task.sleep(for: .milliseconds(600))
                guard generation == artworkGeneration else { return }
            }
            if art == nil, let icon = Self.appIconData(o.bundleID) { // no cover anywhere: the app's own icon
                art = await cache.process(icon, key: "icon:\(o.bundleID)")
                isIcon = true
            }
            guard generation == artworkGeneration, owner?.track.key == o.track.key else { return }
            if let art {
                // Don't replace a real cover with the icon.
                if isIcon, artwork != nil, !artworkIsAppIcon { return }
                artwork = art; artworkIsAppIcon = isIcon
            }
            notifyChange()
        }
    }

    /// PNG of an app's icon (256 px), for players with no artwork.
    static func appIconData(_ bundleID: String) -> Data? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: AppleScript enrichment

    public func refreshPermission(_ bundleID: String) {
        Task.detached { [weak self] in
            let p = AppleScriptBridge.permission(for: bundleID)
            await MainActor.run { self?.automation[bundleID] = p }
        }
    }

    /// Shows the macOS Automation prompt for that player (the Connect action in M07).
    public func requestAutomation(_ bundleID: String) {
        Task.detached { [weak self] in
            let p = AppleScriptBridge.permission(for: bundleID, ask: true)
            await MainActor.run {
                self?.automation[bundleID] = p
                // Once denied, macOS won't ask again: open Privacy › Automation so the user can switch it on.
                if p == .denied, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
                self?.enrich(bundleID, force: true)
                self?.readTitle(bundleID, force: true)
            }
        }
    }

    /// Fills in position, artwork, shuffle/repeat/like through AppleScript, at most once a second
    /// per app and only when Automation is already allowed (never prompts).
    func enrich(_ bundleID: String, force: Bool = false) {
        guard ["com.apple.Music", "com.spotify.client"].contains(bundleID) else { return }
        let t = now()
        if !force, let last = lastEnrich[bundleID], t.timeIntervalSince(last) < 1 { return }
        lastEnrich[bundleID] = t
        enrichTask[bundleID]?.cancel()
        enrichTask[bundleID] = Task.detached { [weak self] in
            guard AppleScriptBridge.permission(for: bundleID) == .granted else { return }
            let s = await AppleScriptBridge.shared.state(bundleID: bundleID)
            await MainActor.run {
                guard let self, !Task.isCancelled else { return }
                self.automation[bundleID] = .granted
                if let s { self.apply(s) }
            }
        }
    }

    // MARK: Controls

    /// Sends a command to the owner (or `bundleID`), optimistically updating the state. The source
    /// app's next report always wins (MUSIC.md principle 4).
    public func send(_ command: MediaCommand, to bundleID: String? = nil) {
        guard let target = bundleID.flatMap({ states[$0] }) ?? owner else { return }
        let b = target.bundleID
        var s = target
        let at = now()
        switch command {
        case .toggle: s.elapsed = s.elapsed(at: at); s.timestamp = at; s.isPlaying.toggle(); s.rate = s.isPlaying ? 1 : 0
        case .play: s.elapsed = s.elapsed(at: at); s.timestamp = at; s.isPlaying = true; s.rate = 1
        case .pause: s.elapsed = s.elapsed(at: at); s.timestamp = at; s.isPlaying = false; s.rate = 0
        case .seek(let t): s.elapsed = t; s.timestamp = at
        case .setShuffle(let on): s.shuffle = on
        case .setRepeat(let m): s.repeatMode = m
        case .like(let on): s.liked = on
        case .next, .previous: break
        }
        states[b] = s
        notifyChange()
        if b == Self.demoBundleID { return } // debug demo: optimistic update only
        if soundOnly.contains(b) {
            guard PlayerTitleReader.canControl(b), automation[b] == .granted else { return }
            let elapsed = s.elapsed
            Task {
                await PlayerTitleReader.send(command, to: b, elapsed: elapsed)
                readTitle(b, force: true)
            }
            return
        }

        let scripted = ["com.apple.Music", "com.spotify.client"].contains(b) && automation[b] == .granted
        if scripted {
            Task {
                await bridge.send(command, to: b)
                enrich(b, force: true)
            }
        } else if adapterCovers(b) {
            adapter.send(command)
        } else if ["com.apple.Music", "com.spotify.client"].contains(b) {
            // Limited mode without permission: ask once (this is a user action).
            requestAutomation(b)
        }
    }

    /// Whether controls can reach this app right now (hidden otherwise).
    public func canControl(_ s: PlaybackState) -> Bool {
        if soundOnly.contains(s.bundleID) { return PlayerTitleReader.canControl(s.bundleID) && automation[s.bundleID] == .granted }
        if adapterCovers(s.bundleID) || s.bundleID == Self.demoBundleID { return true }
        return ["com.apple.Music", "com.spotify.client"].contains(s.bundleID)
    }

    /// The helper controls only the app macOS calls "now playing", never another one.
    private func adapterCovers(_ bundleID: String) -> Bool { adapter.isAvailable && adapterBundle == bundleID }
}
