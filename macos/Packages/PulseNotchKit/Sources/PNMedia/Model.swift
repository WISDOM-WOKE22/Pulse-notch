import Foundation

/// Where the music comes from (MUSIC.md §1.1). Chosen by bundle id, or by the tab's site for browsers.
public enum MusicSource: String, Codable, Sendable, CaseIterable {
    case appleMusic, spotify, youTubeMusic, tidal, soundCloud, deezer, pandora, applePodcastsApp, youTube, vlc, other
    // Video and any other player (Figma Music › Any Media).
    case netflix, primeVideo, disneyPlus, appleTV, twitch, vimeo, max, hulu, quickTime, iina

    public var displayName: String {
        switch self {
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .youTubeMusic: "YouTube Music"
        case .tidal: "TIDAL"
        case .soundCloud: "SoundCloud"
        case .deezer: "Deezer"
        case .pandora: "Pandora"
        case .applePodcastsApp: "Podcasts"
        case .youTube: "YouTube"
        case .vlc: "VLC"
        case .other: "Other"
        case .netflix: "Netflix"
        case .primeVideo: "Prime Video"
        case .disneyPlus: "Disney+"
        case .appleTV: "TV"
        case .twitch: "Twitch"
        case .vimeo: "Vimeo"
        case .max: "Max"
        case .hulu: "Hulu"
        case .quickTime: "QuickTime Player"
        case .iina: "IINA"
        }
    }

    /// Video players and sites: wide poster, ±10 s skips, no lyrics or Up Next.
    public var isVideo: Bool {
        switch self {
        case .youTube, .vlc, .netflix, .primeVideo, .disneyPlus, .appleTV, .twitch, .vimeo, .max, .hulu, .quickTime, .iina: true
        default: false
        }
    }

    /// Asset catalog name of the official mark (Figma *Music Logos*); nil → globe tile.
    public var logoAsset: String? {
        switch self {
        case .appleMusic: "music-applemusic"
        case .spotify: "music-spotify"
        case .youTubeMusic: "music-youtubemusic"
        case .tidal: "music-tidal"
        case .soundCloud: nil
        case .deezer: "music-deezer"
        case .pandora: "music-pandora"
        case .applePodcastsApp: nil
        case .youTube: "music-youtube"
        case .vlc: "music-vlc"
        // No streaming-service marks are shipped: the app's own icon, or a globe + the site name.
        case .other, .netflix, .primeVideo, .disneyPlus, .appleTV, .twitch, .vimeo, .max, .hulu, .quickTime, .iina: nil
        }
    }

    static let bundleIDs: [String: MusicSource] = [
        "com.apple.Music": .appleMusic, "com.apple.iTunes": .appleMusic,
        "com.spotify.client": .spotify,
        "com.github.th-ch.youtube-music": .youTubeMusic, "app.ytmdesktop.ytmdesktop": .youTubeMusic,
        "com.tidal.desktop": .tidal, "com.deezer.deezer-desktop": .deezer,
        "com.apple.podcasts": .applePodcastsApp, "org.videolan.vlc": .vlc,
        "com.apple.TV": .appleTV, "com.apple.QuickTimePlayerX": .quickTime, "com.colliderli.iina": .iina,
        "com.amazon.aiv.AIVApp": .primeVideo,
    ]
    static let sites: [(String, MusicSource)] = [
        ("music.youtube.com", .youTubeMusic), ("open.spotify.com", .spotify), ("music.apple.com", .appleMusic),
        ("soundcloud.com", .soundCloud), ("tidal.com", .tidal), ("deezer.com", .deezer),
        ("pandora.com", .pandora), ("youtube.com", .youTube), ("youtu.be", .youTube),
        ("netflix.com", .netflix), ("primevideo.com", .primeVideo), ("disneyplus.com", .disneyPlus),
        ("tv.apple.com", .appleTV), ("twitch.tv", .twitch), ("vimeo.com", .vimeo), ("max.com", .max),
        ("hulu.com", .hulu),
    ]
    static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "company.thebrowser.Browser", "org.mozilla.firefox",
        "company.thebrowser.dia", "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
    ]

    /// - Parameters:
    ///   - bundleID: the playing app (for a browser tab, the browser or its helper).
    ///   - site: the tab's host when known (browsers only report it sometimes).
    public static func detect(bundleID: String?, parentBundleID: String? = nil, site: String? = nil) -> MusicSource {
        if let b = bundleID, let s = bundleIDs[b] { return s }
        if let b = parentBundleID, let s = bundleIDs[b] { return s }
        if let host = site?.lowercased() {
            if let hit = sites.first(where: { host == $0.0 || host.hasSuffix("." + $0.0) }) { return hit.1 }
        }
        return .other
    }

    public static func isBrowser(_ bundleID: String?) -> Bool {
        guard let b = bundleID else { return false }
        return browsers.contains(b) || browsers.contains(where: { b.hasPrefix($0 + ".") })
    }
}

/// One song as the player reports it. Equality ignores the timing fields.
public struct Track: Sendable, Equatable, Hashable, Codable {
    public var title: String
    public var artist: String
    public var album: String
    /// Seconds; 0 when unknown (live streams).
    public var duration: TimeInterval
    /// Player-specific id (Spotify `spotify:track:…`, Music persistent id) when known.
    public var id: String?

    public init(title: String, artist: String = "", album: String = "", duration: TimeInterval = 0, id: String? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.id = id
    }

    /// Identity for "did the song change": the id if known, else title + artist + album.
    public var key: String { id ?? "\(title)\u{1F}\(artist)\u{1F}\(album)" }

    /// Podcasts, audiobooks and video skip lyrics (MUSIC.md §5.2).
    public var looksLikeMusic: Bool { !artist.isEmpty && (duration == 0 || duration <= 20 * 60) }
}

public enum RepeatMode: String, Sendable, Codable { case off, one, all }

/// What one app is playing right now (MUSIC.md §3.2).
public struct PlaybackState: Sendable, Equatable {
    public var bundleID: String
    public var source: MusicSource
    public var track: Track
    public var isPlaying: Bool
    /// Elapsed seconds at `timestamp`.
    public var elapsed: TimeInterval
    public var timestamp: Date
    /// 1 while playing, 0 paused.
    public var rate: Double
    public var shuffle: Bool?
    public var repeatMode: RepeatMode?
    public var liked: Bool?
    /// Raw artwork bytes as reported (PNG/JPEG/TIFF).
    public var artwork: Data?
    /// Remote artwork (Spotify's `artwork url`), fetched once per track when `artwork` is nil.
    public var artworkURL: URL?
    /// When this app started its current play run (the newest owns the notch).
    public var startedAt: Date
    /// Which controls the source can perform; the UI hides the rest.
    public var capabilities: Capabilities

    public struct Capabilities: OptionSet, Sendable, Equatable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let playPause = Capabilities(rawValue: 1 << 0)
        public static let skip = Capabilities(rawValue: 1 << 1)
        public static let seek = Capabilities(rawValue: 1 << 2)
        public static let like = Capabilities(rawValue: 1 << 3)
        public static let shuffle = Capabilities(rawValue: 1 << 4)
        public static let repeatMode = Capabilities(rawValue: 1 << 5)
        public static let basic: Capabilities = [.playPause, .skip]
        public static let all: Capabilities = [.playPause, .skip, .seek, .like, .shuffle, .repeatMode]
    }

    public init(bundleID: String, source: MusicSource? = nil, track: Track, isPlaying: Bool,
                elapsed: TimeInterval = 0, timestamp: Date = Date(), rate: Double? = nil,
                shuffle: Bool? = nil, repeatMode: RepeatMode? = nil, liked: Bool? = nil,
                artwork: Data? = nil, startedAt: Date? = nil, capabilities: Capabilities = .basic) {
        self.bundleID = bundleID
        self.source = source ?? MusicSource.detect(bundleID: bundleID)
        self.track = track
        self.isPlaying = isPlaying
        self.elapsed = elapsed
        self.timestamp = timestamp
        self.rate = rate ?? (isPlaying ? 1 : 0)
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        self.liked = liked
        self.artwork = artwork
        self.startedAt = startedAt ?? timestamp
        self.capabilities = capabilities
    }

    /// A song, as far as we can tell: not video, and not a browser tab from a site we don't know
    /// (any web video reports a title and "artist"). Music sites also report an album.
    /// Lyrics are looked up online for songs only.
    public var isSong: Bool {
        !source.isVideo && !(source == .other && MusicSource.isBrowser(bundleID) && track.album.isEmpty)
    }

    /// Second line: the artist, else the show / site ("Netflix"), else the source.
    public var displaySubtitle: String {
        if !track.artist.isEmpty { return track.artist }
        if !track.album.isEmpty { return track.album }
        return source == .other ? "" : source.displayName
    }

    /// `elapsed + (now − timestamp) × rate`, clamped to the duration (MUSIC.md §3.2).
    public func elapsed(at now: Date) -> TimeInterval {
        let t = elapsed + (isPlaying ? now.timeIntervalSince(timestamp) * rate : 0)
        let clamped = max(0, t)
        return track.duration > 0 ? min(clamped, track.duration) : clamped
    }

    public func remaining(at now: Date) -> TimeInterval? {
        track.duration > 0 ? max(0, track.duration - elapsed(at: now)) : nil
    }
}

/// Commands sent to the source app (MUSIC.md §3.1).
public enum MediaCommand: Sendable, Equatable {
    case play, pause, toggle, next, previous
    case seek(TimeInterval)
    case setShuffle(Bool)
    case setRepeat(RepeatMode)
    case like(Bool)
}

/// One row in Up Next (MUSIC.md §4).
public struct QueueItem: Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var track: Track
    /// Remote artwork URL when the provider gives one (Spotify, Pear Desktop).
    public var artworkURL: URL?

    public init(id: String, track: Track, artworkURL: URL? = nil) {
        self.id = id
        self.track = track
        self.artworkURL = artworkURL
    }
}

/// What the Up Next tab may show for the current source (MUSIC.md §4.1).
public enum QueueState: Sendable, Equatable {
    /// A real queue (Spotify with a user key, Pear Desktop).
    case queue(context: String?, items: [QueueItem], canPlayNow: Bool, canReorder: Bool)
    /// Apple Music: the rest of the current playlist, never called Up Next.
    case fromPlaylist(name: String, items: [QueueItem])
    /// Spotify without a key.
    case needsSpotifyKey
    /// Not possible for this source: the tab is hidden.
    case unavailable
    case loading
    case failed(String)

    public var items: [QueueItem] {
        switch self {
        case .queue(_, let i, _, _), .fromPlaylist(_, let i): i
        default: []
        }
    }
}
