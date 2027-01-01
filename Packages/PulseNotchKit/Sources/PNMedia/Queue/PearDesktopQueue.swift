import Foundation

/// YouTube Music through **Pear Desktop** (formerly th-ch/youtube-music) and its API Server plugin
/// on 127.0.0.1:26538 (MUSIC.md §4.3). Only used when the user turns the companion on.
///
/// ⚠︎ UNVERIFIED: written without the plugin's schema at hand. Every endpoint, method, body and
/// response shape below is a best guess and must be checked against a running Pear Desktop:
/// - `GET  /api/v1/queue`                → queue JSON (YouTube `playlistPanelVideoRenderer` items or flat objects)
/// - `POST /auth/{clientId}`             → `{ "accessToken": "…" }` after the user approves in the app
/// - `PATCH /api/v1/queue` `{index}`      → play the item at `index` now
/// - `PATCH /api/v1/queue/{index}` `{toIndex}` → move
/// - `DELETE /api/v1/queue/{index}`      → remove
/// - `DELETE /api/v1/queue`              → clear
/// The parser is deliberately tolerant: it walks the whole document and takes anything that looks
/// like a queue row.
public actor PearDesktopQueue: QueueProvider {
    public static let defaultBaseURL = URL(string: "http://127.0.0.1:26538")!
    public static let bundleID = "com.github.th-ch.youtube-music"
    public static let clientID = "pulsenotch"

    public nonisolated var capabilities: QueueCapabilities { [.playNow, .remove, .reorder, .clear] }

    let baseURL: URL
    let store: any TokenStore
    let transport: any HTTPTransport
    /// Absolute queue index of each row in the last returned state.
    private var window: [Int] = []

    public init(store: any TokenStore = KeychainTokenStore(), transport: any HTTPTransport = URLSessionTransport(),
                baseURL: URL = PearDesktopQueue.defaultBaseURL) {
        self.store = store
        self.transport = transport
        self.baseURL = baseURL
    }

    public var hasToken: Bool { store.value(for: TokenAccount.pearDesktopToken) != nil }

    /// Asks Pear Desktop for a token (the user approves a prompt in the app once); stores it in
    /// the token store. ⚠︎ unverified endpoint and response key.
    public func requestToken() async throws {
        let (data, response) = try await send("POST", "auth/\(Self.clientID)", body: nil, auth: false)
        guard response.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = (obj["accessToken"] ?? obj["access_token"] ?? obj["token"]) as? String, !token.isEmpty
        else { throw QueueActionError.failed("Pear Desktop didn't grant access (\(response.statusCode)).") }
        store.setValue(token, for: TokenAccount.pearDesktopToken)
    }

    public func forgetToken() { store.setValue(nil, for: TokenAccount.pearDesktopToken) }

    public func queue(for state: PlaybackState) async -> QueueState {
        do {
            let (data, response) = try await send("GET", "api/v1/queue", body: nil)
            switch response.statusCode {
            case 200: break
            case 401, 403: return .failed("Allow PulseNotch in Pear Desktop's API Server settings.")
            default: return .failed("Pear Desktop returned an error (\(response.statusCode)).")
            }
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                return .failed("Pear Desktop sent a queue PulseNotch can't read.")
            }
            let rows = Self.extractRows(json)
            let upcoming = Self.upcoming(rows, current: state.track)
            window = upcoming.map(\.index)
            let items = upcoming.map { row in
                QueueItem(id: "pear:\(row.index):\(row.videoId ?? "")",
                          track: Track(title: row.title, artist: row.artist, album: row.album,
                                       duration: row.duration, id: row.videoId),
                          artworkURL: row.artwork)
            }
            return .queue(context: nil, items: items, canPlayNow: true, canReorder: true)
        } catch {
            return .failed("Pear Desktop's API Server isn't reachable on 127.0.0.1:26538.")
        }
    }

    public func playNow(_ item: QueueItem) async throws {
        try await expectOK(send("PATCH", "api/v1/queue", body: ["index": absoluteIndex(item)]))
    }

    public func remove(_ item: QueueItem) async throws {
        try await expectOK(send("DELETE", "api/v1/queue/\(absoluteIndex(item))", body: nil))
    }

    public func move(from: Int, to: Int) async throws {
        guard window.indices.contains(from), window.indices.contains(to) else { throw QueueActionError.itemNotFound }
        try await expectOK(send("PATCH", "api/v1/queue/\(window[from])", body: ["toIndex": window[to]]))
    }

    public func clear() async throws {
        try await expectOK(send("DELETE", "api/v1/queue", body: nil))
    }

    // MARK: HTTP

    private func absoluteIndex(_ item: QueueItem) throws -> Int {
        let parts = item.id.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts[0] == "pear", let i = Int(parts[1]) else { throw QueueActionError.itemNotFound }
        return i
    }

    private func expectOK(_ r: (Data, HTTPURLResponse)) throws {
        guard (200..<300).contains(r.1.statusCode) else { throw QueueActionError.failed("Pear Desktop returned \(r.1.statusCode).") }
    }

    private func send(_ method: String, _ path: String, body: [String: Int]?, auth: Bool = true) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: baseURL.appending(path: path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if auth, let token = store.value(for: TokenAccount.pearDesktopToken) {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return try await transport.data(for: req)
    }

    // MARK: Tolerant parsing

    struct Row: Equatable {
        var index: Int
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval
        var videoId: String?
        var artwork: URL?
        var selected: Bool
    }

    /// Every queue-row-looking object in document order, numbered from 0.
    static func extractRows(_ json: Any) -> [Row] {
        var rows: [Row] = []
        func walk(_ node: Any) {
            if let array = node as? [Any] {
                array.forEach(walk)
            } else if let dict = node as? [String: Any] {
                if let renderer = dict["playlistPanelVideoRenderer"] as? [String: Any] {
                    if let r = rendererRow(renderer, index: rows.count) { rows.append(r) }
                } else if let r = flatRow(dict, index: rows.count) {
                    rows.append(r)
                } else {
                    // Sorted keys keep the walk deterministic; `items` / `queue` usually hold the list.
                    for key in dict.keys.sorted() { walk(dict[key]!) }
                }
            }
        }
        walk(json)
        return rows
    }

    /// YouTube's `playlistPanelVideoRenderer`.
    static func rendererRow(_ r: [String: Any], index: Int) -> Row? {
        guard let title = text(r["title"]), !title.isEmpty else { return nil }
        // longBylineText runs: "Artist • Album • 2019" (⚠︎ heuristic); shortBylineText: "Artist".
        let long = text(r["longBylineText"]) ?? ""
        let parts = long.components(separatedBy: " • ")
        let artist = text(r["shortBylineText"]) ?? parts.first ?? ""
        let album = parts.count >= 3 ? parts[1] : ""
        let thumbs = ((r["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]) ?? []
        let art = thumbs.last.flatMap { ($0["url"] as? String).flatMap(URL.init(string:)) }
        return Row(index: index, title: title, artist: artist, album: album,
                   duration: duration(text(r["lengthText"]).map { $0 as Any } ?? r["lengthSeconds"]),
                   videoId: r["videoId"] as? String, artwork: art,
                   selected: (r["selected"] as? Bool) ?? false)
    }

    /// A plain object: `{title, author|artist, album?, duration|songDuration, videoId, imageSrc?, selected?}`.
    static func flatRow(_ d: [String: Any], index: Int) -> Row? {
        guard let title = d["title"] as? String, !title.isEmpty,
              d["videoId"] != nil || d["author"] != nil || d["artist"] != nil else { return nil }
        let artist = (d["author"] ?? d["artist"]) as? String ?? ""
        let artURL = (d["imageSrc"] ?? d["thumbnailUrl"] ?? d["thumbnail"]) as? String
        return Row(index: index, title: title, artist: artist, album: (d["album"] as? String) ?? "",
                   duration: duration(d["duration"] ?? d["songDuration"] ?? d["lengthSeconds"]),
                   videoId: d["videoId"] as? String, artwork: artURL.flatMap(URL.init(string:)),
                   selected: (d["selected"] as? Bool) ?? (d["isCurrent"] as? Bool) ?? false)
    }

    /// Rows after the current one, up to 20. Current = the `selected` row, else the first row
    /// matching the playing title, else none (everything is upcoming).
    static func upcoming(_ rows: [Row], current: Track) -> [Row] {
        let key = TitleNormalizer.matchKey(current.title)
        let currentPos = rows.firstIndex(where: \.selected)
            ?? (key.isEmpty ? nil : rows.firstIndex { TitleNormalizer.matchKey($0.title) == key })
        let start = currentPos.map { $0 + 1 } ?? 0
        guard start < rows.count else { return [] }
        return Array(rows[start...].prefix(QueueLimits.maxItems))
    }

    /// `{simpleText}`, `{runs:[{text}]}` or a string.
    static func text(_ any: Any?) -> String? {
        if let s = any as? String { return s }
        guard let d = any as? [String: Any] else { return nil }
        if let s = d["simpleText"] as? String { return s }
        if let runs = d["runs"] as? [[String: Any]] { return runs.compactMap { $0["text"] as? String }.joined() }
        return nil
    }

    /// Seconds from a number, `"245"`, `"4:05"` or `"1:02:03"`.
    static func duration(_ any: Any?) -> TimeInterval {
        if let n = any as? NSNumber { return n.doubleValue }
        guard let s = (any as? String)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return 0 }
        if let v = Double(s) { return v }
        let parts = s.split(separator: ":").compactMap { Double($0) }
        guard parts.count >= 2 else { return 0 }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}
