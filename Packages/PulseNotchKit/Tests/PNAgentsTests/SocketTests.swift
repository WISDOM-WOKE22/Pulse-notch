import Foundation
import Testing
@testable import PNAgents
import PNProtocol
import PNTestSupport

/// End to end over a real Unix socket: client → server → hub → broker → reply on the same connection.
@MainActor
@Suite("Socket & broker round trips (S17, S22)", .serialized)
struct SocketTests {
    func makeHub(timeout: Double = 60) throws -> (AgentHub, String) {
        let path = "/tmp/pn-test-\(UInt32.random(in: 0...UInt32.max)).sock"
        let hub = AgentHub(modes: AgentModes(modes: ["claude-code": .decide], decisionTimeout: 60))
        hub.broker.decisionTimeout = timeout
        try hub.start(socketPath: path)
        return (hub, path)
    }

    func permissionLine(hold: Bool = true) throws -> Data {
        let raw = #"{"session_id":"s1","cwd":"/Users/dev/api","tool_name":"Bash","tool_input":{"command":"ls"}}"#
        return try PulseCoding.line(HookMessage(agent: "claude-code", event: "PermissionRequest", hold: hold, raw: raw, env: HookEnv(cwd: "/Users/dev/api")))
    }

    /// Blocking reads must not run on the main actor (the server delivers there).
    nonisolated func readOff(_ c: SocketClient, timeout: Double) async -> Data? {
        await Task.detached { c.readLine(timeout: timeout) }.value
    }

    func waitFor(_ cond: () -> Bool) async {
        for _ in 0..<200 where !cond() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("Held request: Allow from the notch reaches the same connection")
    func allow() async throws {
        let (hub, path) = try makeHub()
        defer { hub.stop() }
        let c = try #require(SocketClient(path: path))
        c.send(try permissionLine())
        await waitFor { !hub.store.permissionQueue.isEmpty }
        let ask = try #require(hub.store.permissionQueue.first)
        #expect(ask.canDecide)
        hub.broker.decide(ask.id, allow: true)
        let reply = await readOff(c, timeout: 2)
        #expect(reply.map(DecisionReply.parse)?.decision == .allow)
        #expect(hub.store.permissionQueue.isEmpty)
        #expect(hub.store.sessions["claude-code:s1"]?.state == .running)
    }

    @Test("Deny carries the reason")
    func deny() async throws {
        let (hub, path) = try makeHub()
        defer { hub.stop() }
        let c = try #require(SocketClient(path: path))
        c.send(try permissionLine())
        await waitFor { !hub.store.permissionQueue.isEmpty }
        hub.broker.decide(hub.store.permissionQueue[0].id, allow: false, message: "use a dry run")
        let r = await readOff(c, timeout: 2).map(DecisionReply.parse)
        #expect(r == DecisionReply(decision: .deny, message: "use a dry run"))
    }

    @Test("Decision timeout replies none and clears the request")
    func timeout() async throws {
        let (hub, path) = try makeHub(timeout: 0.3)
        defer { hub.stop() }
        let c = try #require(SocketClient(path: path))
        c.send(try permissionLine())
        let r = await readOff(c, timeout: 3).map(DecisionReply.parse)
        #expect(r?.decision == DecisionReply.Decision.none)
        #expect(hub.store.permissionQueue.isEmpty)
    }

    @Test("App quits mid-hold: the client sees the connection close (no decision)")
    func appQuits() async throws {
        let (hub, path) = try makeHub()
        let c = try #require(SocketClient(path: path))
        c.send(try permissionLine())
        await waitFor { !hub.store.permissionQueue.isEmpty }
        hub.stop()
        hub.store.remove("claude-code:s1") // what quitting does to held connections
        let r = await readOff(c, timeout: 2)
        #expect(r.map(DecisionReply.parse)?.decision != .allow)
    }

    @Test("Agent stops waiting (connection closed): resolved from the terminal")
    func clientGoesAway() async throws {
        let (hub, path) = try makeHub()
        defer { hub.stop() }
        do {
            let c = try #require(SocketClient(path: path))
            c.send(try permissionLine())
            await waitFor { !hub.store.permissionQueue.isEmpty }
        } // client deinit closes the socket
        await waitFor { hub.store.permissionQueue.isEmpty }
        #expect(hub.store.permissionQueue.isEmpty)
        #expect(hub.broker.heldCount == 0)
    }

    @Test("Observe mode: a held message gets an immediate none; nothing is held")
    func observe() async throws {
        let (hub, path) = try makeHub()
        defer { hub.stop() }
        hub.setModes(AgentModes(modes: [:]), persist: false)
        let c = try #require(SocketClient(path: path))
        c.send(try permissionLine())
        let r = await readOff(c, timeout: 2).map(DecisionReply.parse)
        #expect(r?.decision == DecisionReply.Decision.none)
        #expect(hub.store.permissionQueue.first?.canDecide == false)
        #expect(hub.broker.heldCount == 0)
    }

    @Test("Doctor round trip; socket is 0600")
    func doctor() async throws {
        let (hub, path) = try makeHub()
        defer { hub.stop() }
        let attrs = try FileManager.default.attributesOfItem(atPath: path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
        let c = try #require(SocketClient(path: path))
        c.send(try PulseCoding.line(HookMessage(agent: "doctor", event: "Doctor", hold: true, raw: "{}", env: HookEnv())))
        let r = await readOff(c, timeout: 2).map(DecisionReply.parse)
        #expect(r?.message?.contains("listening") == true)
    }

    @Test("A second server on the same path refuses to start")
    func single() throws {
        let (hub, path) = try makeHub()
        defer { hub.stop() }
        #expect(throws: SocketServer.ServerError.self) { try SocketServer(path: path).start { _, _ in } }
    }
}
