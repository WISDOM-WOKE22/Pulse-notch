import Foundation

/// Spotify Up Next through the Web API with the user's own key (MUSIC.md §4.2):
/// `GET /v1/me/player/queue`. Read-only for now (play-now and add need Premium).
///
/// Rate limits: a 429 sets `retryAfter` (from the `Retry-After` header) and, until then, calls
/// return the last good queue without touching the network. A `QUOTA_EXCEEDED` body sets
/// `quotaExceeded` and stops all requests until `resetLimits()` (new key / user action).
/// Poll every 2 s only while the notch is open (the caller owns the timer).
public actor SpotifyQueue: QueueProvider {
    public static let defaultAPIBase = URL(string: "https://api.spotify.com/v1")!
    static let defaultRetryAfter: TimeInterval = 5

    public nonisolated var capabilities: QueueCapabilities { .none }

    /// Don't call Spotify again before this time.
    public private(set) var retryAfter: Date?
    public private(set) var quotaExceeded = false
    private var last: QueueState?

    let auth: SpotifyAuth
    let transport: any HTTPTransport
    let apiBase: URL
    let now: @Sendable () -> Date

    public init(auth: SpotifyAuth, transport: any HTTPTransport = URLSessionTransport(),
                apiBase: URL = SpotifyQueue.defaultAPIBase, now: @escaping @Sendable () -> Date = Date.init) {
        self.auth = auth
        self.transport = transport
        self.apiBase = apiBase
        self.now = now
    }

    public func resetLimits() {
        retryAfter = nil
        quotaExceeded = false
    }

    public func queue(for state: PlaybackState) async -> QueueState {
        if quotaExceeded { return .failed(Self.quotaMessage) }
        if let until = retryAfter, now() < until { return last ?? .failed(Self.slowDownMessage) }
        do {
            let q = try await fetchQueue()
            last = q
            return q
        } catch SpotifyError.notConfigured, SpotifyError.notSignedIn {
            last = nil
            return .needsSpotifyKey
        } catch SpotifyError.rateLimited {
            return last ?? .failed(Self.slowDownMessage)
        } catch SpotifyError.quotaExceeded {
            return .failed(Self.quotaMessage)
        } catch SpotifyError.unauthorized {
            return .failed("Spotify sign-in expired. Reconnect in Preferences → Music.")
        } catch {
            return .failed("Couldn't load the Spotify queue.")
        }
    }

    static let quotaMessage = "Your Spotify key reached its API quota. Up Next is paused."
    static let slowDownMessage = "Spotify asked PulseNotch to slow down. Up Next will refresh shortly."

    /// Throwing variant of `queue(for:)`.
    public func fetchQueue() async throws -> QueueState {
        if quotaExceeded { throw SpotifyError.quotaExceeded }
        var token = try await auth.accessToken()
        var (data, response) = try await get("me/player/queue", token: token)
        if response.statusCode == 401 {
            token = try await auth.refresh().accessToken
            (data, response) = try await get("me/player/queue", token: token)
            if response.statusCode == 401 { throw SpotifyError.unauthorized }
        }
        if Self.isQuotaExceeded(data) {
            quotaExceeded = true
            throw SpotifyError.quotaExceeded
        }
        switch response.statusCode {
        case 200:
            retryAfter = nil
            return try Self.parse(data)
        case 204:
            retryAfter = nil
            return .queue(context: nil, items: [], canPlayNow: false, canReorder: false)
        case 429:
            let wait = Self.retryAfter(response)
            retryAfter = now().addingTimeInterval(wait)
            throw SpotifyError.rateLimited(retryAfter: wait)
        default:
            throw SpotifyError.http(status: response.statusCode)
        }
    }

    private func get(_ path: String, token: String) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: apiBase.appending(path: path))
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        return try await transport.data(for: req)
    }

    static func retryAfter(_ response: HTTPURLResponse) -> TimeInterval {
        response.value(forHTTPHeaderField: "Retry-After")
            .flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            .map { max(1, $0) } ?? defaultRetryAfter
    }

    /// ⚠︎ verify the exact shape: we look for `QUOTA_EXCEEDED` anywhere in an error body
    /// (`error.reason`, `error.message` or a bare string).
    static func isQuotaExceeded(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count < 64 * 1024 else { return false }
        return String(decoding: data, as: UTF8.self).contains("QUOTA_EXCEEDED")
    }

    // MARK: Parsing

    struct Response: Decodable {
        var currentlyPlaying: Item?
        var queue: [Item]?
    }

    /// TrackObject or EpisodeObject; every field optional so one odd item can't sink the list.
    struct Item: Decodable {
        struct Artist: Decodable { var name: String? }
        struct Image: Decodable { var url: String?; var width: Int?; var height: Int? }
        struct Album: Decodable { var name: String?; var images: [Image]? }
        struct Show: Decodable { var name: String?; var publisher: String?; var images: [Image]? }
        var id: String?
        var uri: String?
        var name: String?
        var durationMs: Double?
        var type: String?
        var artists: [Artist]?
        var album: Album?
        var show: Show?
        var images: [Image]?
    }

    static func parse(_ data: Data) throws -> QueueState {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        guard let r = try? d.decode(Response.self, from: data) else { throw SpotifyError.invalidResponse }
        let items = (r.queue ?? []).prefix(QueueLimits.maxItems).enumerated().compactMap { n, item -> QueueItem? in
            guard let name = item.name else { return nil }
            let isEpisode = item.type == "episode" || item.show != nil
            let artist = isEpisode
                ? (item.show?.publisher ?? item.show?.name ?? "")
                : (item.artists ?? []).compactMap(\.name).joined(separator: ", ")
            let album = isEpisode ? (item.show?.name ?? "") : (item.album?.name ?? "")
            let uri = item.uri ?? item.id.map { "spotify:\(isEpisode ? "episode" : "track"):\($0)" }
            let track = Track(title: name, artist: artist, album: album,
                              duration: (item.durationMs ?? 0) / 1000, id: uri)
            let images = item.album?.images ?? item.images ?? item.show?.images ?? []
            // Duplicates are allowed in a Spotify queue, so the row id includes the position.
            return QueueItem(id: "sp:\(n):\(uri ?? name)", track: track, artworkURL: thumbnail(images))
        }
        return .queue(context: nil, items: items, canPlayNow: false, canReorder: false)
    }

    /// Smallest image at least 64 px wide (Spotify lists 640, 300, 64), else the largest.
    static func thumbnail(_ images: [Item.Image]) -> URL? {
        let valid = images.compactMap { img -> (URL, Int)? in
            guard let s = img.url, let u = URL(string: s) else { return nil }
            return (u, img.width ?? 0)
        }
        if let small = valid.filter({ $0.1 >= 64 }).min(by: { $0.1 < $1.1 }) { return small.0 }
        return valid.max(by: { $0.1 < $1.1 })?.0
    }
}
