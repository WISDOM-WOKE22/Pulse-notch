import Foundation
import Observation

/// What the lyrics view shows (MUSIC.md §5, screens M06–M08).
public enum LyricsState: Sendable, Equatable {
    /// Lyrics are switched off, or the item isn't music (podcast, audiobook, video).
    case off
    case loading
    case synced(LyricTimeline)
    /// Plain text: the view auto-scrolls with `LyricTimeline.progressLine` and says "Not synced".
    case plain(LyricTimeline)
    case instrumental
    case notFound
    /// Spotify song while the Spotify Web API is connected: third-party lyrics not allowed (§5.4).
    case blockedByPolicy
    case failed(String)

    public var timeline: LyricTimeline? {
        switch self {
        case .synced(let t), .plain(let t): t
        default: nil
        }
    }
}

/// Loads lyrics for the current song: policy checks, cache, then provider (MUSIC.md §5).
/// Only the latest `load` can change `state`; results for a previous song are discarded.
@MainActor @Observable
public final class LyricsService {
    public static let nudgeStep: TimeInterval = 0.5

    /// Off clears the cache and the state. Lyrics are opt-in (LRCLIB grants no licence).
    public var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            if !enabled {
                cancelLoad()
                cache.clear()
                state = .off
                attribution = nil
                currentTrack = nil
            } else if let pending = lastRequest {
                load(for: pending.track, source: pending.source, spotifyWebAPIConnected: pending.spotifyConnected)
            }
        }
    }

    public private(set) var state: LyricsState = .off
    /// Provider name for the footer; nil unless lyrics are on screen.
    public private(set) var attribution: String?
    public private(set) var currentTrack: Track?
    /// Sync nudge per song (track key), for this session only. Positive = lyrics earlier.
    private var nudges: [String: TimeInterval] = [:]

    @ObservationIgnored private let provider: any LyricsProvider
    @ObservationIgnored private var cache: LyricsCache
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private(set) var currentLoad: Task<Void, Never>?
    @ObservationIgnored private var lastRequest: (track: Track, source: MusicSource, spotifyConnected: Bool)?

    public init(provider: any LyricsProvider, enabled: Bool = false, cache: LyricsCache = LyricsCache()) {
        self.provider = provider
        self.enabled = enabled
        self.cache = cache
    }

    // MARK: Loading

    /// Call on every track change (and when the Spotify connection changes). Same song and
    /// settings again is a no-op while a result is loading or shown.
    /// - Parameter isSong: false for web video and other non-songs, which are never looked up.
    public func load(for track: Track, source: MusicSource, isSong: Bool = true, spotifyWebAPIConnected: Bool) {
        let sameRequest = lastRequest.map {
            $0.track.key == track.key && $0.source == source && $0.spotifyConnected == spotifyWebAPIConnected
        } ?? false
        lastRequest = (track, source, spotifyWebAPIConnected)
        guard enabled else { state = .off; return }
        guard isSong else { cancelLoad(); currentTrack = nil; state = .off; return }
        if sameRequest, currentTrack?.key == track.key, !isRetryable(state) { return }

        cancelLoad()
        currentTrack = track
        attribution = nil

        guard track.looksLikeMusic, !source.isVideo else { state = .off; return } // no lyrics for video
        if source == .spotify && spotifyWebAPIConnected { state = .blockedByPolicy; return }

        if let hit = cache.get(track) {
            apply(hit)
            return
        }

        state = .loading
        generation += 1
        let gen = generation
        let provider = provider
        currentLoad = Task { [weak self] in
            do {
                let result = try await provider.lookup(track)
                guard let self, !Task.isCancelled, self.generation == gen else { return }
                self.cache.put(result, for: track)
                self.apply(result)
            } catch {
                guard let self, !Task.isCancelled, self.generation == gen else { return }
                self.state = .failed(Self.message(for: error))
            }
        }
    }

    /// Forget the current song (playback stopped / source gone).
    public func reset() {
        cancelLoad()
        currentTrack = nil
        lastRequest = nil
        attribution = nil
        state = .off
    }

    /// Retry after a failure (e.g. rate limit) for the current song.
    public func retry() {
        guard let r = lastRequest else { return }
        currentTrack = nil
        load(for: r.track, source: r.source, spotifyWebAPIConnected: r.spotifyConnected)
    }

    // MARK: Sync nudge

    public var nudge: TimeInterval {
        guard let key = currentTrack?.key else { return 0 }
        return nudges[key] ?? 0
    }

    /// `steps` × 0.5 s; +1 shows lyrics earlier, −1 later.
    public func nudge(by steps: Int) {
        guard let key = currentTrack?.key else { return }
        let value = ((nudges[key] ?? 0) + Double(steps) * Self.nudgeStep)
        nudges[key] = value == 0 ? nil : value
    }

    public func resetNudge() {
        guard let key = currentTrack?.key else { return }
        nudges[key] = nil
    }

    /// The timeline with the song's nudge applied: use this for `lineIndex` / `wordProgress`.
    public var timeline: LyricTimeline? {
        state.timeline.map { $0.shifted(by: nudge) }
    }

    // MARK: Private

    private func apply(_ result: LyricsResult) {
        switch result {
        case .synced(let t): state = .synced(t); attribution = provider.attribution
        case .plain(let t): state = .plain(t); attribution = provider.attribution
        case .instrumental: state = .instrumental; attribution = nil
        case .notFound: state = .notFound; attribution = nil
        }
    }

    private func cancelLoad() {
        generation += 1
        currentLoad?.cancel()
        currentLoad = nil
    }

    private func isRetryable(_ s: LyricsState) -> Bool {
        if case .failed = s { return true }
        if case .off = s { return true }
        return false
    }

    static func message(for error: any Error) -> String {
        switch error as? LyricsProviderError {
        case .rateLimited, .clientRateLimited: "Too many lyrics requests. Try again in a minute."
        case .server: "The lyrics service is having problems."
        case .invalidResponse: "The lyrics service sent something unexpected."
        case .http(let status): "Lyrics request failed (\(status))."
        case nil: "Couldn't load lyrics."
        }
    }
}
