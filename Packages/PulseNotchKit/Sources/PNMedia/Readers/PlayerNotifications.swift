import Foundation

/// Music.app and Spotify post a distributed notification on every change (MUSIC.md §2). Reading
/// these needs no permission, so they're the instant, always-on part of the per-app sources.
public enum PlayerNotifications {
    public static let music = Notification.Name("com.apple.Music.playerInfo")
    public static let spotify = Notification.Name("com.spotify.client.PlaybackStateChanged")

    public enum Parsed: Equatable, Sendable {
        case state(PlaybackState)
        /// Player stopped or quit: drop that app's state.
        case stopped(bundleID: String)
    }

    /// Spotify: `Name`, `Artist`, `Album`, `Duration` (ms), `Playback Position` (s), `Player State`,
    /// `Track ID`, `Starred`. ⚠︎ verify keys per Spotify version (fixture-tested only).
    public static func parseSpotify(_ info: [AnyHashable: Any], now: Date = Date()) -> Parsed? {
        let bundle = "com.spotify.client"
        guard let stateText = info["Player State"] as? String else { return nil }
        if stateText == "Stopped" { return .stopped(bundleID: bundle) }
        guard let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let track = Track(title: title, artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                          duration: number(info["Duration"]).map { $0 / 1000 } ?? 0,
                          id: info["Track ID"] as? String)
        return .state(PlaybackState(bundleID: bundle, source: .spotify, track: track, isPlaying: stateText == "Playing",
                                    elapsed: number(info["Playback Position"]) ?? 0, timestamp: now,
                                    liked: (info["Starred"] as? Bool), capabilities: [.playPause, .skip, .seek, .shuffle, .repeatMode]))
    }

    /// Music.app: `Name`, `Artist`, `Album`, `Total Time` (ms), `Player State`, `PersistentID`.
    /// It doesn't send the position: `elapsed` is nil-safe 0 until AppleScript fills it in.
    public static func parseMusic(_ info: [AnyHashable: Any], now: Date = Date()) -> Parsed? {
        let bundle = "com.apple.Music"
        guard let stateText = info["Player State"] as? String else { return nil }
        if stateText == "Stopped" { return .stopped(bundleID: bundle) }
        guard let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let pid = info["PersistentID"].map { "\($0)" }
        let track = Track(title: title, artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                          duration: number(info["Total Time"]).map { $0 / 1000 } ?? 0, id: pid)
        return .state(PlaybackState(bundleID: bundle, source: .appleMusic, track: track, isPlaying: stateText == "Playing",
                                    elapsed: 0, timestamp: now, capabilities: [.playPause, .skip, .seek, .like, .shuffle, .repeatMode]))
    }

    static func number(_ any: Any?) -> Double? {
        switch any {
        case let d as Double: d
        case let i as Int: Double(i)
        case let n as NSNumber: n.doubleValue
        case let s as String: Double(s)
        default: nil
        }
    }
}

/// Listens for both notifications and hands parsed results to `onChange` on the main actor.
@MainActor
public final class PlayerNotificationReader {
    public var onChange: ((PlayerNotifications.Parsed, _ positionKnown: Bool) -> Void)?
    private var tokens: [any NSObjectProtocol] = []

    public init() {}

    public func start() {
        let center = DistributedNotificationCenter.default()
        tokens.append(center.addObserver(forName: PlayerNotifications.spotify, object: nil, queue: .main) { [weak self] n in
            let info = n.userInfo ?? [:]
            let parsed = PlayerNotifications.parseSpotify(info)
            MainActor.assumeIsolated { if let parsed { self?.onChange?(parsed, true) } }
        })
        tokens.append(center.addObserver(forName: PlayerNotifications.music, object: nil, queue: .main) { [weak self] n in
            let info = n.userInfo ?? [:]
            let parsed = PlayerNotifications.parseMusic(info)
            MainActor.assumeIsolated { if let parsed { self?.onChange?(parsed, false) } }
        })
    }

    public func stop() {
        tokens.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        tokens = []
    }
}
