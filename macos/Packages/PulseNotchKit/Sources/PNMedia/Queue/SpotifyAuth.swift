import CryptoKit
import Foundation
import Network

public enum SpotifyError: Error, Equatable, Sendable {
    /// No client id yet: the user hasn't added their own key.
    case notConfigured
    /// Client id present but no (valid) token: sign in again.
    case notSignedIn
    /// The user cancelled or Spotify returned `error=` on the callback.
    case authorizationDenied(String)
    /// The callback's `state` didn't match the one we sent (possible CSRF): ignored.
    case stateMismatch
    case callbackTimeout
    case tokenRequestFailed(status: Int, error: String?)
    case rateLimited(retryAfter: TimeInterval)
    case quotaExceeded
    case unauthorized
    case http(status: Int)
    case invalidResponse
}

/// PKCE pair (RFC 7636, S256).
public struct PKCE: Sendable, Equatable {
    public let verifier: String
    public let challenge: String

    /// `verifier` must be 43–128 unreserved characters.
    public init(verifier: String) {
        self.verifier = verifier
        self.challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// 64 random unreserved characters.
    public static func generate() -> PKCE {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var rng = SystemRandomNumberGenerator()
        return PKCE(verifier: String((0..<64).map { _ in alphabet[Int(rng.next(upperBound: UInt32(alphabet.count)))] }))
    }

    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Random opaque `state` value (16 bytes, base64url).
    public static func randomState() -> String {
        var g = SystemRandomNumberGenerator()
        return base64URL(Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &g) }))
    }
}

/// Access + refresh token, stored as JSON under `TokenAccount.spotifyToken`.
public struct SpotifyToken: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date
    public var scope: String?

    public init(accessToken: String, refreshToken: String?, expiresAt: Date, scope: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.scope = scope
    }

    /// Treats the token as expired 60 s early so a request never races the expiry.
    public func isExpired(at now: Date, skew: TimeInterval = 60) -> Bool { now.addingTimeInterval(skew) >= expiresAt }
}

/// "Bring your own key" Spotify sign-in (MUSIC.md §4.2): Authorization Code with PKCE, the
/// user's own Client ID, a loopback redirect `http://127.0.0.1:<port>/callback`.
/// ⚠︎ verify Spotify accepts a dynamic loopback port for the registered redirect URI; if not,
/// pass a fixed `port` matching what the user registered.
public actor SpotifyAuth {
    public static let scopes = "user-read-playback-state user-modify-playback-state user-read-currently-playing"
    public static let defaultAuthorizeURL = URL(string: "https://accounts.spotify.com/authorize")!
    public static let defaultTokenURL = URL(string: "https://accounts.spotify.com/api/token")!

    let store: any TokenStore
    let transport: any HTTPTransport
    let now: @Sendable () -> Date
    let authorizeEndpoint: URL
    let tokenEndpoint: URL
    private var refreshTask: Task<SpotifyToken, any Error>?

    public init(store: any TokenStore = KeychainTokenStore(), transport: any HTTPTransport = URLSessionTransport(),
                now: @escaping @Sendable () -> Date = Date.init,
                authorizeURL: URL = SpotifyAuth.defaultAuthorizeURL, tokenURL: URL = SpotifyAuth.defaultTokenURL) {
        self.store = store
        self.transport = transport
        self.now = now
        self.authorizeEndpoint = authorizeURL
        self.tokenEndpoint = tokenURL
    }

    // MARK: Key & state

    public var clientID: String? {
        store.value(for: TokenAccount.spotifyClientID).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Saving a new client id signs out (tokens belong to the old app).
    public func setClientID(_ id: String?) {
        let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines)
        store.setValue(trimmed?.isEmpty == false ? trimmed : nil, for: TokenAccount.spotifyClientID)
        store.setValue(nil, for: TokenAccount.spotifyToken)
    }

    public var token: SpotifyToken? {
        guard let json = store.value(for: TokenAccount.spotifyToken) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(SpotifyToken.self, from: Data(json.utf8))
    }

    /// Key added and signed in.
    public var isConnected: Bool { clientID != nil && token != nil }

    public func signOut() {
        refreshTask?.cancel()
        refreshTask = nil
        store.setValue(nil, for: TokenAccount.spotifyToken)
    }

    // MARK: Authorize

    public nonisolated func authorizeURL(clientID: String, redirectURI: String, state: String, challenge: String) -> URL {
        var c = URLComponents(url: authorizeEndpoint, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state),
        ]
        return c.url!
    }

    public static func redirectURI(port: UInt16) -> String { "http://127.0.0.1:\(port)/callback" }

    /// Full sign-in: starts the loopback listener, hands the authorize URL to `open` (the app
    /// opens it in the browser), waits for the callback, exchanges the code and stores the token.
    public func signIn(port: UInt16? = nil, timeout: TimeInterval = 300,
                       open: @escaping @Sendable (URL) async -> Void) async throws {
        guard let clientID else { throw SpotifyError.notConfigured }
        let server = LoopbackCallbackServer(port: port)
        defer { server.stop() }
        let boundPort = try await server.start()
        let redirect = Self.redirectURI(port: boundPort)
        let pkce = PKCE.generate()
        let state = PKCE.randomState()
        await open(authorizeURL(clientID: clientID, redirectURI: redirect, state: state, challenge: pkce.challenge))
        let query = try await server.waitForCallback(timeout: timeout)
        let code = try Self.validateCallback(query, expectedState: state)
        _ = try await exchange(code: code, verifier: pkce.verifier, redirectURI: redirect)
    }

    static func validateCallback(_ query: [String: String], expectedState: String) throws -> String {
        if let error = query["error"] { throw SpotifyError.authorizationDenied(error) }
        guard query["state"] == expectedState else { throw SpotifyError.stateMismatch }
        guard let code = query["code"], !code.isEmpty else { throw SpotifyError.invalidResponse }
        return code
    }

    /// Exchanges an authorization code for tokens and stores them.
    @discardableResult
    public func exchange(code: String, verifier: String, redirectURI: String) async throws -> SpotifyToken {
        guard let clientID else { throw SpotifyError.notConfigured }
        let t = try await tokenRequest([
            ("grant_type", "authorization_code"), ("code", code), ("redirect_uri", redirectURI),
            ("client_id", clientID), ("code_verifier", verifier),
        ], previousRefresh: nil)
        save(t)
        return t
    }

    // MARK: Tokens

    /// A valid access token, refreshing when it is about to expire.
    public func accessToken() async throws -> String {
        guard clientID != nil else { throw SpotifyError.notConfigured }
        guard let t = token else { throw SpotifyError.notSignedIn }
        if !t.isExpired(at: now()) { return t.accessToken }
        return try await refresh().accessToken
    }

    /// Refreshes once even if several callers ask at the same time. An `invalid_grant`
    /// (revoked / expired refresh token) signs out and throws `.notSignedIn`.
    @discardableResult
    public func refresh() async throws -> SpotifyToken {
        if let task = refreshTask {
            do { return try await task.value } catch SpotifyError.tokenRequestFailed(400, "invalid_grant") {
                throw SpotifyError.notSignedIn
            }
        }
        guard let clientID else { throw SpotifyError.notConfigured }
        guard let current = token, let refreshToken = current.refreshToken else {
            store.setValue(nil, for: TokenAccount.spotifyToken)
            throw SpotifyError.notSignedIn
        }
        let task = Task { [self] in
            try await self.tokenRequest([("grant_type", "refresh_token"), ("refresh_token", refreshToken), ("client_id", clientID)],
                                        previousRefresh: refreshToken)
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let t = try await task.value
            save(t)
            return t
        } catch SpotifyError.tokenRequestFailed(400, "invalid_grant") {
            store.setValue(nil, for: TokenAccount.spotifyToken)
            throw SpotifyError.notSignedIn
        }
    }

    private struct TokenResponse: Decodable {
        var access_token: String
        var refresh_token: String?
        var expires_in: Double?
        var scope: String?
    }

    private struct ErrorResponse: Decodable { var error: String? }

    private func tokenRequest(_ form: [(String, String)], previousRefresh: String?) async throws -> SpotifyToken {
        var req = URLRequest(url: tokenEndpoint)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = URLComponents.formBody(form)
        let (data, response) = try await transport.data(for: req)
        guard response.statusCode == 200 else {
            if response.statusCode == 429 {
                throw SpotifyError.rateLimited(retryAfter: SpotifyQueue.retryAfter(response))
            }
            let err = (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error
            throw SpotifyError.tokenRequestFailed(status: response.statusCode, error: err)
        }
        guard let r = try? JSONDecoder().decode(TokenResponse.self, from: data) else { throw SpotifyError.invalidResponse }
        return SpotifyToken(accessToken: r.access_token, refreshToken: r.refresh_token ?? previousRefresh,
                            expiresAt: now().addingTimeInterval(r.expires_in ?? 3600), scope: r.scope)
    }

    private func save(_ t: SpotifyToken) {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        guard let data = try? e.encode(t) else { return }
        store.setValue(String(decoding: data, as: UTF8.self), for: TokenAccount.spotifyToken)
    }
}

/// Tiny HTTP listener on 127.0.0.1 that captures one OAuth callback (`code` + `state`) and replies
/// with a short "You can close this tab" page. Loopback only; stops after the first callback.
public final class LoopbackCallbackServer: @unchecked Sendable {
    public let path: String
    private let requestedPort: UInt16?
    private let queue = DispatchQueue(label: "app.pulsenotch.spotify-callback")
    private let lock = NSLock()
    private var listener: NWListener?
    private var result: Result<[String: String], any Error>?
    private var waiter: CheckedContinuation<[String: String], any Error>?

    static let page = """
    <!doctype html><html><head><meta charset="utf-8"><title>PulseNotch</title>\
    <style>body{font:15px -apple-system,sans-serif;display:grid;place-items:center;height:90vh;color:#222}</style>\
    </head><body><p>PulseNotch is connected. You can close this tab.</p></body></html>
    """

    public init(port: UInt16? = nil, path: String = "/callback") {
        self.requestedPort = port
        self.path = path
    }

    /// Starts listening; returns the bound port.
    public func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.acceptLocalOnly = true
        params.allowLocalEndpointReuse = true
        let port = requestedPort.flatMap { NWEndpoint.Port(rawValue: $0) } ?? .any
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        let listener = try NWListener(using: params)
        lock.withLock { self.listener = listener }
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, any Error>) in
            let once = OnceFlag()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.claim() { cont.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let error):
                    if once.claim() { cont.resume(throwing: error) }
                case .cancelled:
                    if once.claim() { cont.resume(throwing: CancellationError()) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// The callback's query items. Throws `SpotifyError.callbackTimeout` after `timeout`.
    public func waitForCallback(timeout: TimeInterval) async throws -> [String: String] {
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.deliver(.failure(SpotifyError.callbackTimeout)) }
        return try await withCheckedThrowingContinuation { cont in
            let ready: Result<[String: String], any Error>? = lock.withLock {
                if let r = result { return r }
                waiter = cont
                return nil
            }
            if let ready { cont.resume(with: ready) }
        }
    }

    public func stop() {
        let l = lock.withLock { () -> NWListener? in
            defer { listener = nil }
            return listener
        }
        l?.cancel()
        deliver(.failure(CancellationError()))
    }

    private func deliver(_ r: Result<[String: String], any Error>) {
        let cont: CheckedContinuation<[String: String], any Error>? = lock.withLock {
            guard result == nil else { return nil }
            result = r
            defer { waiter = nil }
            return waiter
        }
        cont?.resume(with: r)
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let parsed = data.flatMap(Self.parseRequest)
            let matches = parsed?.path == self.path
            let body = matches ? Self.page : "Not found"
            let status = matches ? "200 OK" : "404 Not Found"
            let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })
            if matches, let query = parsed?.query { self.deliver(.success(query)) }
        }
    }

    /// `GET /callback?code=…&state=… HTTP/1.1` → path + decoded query.
    static func parseRequest(_ data: Data) -> (path: String, query: [String: String])? {
        guard let text = String(data: data, encoding: .utf8),
              let line = text.split(separator: "\r\n", maxSplits: 1).first ?? text.split(separator: "\n", maxSplits: 1).first
        else { return nil }
        let parts = line.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let comps = URLComponents(string: "http://127.0.0.1" + parts[1]) else { return nil }
        var query: [String: String] = [:]
        for item in comps.queryItems ?? [] { query[item.name] = item.value ?? "" }
        return (comps.path, query)
    }
}

/// Thread-safe "first caller wins".
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.withLock { defer { done = true }; return !done } }
}
