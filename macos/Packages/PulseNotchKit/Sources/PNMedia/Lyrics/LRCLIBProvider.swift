import Foundation

/// What a lyrics lookup found (MUSIC.md §5).
public enum LyricsResult: Sendable, Equatable {
    case synced(LyricTimeline)
    case plain(LyricTimeline)
    case instrumental
    case notFound
}

public enum LyricsProviderError: Error, Equatable, Sendable {
    /// The server said 429. `retryAfter` from the header, in seconds, when present.
    case rateLimited(retryAfter: TimeInterval?)
    /// Our own token bucket is empty (we would exceed ~90 requests/min). Try again later.
    case clientRateLimited
    case server(status: Int)
    case http(status: Int)
    case invalidResponse
}

/// A lyrics source. `attribution` is shown in the lyrics footer (MUSIC.md §5.4).
public protocol LyricsProvider: Sendable {
    var attribution: String { get }
    func lookup(_ track: Track) async throws -> LyricsResult
}

/// Client-side token bucket (LRCLIB asks for about 90 requests/min).
public actor TokenBucket {
    let capacity: Double
    let refillPerSecond: Double
    let now: @Sendable () -> Date
    private var tokens: Double
    private var last: Date

    public init(capacity: Int = 90, perMinute: Int = 90, now: @escaping @Sendable () -> Date = Date.init) {
        self.capacity = Double(capacity)
        self.refillPerSecond = Double(perMinute) / 60
        self.now = now
        self.tokens = Double(capacity)
        self.last = now()
    }

    /// Takes one token; false when the bucket is empty.
    public func take() -> Bool {
        let t = now()
        tokens = min(capacity, tokens + max(0, t.timeIntervalSince(last)) * refillPerSecond)
        last = t
        guard tokens >= 1 else { return false }
        tokens -= 1
        return true
    }
}

/// LRCLIB (https://lrclib.net), the opt-in community library (MUSIC.md §5.1–5.2). No key; sends an
/// identifying User-Agent. **No licence is granted for its lyrics**: callers keep it opt-in.
///
/// Flow: `GET /api/get` with the normalised title, artist, album and rounded duration; accept only
/// if the duration is within ±2 s. Otherwise `GET /api/search` (track_name + artist_name) and pick
/// the closest duration within ±3 s. `instrumental` → `.instrumental`.
public struct LRCLIBProvider: LyricsProvider {
    public static let name = "LRCLIB"
    public static let defaultBaseURL = URL(string: "https://lrclib.net")!
    public static let productURL = "https://pulsenotch.app"
    static let getTolerance: TimeInterval = 2
    static let searchTolerance: TimeInterval = 3

    public var attribution: String { Self.name }
    public let userAgent: String
    let transport: any HTTPTransport
    let baseURL: URL
    let bucket: TokenBucket

    public init(version: String, transport: any HTTPTransport = URLSessionTransport(),
                baseURL: URL = LRCLIBProvider.defaultBaseURL, rateLimiter: TokenBucket = TokenBucket()) {
        self.userAgent = "PulseNotch/\(version) (\(Self.productURL))"
        self.transport = transport
        self.baseURL = baseURL
        self.bucket = rateLimiter
    }

    /// One LRCLIB record (`/api/get` returns one, `/api/search` an array of them).
    struct Record: Decodable, Equatable {
        var id: Int?
        var trackName: String?
        var artistName: String?
        var albumName: String?
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?
    }

    public func lookup(_ track: Track) async throws -> LyricsResult {
        let title = TitleNormalizer.normalize(title: track.title)
        let artist = TitleNormalizer.normalize(artist: track.artist)
        let album = TitleNormalizer.normalize(album: track.album)
        let duration = track.duration

        if duration > 0 {
            var items = [URLQueryItem(name: "track_name", value: title),
                         URLQueryItem(name: "artist_name", value: artist)]
            if !album.isEmpty { items.append(.init(name: "album_name", value: album)) }
            items.append(.init(name: "duration", value: String(Int(duration.rounded()))))
            if let (data, status) = try await request("/api/get", items), status == 200 {
                guard let record = try? JSONDecoder().decode(Record.self, from: data) else { throw LyricsProviderError.invalidResponse }
                if let d = record.duration, abs(d - duration) <= Self.getTolerance, let result = Self.result(record, duration: duration) {
                    return result
                }
            }
        }

        let items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        guard let (data, status) = try await request("/api/search", items), status == 200 else { return .notFound }
        guard let records = try? JSONDecoder().decode([Record].self, from: data) else { throw LyricsProviderError.invalidResponse }
        guard let best = Self.pick(records, duration: duration) else { return .notFound }
        return Self.result(best, duration: duration) ?? .notFound
    }

    /// Closest duration within ±3 s; synced lyrics win ties. With an unknown track duration, the
    /// first record that has lyrics (or is instrumental).
    static func pick(_ records: [Record], duration: TimeInterval) -> Record? {
        let usable = records.filter { $0.instrumental == true || !($0.syncedLyrics ?? "").isEmpty || !($0.plainLyrics ?? "").isEmpty }
        guard duration > 0 else { return usable.first }
        return usable
            .compactMap { r -> (Record, Double)? in
                guard let d = r.duration else { return nil }
                let diff = abs(d - duration)
                return diff <= searchTolerance ? (r, diff) : nil
            }
            .min { a, b in
                if a.1 != b.1 { return a.1 < b.1 }
                return !(a.0.syncedLyrics ?? "").isEmpty && (b.0.syncedLyrics ?? "").isEmpty
            }?.0
    }

    static func result(_ r: Record, duration: TimeInterval) -> LyricsResult? {
        if r.instrumental == true { return .instrumental }
        if let synced = r.syncedLyrics, !synced.isEmpty,
           let timeline = LyricsParser.parseLRC(synced, duration: duration > 0 ? duration : (r.duration ?? 0)),
           !timeline.lines.isEmpty {
            return .synced(timeline)
        }
        if let plain = r.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .plain(LyricsParser.parsePlain(plain))
        }
        return nil
    }

    /// nil for 404. Throws for 429 / 5xx / other failures.
    private func request(_ path: String, _ items: [URLQueryItem]) async throws -> (Data, Int)? {
        guard await bucket.take() else { throw LyricsProviderError.clientRateLimited }
        var comps = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        comps.queryItems = items
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "GET"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await transport.data(for: req)
        switch response.statusCode {
        case 200: return (data, 200)
        case 404: return nil
        case 429:
            let retry = response.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            throw LyricsProviderError.rateLimited(retryAfter: retry)
        case 500...599: throw LyricsProviderError.server(status: response.statusCode)
        default: throw LyricsProviderError.http(status: response.statusCode)
        }
    }
}
