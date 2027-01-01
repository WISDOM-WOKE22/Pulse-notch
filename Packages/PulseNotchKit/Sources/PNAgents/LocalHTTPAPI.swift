import Foundation
import Network
import PNCore
import PNProtocol
import Security

/// F3.4 optional local HTTP API: `POST /v1/events` on 127.0.0.1 with a bearer token. Off by default.
///
/// It speaks the same small custom-agent vocabulary as `pn push` (CustomAdapter) and can never
/// approve anything: there is no hold, no decision reply, and vendor names are refused
/// (PRD §8.5, AGENTS.md §15). Browsers are kept out: any request with an `Origin` header, or a
/// `Host` other than 127.0.0.1 / localhost (DNS rebinding), is rejected before the token is read.
@MainActor
public final class LocalHTTPAPI {
    public static let defaultPort: UInt16 = 47_623
    public static let allowedEvents: Set<String> = ["start", "turn", "step", "step-done", "step-failed", "question",
                                                    "waiting", "done", "failed", "end", "usage"]
    static let reservedAgents: Set<String> = ["claude-code", "codex", "copilot", "cursor", "gemini", "opencode", "amp", "pn"]
    static let maxBody = 64 * 1024

    private let ingest: (HookMessage) -> Void
    private var listener: NWListener?
    private let token: String
    public private(set) var port: UInt16 = 0

    public init(token: String, ingest: @escaping (HookMessage) -> Void) {
        self.token = token
        self.ingest = ingest
    }

    // MARK: Token (0600 file next to the socket)

    public static var tokenURL: URL { PulseProtocol.supportDirectory.appending(path: "api-token") }

    /// Reads the token, creating a random 256-bit one on first use.
    public static func loadOrCreateToken() throws -> String {
        if let t = try? String(contentsOf: tokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), t.count >= 32 { return t }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
        let t = bytes.map { String(format: "%02x", $0) }.joined()
        try FileManager.default.createDirectory(at: PulseProtocol.supportDirectory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        FileManager.default.createFile(atPath: tokenURL.path, contents: Data(t.utf8), attributes: [.posixPermissions: 0o600])
        return t
    }

    // MARK: Listener

    public func start(port: UInt16 = LocalHTTPAPI.defaultPort) throws {
        stop()
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.acceptLocalOnly = true
        let l = try NWListener(using: params)
        l.newConnectionHandler = { [weak self] conn in
            MainActor.assumeIsolated { self?.accept(conn) }
        }
        l.start(queue: .main)
        listener = l
        self.port = port
        Log.core.info("Local HTTP API on 127.0.0.1:\(port, privacy: .public)")
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: .main)
        receive(conn, buffer: Data())
        // Slow or idle clients are dropped after 5 s.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { conn.cancel() }
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                var buf = buffer
                if let data { buf.append(data) }
                switch HTTPRequest.parse(buf, maxBody: Self.maxBody) {
                case .incomplete where !done && error == nil && buf.count <= Self.maxBody + 16 * 1024:
                    self.receive(conn, buffer: buf)
                case .incomplete, .invalid:
                    self.respond(conn, HTTPResponse(status: 400, body: ["error": "bad request"]))
                case .tooLarge:
                    self.respond(conn, HTTPResponse(status: 413, body: ["error": "body over 64 KB"]))
                case .complete(let req):
                    let (response, message) = Self.handle(req, token: self.token)
                    if let message { self.ingest(message) }
                    self.respond(conn, response)
                }
            }
        }
    }

    private func respond(_ conn: NWConnection, _ r: HTTPResponse) {
        conn.send(content: r.data, completion: .contentProcessed { _ in conn.cancel() })
    }

    // MARK: Pure request handling (tested)

    static func handle(_ req: HTTPRequest, token: String) -> (HTTPResponse, HookMessage?) {
        if req.headers["origin"] != nil { return (HTTPResponse(status: 403, body: ["error": "browsers are not allowed"]), nil) }
        let host = (req.headers["host"] ?? "").split(separator: ":").first.map(String.init) ?? ""
        guard ["127.0.0.1", "localhost"].contains(host) else { return (HTTPResponse(status: 403, body: ["error": "bad host"]), nil) }
        guard let auth = req.headers["authorization"], auth.hasPrefix("Bearer "),
              constantTimeEqual(String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces), token) else {
            return (HTTPResponse(status: 401, body: ["error": "missing or wrong token"]), nil)
        }
        switch (req.method, req.path) {
        case ("GET", "/v1/health"):
            return (HTTPResponse(status: 200, body: ["ok": true, "protocol": PulseProtocol.version]), nil)
        case ("POST", "/v1/events"):
            guard let json = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
                  let event = json["event"] as? String, allowedEvents.contains(event) else {
                return (HTTPResponse(status: 422, body: ["error": "need {\"event\": one of \(allowedEvents.sorted().joined(separator: ", "))}"]), nil)
            }
            let agent = sanitizedAgent(json["agent"] as? String)
            var raw = json
            raw.removeValue(forKey: "event")
            raw.removeValue(forKey: "agent")
            if raw["session"] == nil { raw["session"] = "http-\(agent)" }
            guard let data = try? JSONSerialization.data(withJSONObject: raw) else {
                return (HTTPResponse(status: 422, body: ["error": "bad fields"]), nil)
            }
            let msg = HookMessage(agent: agent, event: event, hold: false, raw: String(decoding: data, as: UTF8.self), env: HookEnv())
            return (HTTPResponse(status: 202, body: ["ok": true]), msg)
        default:
            return (HTTPResponse(status: 404, body: ["error": "POST /v1/events or GET /v1/health"]), nil)
        }
    }

    /// Lower-case, `[a-z0-9-]`, ≤ 32 chars; vendor names get an `http-` prefix so nothing can pose as them.
    static func sanitizedAgent(_ name: String?) -> String {
        let clean = String((name ?? "script").lowercased().map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" }.prefix(32))
        if clean.isEmpty { return "script" }
        return reservedAgents.contains(clean) ? "http-\(clean)" : clean
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in x.indices { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}

// MARK: - Minimal HTTP/1.1

struct HTTPRequest: Equatable {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    enum Parse: Equatable { case incomplete, invalid, tooLarge, complete(HTTPRequest) }

    static func parse(_ data: Data, maxBody: Int) -> Parse {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > 16 * 1024 ? .invalid : .incomplete }
        guard let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ")
        guard start.count == 3, start[2].hasPrefix("HTTP/1.") else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            headers[line[..<colon].lowercased().trimmingCharacters(in: .whitespaces)] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .invalid } // no chunked bodies
        let length = Int(headers["content-length"] ?? "0") ?? -1
        guard length >= 0 else { return .invalid }
        if length > maxBody { return .tooLarge }
        let bodyStart = end.upperBound
        guard data.count - bodyStart >= length else { return .incomplete }
        let path = String(start[1].split(separator: "?").first ?? "")
        return .complete(HTTPRequest(method: String(start[0]), path: path, headers: headers,
                                     body: data[bodyStart..<(bodyStart + length)]))
    }
}

struct HTTPResponse {
    var status: Int
    var body: [String: Any]

    var data: Data {
        let json = (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8)
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
                      404: "Not Found", 413: "Payload Too Large", 422: "Unprocessable Content"][status] ?? "Error"
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(json.count)\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + json
    }
}
