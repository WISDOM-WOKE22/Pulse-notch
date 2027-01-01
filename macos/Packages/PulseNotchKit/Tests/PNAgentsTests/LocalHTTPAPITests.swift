import Foundation
import Testing
import PNProtocol
@testable import PNAgents

@MainActor
@Suite("Local HTTP API (F3.4)")
struct LocalHTTPAPITests {
    let token = String(repeating: "ab", count: 32)

    func req(_ method: String = "POST", _ path: String = "/v1/events", headers: [String: String] = [:], body: String = "") -> HTTPRequest {
        var h = ["host": "127.0.0.1:47623", "authorization": "Bearer \(token)"]
        for (k, v) in headers { h[k] = v }
        return HTTPRequest(method: method, path: path, headers: h, body: Data(body.utf8))
    }

    @Test("Parses a request, waits for the body, refuses chunked and oversized")
    func parse() {
        let raw = "POST /v1/events?x=1 HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 5\r\n\r\n{\"a\""
        #expect(HTTPRequest.parse(Data(raw.utf8), maxBody: 100) == .incomplete)
        guard case .complete(let r) = HTTPRequest.parse(Data((raw + "}").utf8), maxBody: 100) else { Issue.record("not parsed"); return }
        #expect(r.method == "POST" && r.path == "/v1/events" && r.body == Data("{\"a\"}".utf8))
        #expect(HTTPRequest.parse(Data("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8), maxBody: 100) == .invalid)
        #expect(HTTPRequest.parse(Data("POST / HTTP/1.1\r\nContent-Length: 999\r\n\r\n".utf8), maxBody: 100) == .tooLarge)
    }

    @Test("Token, host and Origin checks come first")
    func auth() {
        #expect(LocalHTTPAPI.handle(req(headers: ["authorization": "Bearer nope"]), token: token).0.status == 401)
        #expect(LocalHTTPAPI.handle(req(headers: ["origin": "https://evil.example"]), token: token).0.status == 403)
        #expect(LocalHTTPAPI.handle(req(headers: ["host": "evil.example:47623"]), token: token).0.status == 403)
        #expect(LocalHTTPAPI.handle(req("GET", "/v1/health"), token: token).0.status == 200)
    }

    @Test("Events become custom-agent messages that never hold; vendors and approvals are refused")
    func events() throws {
        let (ok, msg) = LocalHTTPAPI.handle(req(body: #"{"event":"step","agent":"my-bot","session":"s1","step":"Index files"}"#), token: token)
        #expect(ok.status == 202)
        let m = try #require(msg)
        #expect(m.agent == "my-bot" && m.event == "step" && m.hold == false)
        #expect(LocalHTTPAPI.handle(req(body: #"{"event":"step","agent":"claude-code"}"#), token: token).1?.agent == "http-claude-code")
        for bad in ["PermissionRequest", "allow", "decision", "approve"] {
            let (r, m) = LocalHTTPAPI.handle(req(body: "{\"event\":\"\(bad)\"}"), token: token)
            #expect(r.status == 422 && m == nil)
        }
        #expect(LocalHTTPAPI.handle(req("POST", "/v1/approve", body: "{}"), token: token).0.status == 404)
    }

    @Test("Live: a real TCP request is accepted and ingested once")
    func live() async throws {
        var got: [HookMessage] = []
        let api = LocalHTTPAPI(token: token) { got.append($0) }
        let port = UInt16.random(in: 50_000...59_000)
        try api.start(port: port)
        defer { api.stop() }
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/v1/events")!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.httpBody = Data(#"{"event":"start","agent":"bot","title":"Live"}"#.utf8)
        // The listener becomes ready asynchronously: retry "connection refused" for up to 3 s
        // instead of guessing a fixed delay (a busy CI machine can take longer than 200 ms).
        var resp: URLResponse?
        for attempt in 0..<30 {
            do { (_, resp) = try await URLSession.shared.data(for: r); break } catch let e as URLError
                where e.code == .cannotConnectToHost && attempt < 29 {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        #expect((resp as? HTTPURLResponse)?.statusCode == 202)
        #expect(got.count == 1 && got.first?.agent == "bot")
        r.setValue("Bearer wrong", forHTTPHeaderField: "Authorization")
        let (_, bad) = try await URLSession.shared.data(for: r)
        #expect((bad as? HTTPURLResponse)?.statusCode == 401 && got.count == 1)
    }
}
