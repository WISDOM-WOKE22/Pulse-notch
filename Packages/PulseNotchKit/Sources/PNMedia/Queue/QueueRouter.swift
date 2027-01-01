import Foundation

/// Picks the Up Next source for what is playing (MUSIC.md §4.1):
/// - Apple Music app → rest of the current playlist (`AppleMusicPlaylistQueue`)
/// - Spotify → Web API queue with the user's key, else `.needsSpotifyKey`
/// - YouTube Music in Pear Desktop, companion turned on → `PearDesktopQueue`
/// - anything else (browsers, other apps) → `.unavailable` (the tab is hidden)
public struct QueueRouter: Sendable {
    public var appleMusic: (any QueueProvider)?
    public var spotify: (any QueueProvider)?
    public var pearDesktop: (any QueueProvider)?
    /// Preferences → Music → YouTube Music companion (off by default).
    public var pearDesktopEnabled: Bool

    public init(appleMusic: (any QueueProvider)? = nil, spotify: (any QueueProvider)? = nil,
                pearDesktop: (any QueueProvider)? = nil, pearDesktopEnabled: Bool = false) {
        self.appleMusic = appleMusic
        self.spotify = spotify
        self.pearDesktop = pearDesktop
        self.pearDesktopEnabled = pearDesktopEnabled
    }

    public enum Route: Equatable, Sendable {
        case appleMusic, spotify, pearDesktop
        /// No provider: show this state directly.
        case fixed(QueueState)
    }

    public func route(for state: PlaybackState) -> Route {
        switch state.source {
        case .appleMusic:
            // music.apple.com in a browser exposes no playlist to AppleScript.
            guard !MusicSource.isBrowser(state.bundleID), appleMusic != nil else { return .fixed(.unavailable) }
            return .appleMusic
        case .spotify:
            // The Web API queue covers the desktop app and the web player alike.
            return spotify == nil ? .fixed(.needsSpotifyKey) : .spotify
        case .youTubeMusic:
            guard pearDesktopEnabled, state.bundleID == PearDesktopQueue.bundleID, pearDesktop != nil else { return .fixed(.unavailable) }
            return .pearDesktop
        default:
            return .fixed(.unavailable)
        }
    }

    public func provider(for state: PlaybackState) -> (any QueueProvider)? {
        switch route(for: state) {
        case .appleMusic: appleMusic
        case .spotify: spotify
        case .pearDesktop: pearDesktop
        case .fixed: nil
        }
    }

    /// Capabilities of the routed provider (none when there is none).
    public func capabilities(for state: PlaybackState) -> QueueCapabilities {
        provider(for: state)?.capabilities ?? .none
    }

    public func queue(for state: PlaybackState) async -> QueueState {
        if case .fixed(let s) = route(for: state) { return s }
        return await provider(for: state)?.queue(for: state) ?? .unavailable
    }
}
