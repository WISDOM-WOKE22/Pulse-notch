import Foundation

/// What a queue source can do besides listing (MUSIC.md §4.4). The UI hides, never disables,
/// actions that are missing here.
public struct QueueCapabilities: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let playNow = QueueCapabilities(rawValue: 1 << 0)
    public static let remove = QueueCapabilities(rawValue: 1 << 1)
    public static let reorder = QueueCapabilities(rawValue: 1 << 2)
    public static let clear = QueueCapabilities(rawValue: 1 << 3)
    public static let none: QueueCapabilities = []
}

public enum QueueActionError: Error, Equatable, Sendable {
    case unsupported
    case itemNotFound
    case failed(String)
}

/// One Up Next source. `queue(for:)` never throws: failures come back as `.failed`,
/// missing setup as `.needsSpotifyKey` / `.unavailable`.
public protocol QueueProvider: Sendable {
    var capabilities: QueueCapabilities { get }
    func queue(for state: PlaybackState) async -> QueueState
    func playNow(_ item: QueueItem) async throws
    func remove(_ item: QueueItem) async throws
    /// Indices into the items of the last returned `QueueState`.
    func move(from: Int, to: Int) async throws
    func clear() async throws
}

public extension QueueProvider {
    var capabilities: QueueCapabilities { .none }
    func playNow(_ item: QueueItem) async throws { throw QueueActionError.unsupported }
    func remove(_ item: QueueItem) async throws { throw QueueActionError.unsupported }
    func move(from: Int, to: Int) async throws { throw QueueActionError.unsupported }
    func clear() async throws { throw QueueActionError.unsupported }
}

/// Up to 20 songs are shown (MUSIC.md §4.1).
public enum QueueLimits {
    public static let maxItems = 20
}

/// Where secrets for queue sources live (Spotify client id + tokens, Pear Desktop token).
/// The default is the Keychain; tests use `InMemoryTokenStore`.
public protocol TokenStore: Sendable {
    func value(for account: String) -> String?
    func setValue(_ value: String?, for account: String)
}

public enum TokenAccount {
    public static let spotifyClientID = "spotify.clientID"
    public static let spotifyToken = "spotify.token"
    public static let pearDesktopToken = "peardesktop.token"
}

/// Memory-only store (tests, previews).
public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String]

    public init(_ values: [String: String] = [:]) { self.values = values }

    public func value(for account: String) -> String? {
        lock.withLock { values[account] }
    }

    public func setValue(_ value: String?, for account: String) {
        lock.withLock { values[account] = value }
    }
}
