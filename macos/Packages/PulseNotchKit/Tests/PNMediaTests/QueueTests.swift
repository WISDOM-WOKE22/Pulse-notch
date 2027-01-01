import Foundation
import Testing
@testable import PNMedia

// MARK: - Helpers

private func fixture(_ name: String) throws -> Data {
    let base = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return try Data(contentsOf: base.appending(path: "queue").appending(path: name))
}

private final class StubTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest, Int) throws -> (Int, Data, [String: String])
    private let lock = NSLock()
    private let handler: Handler
    private var _requests: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { _requests } }

    /// The handler also gets the 0-based call number.
    init(_ handler: @escaping Handler) { self.handler = handler }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let n = lock.withLock { _requests.append(request); return _requests.count - 1 }
        let (status, data, headers) = try handler(request, n)
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!)
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t = Date(timeIntervalSince1970: 2_000_000)
    var now: Date { lock.withLock { t } }
    func advance(_ s: TimeInterval) { lock.withLock { t += s } }
}

private func form(_ r: URLRequest) -> [String: String] {
    var c = URLComponents()
    c.percentEncodedQuery = String(decoding: r.httpBody ?? Data(), as: UTF8.self)
    var out: [String: String] = [:]
    for i in c.queryItems ?? [] { out[i.name] = i.value }
    return out
}

private func playback(_ bundleID: String, source: MusicSource? = nil, title: String = "Neon Harbor") -> PlaybackState {
    PlaybackState(bundleID: bundleID, source: source, track: Track(title: title, artist: "The Placeholders", duration: 201), isPlaying: true)
}

private struct CannedRunner: AppleScriptRunner {
    let output: String
    var error: AppleScriptError?
    @MainActor func run(_ source: String) throws -> String {
        if let error { throw error }
        return output
    }
}

/// Fixed answer, for router tests.
private struct FixedProvider: QueueProvider {
    let state: QueueState
    var capabilities: QueueCapabilities = .none
    func queue(for state: PlaybackState) async -> QueueState { self.state }
}

private let RS = "\u{1E}", US = "\u{1F}"

// MARK: - Apple Music

@Suite("AppleMusicPlaylistQueue")
struct AppleMusicQueueTests {
    @Test func parsesCannedScriptOutput() async {
        let rows = [
            ["Paper Kites", "The Placeholders", "Test Signals", "180.5", "ABCDEF0123456789"],
            ["Comma Locale", "Someone", "Album", "245,25", "1111111111111111"],
            ["Paper Kites", "The Placeholders", "Test Signals", "180.5", "ABCDEF0123456789"],
            ["broken row"],
        ].map { $0.joined(separator: US) }
        let output = (["PN1\(US)Road Trip\(US)3\(US)40"] + rows).joined(separator: RS)
        let q = AppleMusicPlaylistQueue(runner: CannedRunner(output: output))
        let state = await q.queue(for: playback("com.apple.Music"))
        guard case .fromPlaylist(let name, let items) = state else { Issue.record("got \(state)"); return }
        #expect(name == "Road Trip")
        #expect(items.count == 3)
        #expect(items[0].track == Track(title: "Paper Kites", artist: "The Placeholders", album: "Test Signals", duration: 180.5, id: "ABCDEF0123456789"))
        #expect(items[0].track.duration == 180.5)
        #expect(items[1].track.duration == 245.25)
        #expect(Set(items.map(\.id)).count == 3) // duplicates get distinct row ids
    }

    @Test func emptyOrForeignOutputIsUnavailable() async {
        #expect(await AppleMusicPlaylistQueue(runner: CannedRunner(output: "")).queue(for: playback("com.apple.Music")) == .unavailable)
        #expect(AppleMusicPlaylistQueue.parse("garbage") == .unavailable)
        // Not Apple Music → not asked at all.
        #expect(await AppleMusicPlaylistQueue(runner: CannedRunner(output: "PN1\(US)X")).queue(for: playback("com.spotify.client")) == .unavailable)
    }

    @Test func playlistAtEndHasNoItems() {
        #expect(AppleMusicPlaylistQueue.parse("PN1\(US)Mix\(US)40\(US)40") == .fromPlaylist(name: "Mix", items: []))
    }

    @Test func capsAtTwenty() {
        let rows = (0..<25).map { "T\($0)\(US)A\(US)B\(US)100\(US)PID\($0)" }
        let state = AppleMusicPlaylistQueue.parse((["PN1\(US)Big\(US)1\(US)99"] + rows).joined(separator: RS))
        #expect(state.items.count == 20)
    }

    @Test func automationDeniedMessage() async {
        let q = AppleMusicPlaylistQueue(runner: CannedRunner(output: "", error: AppleScriptError(number: -1743, message: "Not authorized")))
        guard case .failed(let msg) = await q.queue(for: playback("com.apple.Music")) else { Issue.record("expected failed"); return }
        #expect(msg.contains("Automation"))
    }

    @Test func scriptShape() {
        let s = AppleMusicPlaylistQueue.script
        #expect(s.hasPrefix("if application \"Music\" is not running then return \"\""))
        #expect(s.contains("ASCII character 30") && s.contains("ASCII character 31"))
        #expect(s.contains("persistent ID of t"))
        #expect(s.contains("idx + 20"))
    }
}

// MARK: - Spotify auth

@Suite("SpotifyAuth")
struct SpotifyAuthTests {
    @Test func pkceS256MatchesRFC7636Example() {
        // Expected value computed independently: printf %s <verifier> | openssl dgst -sha256 -binary | base64url.
        let p = PKCE(verifier: "dBjftJeZ4CVP-mJ92K1gg2yNgNx-0hVA7xtQ0HCnKbl")
        #expect(p.challenge == "kIfGCjQYfr0YHf4DDKz2DJ2qVJKjKVhOQtKo8l01xwI")
        let g = PKCE.generate()
        #expect(g.verifier.count == 64)
        #expect(!g.challenge.contains("=") && !g.challenge.contains("+") && !g.challenge.contains("/"))
        #expect(PKCE.randomState() != PKCE.randomState())
    }

    @Test func authorizeURL() throws {
        let auth = SpotifyAuth(store: InMemoryTokenStore(), transport: StubTransport { _, _ in (500, Data(), [:]) })
        let url = auth.authorizeURL(clientID: "cid", redirectURI: SpotifyAuth.redirectURI(port: 53682), state: "st", challenge: "ch")
        let c = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        var q: [String: String] = [:]
        for i in c.queryItems ?? [] { q[i.name] = i.value }
        #expect(c.host == "accounts.spotify.com" && c.path == "/authorize")
        #expect(q["client_id"] == "cid")
        #expect(q["response_type"] == "code")
        #expect(q["redirect_uri"] == "http://127.0.0.1:53682/callback")
        #expect(q["code_challenge_method"] == "S256")
        #expect(q["code_challenge"] == "ch")
        #expect(q["state"] == "st")
        #expect(q["scope"] == "user-read-playback-state user-modify-playback-state user-read-currently-playing")
    }

    @Test func callbackValidation() throws {
        #expect(try SpotifyAuth.validateCallback(["code": "abc", "state": "s1"], expectedState: "s1") == "abc")
        #expect(throws: SpotifyError.stateMismatch) { try SpotifyAuth.validateCallback(["code": "abc", "state": "x"], expectedState: "s1") }
        #expect(throws: SpotifyError.authorizationDenied("access_denied")) {
            try SpotifyAuth.validateCallback(["error": "access_denied", "state": "s1"], expectedState: "s1")
        }
    }

    @Test func parseLoopbackRequest() throws {
        let raw = Data("GET /callback?code=AQB%2Fx&state=abc HTTP/1.1\r\nHost: 127.0.0.1:5000\r\n\r\n".utf8)
        let r = try #require(LoopbackCallbackServer.parseRequest(raw))
        #expect(r.path == "/callback")
        #expect(r.query == ["code": "AQB/x", "state": "abc"])
        #expect(LoopbackCallbackServer.parseRequest(Data("POST /x HTTP/1.1\r\n".utf8)) == nil)
    }

    @Test func exchangeStoresTokenAndRefreshKeepsOldRefreshToken() async throws {
        let clock = TestClock()
        let store = InMemoryTokenStore([TokenAccount.spotifyClientID: "cid"])
        let tokenBody = try fixture("spotify-token.json")
        let stub = StubTransport { _, n in
            n == 0 ? (200, tokenBody, [:]) : (200, Data(#"{"access_token":"AT-2","expires_in":3600}"#.utf8), [:])
        }
        let auth = SpotifyAuth(store: store, transport: stub, now: { clock.now })
        try await auth.exchange(code: "CODE", verifier: "VERIFIER", redirectURI: "http://127.0.0.1:1234/callback")
        let req = stub.requests[0]
        #expect(req.url?.absoluteString == "https://accounts.spotify.com/api/token")
        #expect(req.httpMethod == "POST")
        #expect(req.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(form(req) == ["grant_type": "authorization_code", "code": "CODE", "redirect_uri": "http://127.0.0.1:1234/callback",
                              "client_id": "cid", "code_verifier": "VERIFIER"])
        #expect(await auth.isConnected)
        #expect(try await auth.accessToken() == "AT-new")
        #expect(stub.requests.count == 1)

        clock.advance(3600 - 30) // inside the 60 s skew → refresh
        #expect(try await auth.accessToken() == "AT-2")
        #expect(form(stub.requests[1]) == ["grant_type": "refresh_token", "refresh_token": "RT-new", "client_id": "cid"])
        #expect(await auth.token?.refreshToken == "RT-new")
    }

    @Test func invalidGrantSignsOut() async throws {
        let clock = TestClock()
        let store = InMemoryTokenStore([TokenAccount.spotifyClientID: "cid"])
        let stub = StubTransport { _, n in
            n == 0 ? (200, try fixture("spotify-token.json"), [:]) : (400, Data(#"{"error":"invalid_grant"}"#.utf8), [:])
        }
        let auth = SpotifyAuth(store: store, transport: stub, now: { clock.now })
        try await auth.exchange(code: "C", verifier: "V", redirectURI: "r")
        await #expect(throws: SpotifyError.notSignedIn) { try await auth.refresh() }
        #expect(store.value(for: TokenAccount.spotifyToken) == nil)
        #expect(store.value(for: TokenAccount.spotifyClientID) == "cid")
    }

    @Test func noKeyMeansNotConfigured() async {
        let auth = SpotifyAuth(store: InMemoryTokenStore(), transport: StubTransport { _, _ in (500, Data(), [:]) })
        await #expect(throws: SpotifyError.notConfigured) { try await auth.accessToken() }
        await auth.setClientID("  cid  ")
        #expect(await auth.clientID == "cid")
        await #expect(throws: SpotifyError.notSignedIn) { try await auth.accessToken() }
    }

    /// Loopback only (127.0.0.1): no external service is contacted.
    @Test(.timeLimit(.minutes(1)))
    func loopbackServerCapturesOneCallback() async throws {
        let server = LoopbackCallbackServer()
        let port = try await server.start()
        #expect(port > 0)
        async let captured = server.waitForCallback(timeout: 20)
        let session = URLSession(configuration: .ephemeral)
        let (_, miss) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/favicon.ico")!)
        #expect((miss as? HTTPURLResponse)?.statusCode == 404)
        let (body, response) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)/callback?code=XYZ&state=S")!)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: body, as: UTF8.self).contains("You can close this tab"))
        #expect(try await captured == ["code": "XYZ", "state": "S"])
        server.stop()
    }
}

// MARK: - Spotify queue

@Suite("SpotifyQueue")
struct SpotifyQueueTests {
    /// Signed-in auth whose token is valid for an hour.
    private func signedIn(_ clock: TestClock, store: InMemoryTokenStore = InMemoryTokenStore([TokenAccount.spotifyClientID: "cid"]),
                          refreshBody: Data = Data(#"{"access_token":"AT-refreshed","expires_in":3600}"#.utf8)) async throws -> SpotifyAuth {
        let tokenBody = try fixture("spotify-token.json")
        let stub = StubTransport { _, n in n == 0 ? (200, tokenBody, [:]) : (200, refreshBody, [:]) }
        let auth = SpotifyAuth(store: store, transport: stub, now: { clock.now })
        try await auth.exchange(code: "C", verifier: "V", redirectURI: "r")
        return auth
    }

    @Test func parsesQueueFixture() async throws {
        let clock = TestClock()
        let body = try fixture("spotify-queue.json")
        let api = StubTransport { _, _ in (200, body, [:]) }
        let q = SpotifyQueue(auth: try await signedIn(clock), transport: api, now: { clock.now })
        let state = await q.queue(for: playback("com.spotify.client"))
        guard case .queue(let context, let items, let canPlayNow, let canReorder) = state else { Issue.record("got \(state)"); return }
        #expect(context == nil && !canPlayNow && !canReorder)
        #expect(items.count == 3)
        #expect(items[0].track == Track(title: "Paper Kites", artist: "The Placeholders, Guest Singer", album: "Test Signals",
                                        duration: 180.5, id: "spotify:track:1aaa"))
        #expect(items[0].artworkURL?.absoluteString == "https://i.scdn.co/image/a64")
        #expect(items[1].artworkURL == nil)
        #expect(items[0].id != items[1].id)
        #expect(items[2].track.artist == "Placeholder Media")
        #expect(items[2].track.album == "Signal Talk")
        #expect(items[2].track.duration == 2400)
        #expect(items[2].artworkURL?.absoluteString == "https://i.scdn.co/image/ep300")
        let req = try #require(api.requests.first)
        #expect(req.url?.absoluteString == "https://api.spotify.com/v1/me/player/queue")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer AT-new")
    }

    @Test func noKeyNeedsSpotifyKey() async {
        let api = StubTransport { _, _ in (200, Data(), [:]) }
        let auth = SpotifyAuth(store: InMemoryTokenStore(), transport: api)
        #expect(await SpotifyQueue(auth: auth, transport: api).queue(for: playback("com.spotify.client")) == .needsSpotifyKey)
        #expect(api.requests.isEmpty)
    }

    @Test func unauthorizedRefreshesOnceThenRetries() async throws {
        let clock = TestClock()
        let body = try fixture("spotify-queue.json")
        let api = StubTransport { r, n in n == 0 ? (401, Data(), [:]) : (200, body, [:]) }
        let q = SpotifyQueue(auth: try await signedIn(clock), transport: api, now: { clock.now })
        let state = await q.queue(for: playback("com.spotify.client"))
        #expect(state.items.count == 3)
        #expect(api.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer AT-new", "Bearer AT-refreshed"])

        let always401 = StubTransport { _, _ in (401, Data(), [:]) }
        let q2 = SpotifyQueue(auth: try await signedIn(clock), transport: always401, now: { clock.now })
        await #expect(throws: SpotifyError.unauthorized) { try await q2.fetchQueue() }
        #expect(always401.requests.count == 2)
    }

    @Test func rateLimitHonoursRetryAfter() async throws {
        let clock = TestClock()
        let body = try fixture("spotify-queue.json")
        let api = StubTransport { _, n in
            switch n {
            case 0: (200, body, [:])
            case 1: (429, Data(#"{"error":{"status":429,"message":"API rate limit exceeded"}}"#.utf8), ["Retry-After": "7"])
            default: (200, body, [:])
            }
        }
        let q = SpotifyQueue(auth: try await signedIn(clock), transport: api, now: { clock.now })
        let first = await q.queue(for: playback("com.spotify.client"))
        let limited = await q.queue(for: playback("com.spotify.client"))
        #expect(limited == first) // last good queue while limited
        #expect(await q.retryAfter == clock.now.addingTimeInterval(7))
        _ = await q.queue(for: playback("com.spotify.client"))
        #expect(api.requests.count == 2) // no request before Retry-After
        clock.advance(8)
        _ = await q.queue(for: playback("com.spotify.client"))
        #expect(api.requests.count == 3)
        #expect(await q.retryAfter == nil)
    }

    @Test func quotaExceededStopsPolling() async throws {
        let clock = TestClock()
        let quota = try fixture("spotify-quota.json")
        let api = StubTransport { _, _ in (429, quota, ["Retry-After": "1"]) }
        let q = SpotifyQueue(auth: try await signedIn(clock), transport: api, now: { clock.now })
        await #expect(throws: SpotifyError.quotaExceeded) { try await q.fetchQueue() }
        #expect(await q.quotaExceeded)
        clock.advance(3600)
        guard case .failed(let msg) = await q.queue(for: playback("com.spotify.client")) else { Issue.record("expected failed"); return }
        #expect(msg.contains("quota"))
        #expect(api.requests.count == 1)
        await q.resetLimits()
        #expect(await q.quotaExceeded == false)
    }

    @Test func noContentIsEmptyQueue() async throws {
        let clock = TestClock()
        let api = StubTransport { _, _ in (204, Data(), [:]) }
        let q = SpotifyQueue(auth: try await signedIn(clock), transport: api, now: { clock.now })
        #expect(await q.queue(for: playback("com.spotify.client")) == .queue(context: nil, items: [], canPlayNow: false, canReorder: false))
    }
}

// MARK: - Pear Desktop

@Suite("PearDesktopQueue")
struct PearDesktopQueueTests {
    private let ytm = PearDesktopQueue.bundleID

    @Test func parsesRendererItemsAfterSelected() async throws {
        let body = try fixture("pear-renderer.json")
        let api = StubTransport { _, _ in (200, body, [:]) }
        let store = InMemoryTokenStore([TokenAccount.pearDesktopToken: "PEAR"])
        let q = PearDesktopQueue(store: store, transport: api)
        let state = await q.queue(for: playback(ytm))
        guard case .queue(_, let items, let canPlayNow, let canReorder) = state else { Issue.record("got \(state)"); return }
        #expect(canPlayNow && canReorder)
        #expect(items.map(\.track.title) == ["Paper Kites", "Long Mix"])
        #expect(items[0].track.artist == "The Placeholders")
        #expect(items[0].track.album == "Test Signals")
        #expect(items[0].track.duration == 180)
        #expect(items[0].track.id == "vid001")
        #expect(items[1].track.artist == "DJ Example")
        #expect(items[1].track.duration == 3723)
        let req = try #require(api.requests.first)
        #expect(req.url?.absoluteString == "http://127.0.0.1:26538/api/v1/queue")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer PEAR")
    }

    @Test func parsesFlatItemsMatchingCurrentTitle() async throws {
        let body = try fixture("pear-flat.json")
        let q = PearDesktopQueue(store: InMemoryTokenStore(), transport: StubTransport { _, _ in (200, body, [:]) })
        let state = await q.queue(for: playback(ytm, title: "neon harbor"))
        #expect(state.items.map(\.track.title) == ["Paper Kites", "Third"])
        #expect(state.items[0].track.duration == 180)
        #expect(state.items[0].track.album == "Test Signals")
        #expect(state.items[0].artworkURL?.absoluteString == "https://lh3.example/k")
        #expect(state.items[1].track.artist == "Someone")
        #expect(state.items[1].track.duration == 150)
    }

    @Test func actionsUseAbsoluteIndices() async throws {
        let body = try fixture("pear-renderer.json")
        let api = StubTransport { r, _ in r.httpMethod == "GET" ? (200, body, [:]) : (204, Data(), [:]) }
        let q = PearDesktopQueue(store: InMemoryTokenStore(), transport: api)
        let items = await q.queue(for: playback(ytm)).items
        try await q.playNow(items[1])
        try await q.remove(items[0])
        try await q.move(from: 1, to: 0)
        try await q.clear()
        let calls = api.requests.dropFirst().map { "\($0.httpMethod!) \($0.url!.path) \(String(decoding: $0.httpBody ?? Data(), as: UTF8.self))" }
        #expect(calls == ["PATCH /api/v1/queue {\"index\":2}", "DELETE /api/v1/queue/1 ", "PATCH /api/v1/queue/2 {\"toIndex\":1}", "DELETE /api/v1/queue "])
        await #expect(throws: QueueActionError.itemNotFound) { try await q.move(from: 5, to: 0) }
    }

    @Test func authFailureAndUnreachable() async {
        let denied = PearDesktopQueue(store: InMemoryTokenStore(), transport: StubTransport { _, _ in (401, Data(), [:]) })
        guard case .failed = await denied.queue(for: playback(ytm)) else { Issue.record("expected failed"); return }
        let down = PearDesktopQueue(store: InMemoryTokenStore(), transport: StubTransport { _, _ in throw URLError(.cannotConnectToHost) })
        guard case .failed(let msg) = await down.queue(for: playback(ytm)) else { Issue.record("expected failed"); return }
        #expect(msg.contains("26538"))
    }

    @Test func requestTokenStoresIt() async throws {
        let store = InMemoryTokenStore()
        let api = StubTransport { _, _ in (200, Data(#"{"accessToken":"TKN"}"#.utf8), [:]) }
        let q = PearDesktopQueue(store: store, transport: api)
        try await q.requestToken()
        #expect(store.value(for: TokenAccount.pearDesktopToken) == "TKN")
        #expect(api.requests.first?.url?.path == "/auth/pulsenotch")
        #expect(api.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func durationFormats() {
        #expect(PearDesktopQueue.duration("4:05") == 245)
        #expect(PearDesktopQueue.duration("1:02:03") == 3723)
        #expect(PearDesktopQueue.duration(NSNumber(value: 12.5)) == 12.5)
        #expect(PearDesktopQueue.duration("245") == 245)
        #expect(PearDesktopQueue.duration(nil) == 0)
    }
}

// MARK: - Router

@Suite("QueueRouter")
struct QueueRouterTests {
    fileprivate let am = FixedProvider(state: .fromPlaylist(name: "AM", items: []))
    fileprivate let sp = FixedProvider(state: .queue(context: nil, items: [], canPlayNow: false, canReorder: false))
    fileprivate let pear = FixedProvider(state: .queue(context: "pear", items: [], canPlayNow: true, canReorder: true),
                             capabilities: [.playNow, .reorder])

    @Test func routes() async {
        var r = QueueRouter(appleMusic: am, spotify: sp, pearDesktop: pear, pearDesktopEnabled: false)
        #expect(await r.queue(for: playback("com.apple.Music")) == .fromPlaylist(name: "AM", items: []))
        #expect(await r.queue(for: playback("com.spotify.client")) == sp.state)
        #expect(await r.queue(for: playback("com.google.Chrome", source: .spotify)) == sp.state)
        // music.apple.com in a browser: no playlist access.
        #expect(await r.queue(for: playback("com.apple.Safari", source: .appleMusic)) == .unavailable)
        // Pear Desktop only when the companion is on and it's that app.
        #expect(await r.queue(for: playback(PearDesktopQueue.bundleID)) == .unavailable)
        r.pearDesktopEnabled = true
        #expect(await r.queue(for: playback(PearDesktopQueue.bundleID)) == pear.state)
        #expect(r.capabilities(for: playback(PearDesktopQueue.bundleID)) == [.playNow, .reorder])
        #expect(await r.queue(for: playback("app.ytmdesktop.ytmdesktop")) == .unavailable)
        #expect(await r.queue(for: playback("com.google.Chrome", source: .youTubeMusic)) == .unavailable)
        #expect(await r.queue(for: playback("org.videolan.vlc")) == .unavailable)
        #expect(r.capabilities(for: playback("org.videolan.vlc")) == .none)
    }

    @Test func spotifyWithoutProviderNeedsKey() async {
        let r = QueueRouter()
        #expect(await r.queue(for: playback("com.spotify.client")) == .needsSpotifyKey)
        #expect(await r.queue(for: playback("com.apple.Music")) == .unavailable)
    }
}
