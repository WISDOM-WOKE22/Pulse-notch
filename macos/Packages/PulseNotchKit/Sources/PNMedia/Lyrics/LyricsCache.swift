import Foundation

/// In-memory lyrics cache (MUSIC.md §5.5). Keyed by (artist, title, album, duration rounded to
/// 2 s), LRU of 30 songs; `.notFound` and `.instrumental` expire after 1 hour. Never on disk.
public struct LyricsCache: Sendable {
    public struct Key: Hashable, Sendable {
        public var artist: String
        public var title: String
        public var album: String
        /// Duration in 2-second buckets.
        public var durationBucket: Int

        public init(_ track: Track) {
            artist = TitleNormalizer.matchKey(TitleNormalizer.normalize(artist: track.artist))
            title = TitleNormalizer.matchKey(TitleNormalizer.normalize(title: track.title))
            album = TitleNormalizer.matchKey(track.album)
            durationBucket = Int((track.duration / 2).rounded())
        }
    }

    public static let defaultCapacity = 30
    public static let missLifetime: TimeInterval = 60 * 60

    let capacity: Int
    let missLifetime: TimeInterval
    let now: @Sendable () -> Date
    private var entries: [Key: (result: LyricsResult, storedAt: Date)] = [:]
    /// Least recently used first.
    private var order: [Key] = []

    public init(capacity: Int = LyricsCache.defaultCapacity, missLifetime: TimeInterval = LyricsCache.missLifetime,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.capacity = capacity
        self.missLifetime = missLifetime
        self.now = now
    }

    public var count: Int { entries.count }

    public mutating func get(_ track: Track) -> LyricsResult? {
        let key = Key(track)
        guard let entry = entries[key] else { return nil }
        switch entry.result {
        case .notFound, .instrumental:
            if now().timeIntervalSince(entry.storedAt) >= missLifetime {
                remove(key)
                return nil
            }
        default: break
        }
        touch(key)
        return entry.result
    }

    public mutating func put(_ result: LyricsResult, for track: Track) {
        let key = Key(track)
        entries[key] = (result, now())
        touch(key)
        while order.count > capacity {
            let evicted = order.removeFirst()
            entries[evicted] = nil
        }
    }

    public mutating func clear() {
        entries.removeAll()
        order.removeAll()
    }

    private mutating func touch(_ key: Key) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private mutating func remove(_ key: Key) {
        entries[key] = nil
        order.removeAll { $0 == key }
    }
}
