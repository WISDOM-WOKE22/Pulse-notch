import Foundation
import Testing
@testable import PNAgents
import PNCore
import PNProtocol
import PNTestSupport

/// Replays a fixture folder (one session) into a fresh store.
@MainActor
func replay(_ folder: String, agent: String, store: SessionStore, hold: Bool = false, from start: String? = nil, until stop: String? = nil) throws -> [NormalizedEvent] {
    let base = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: folder)
    let files = try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasSuffix(".json") }.sorted()
    var all: [NormalizedEvent] = []
    var t = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var started = start == nil
    for f in files {
        if !started, let start, f.contains(start) { started = true }
        if !started { t += 1; continue }
        if let stop, f.contains(stop) { break }
        let raw = try String(contentsOf: base.appending(path: f), encoding: .utf8)
        let event = String(f.dropFirst(3).dropLast(5))
        t += 1
        let msg = HookMessage(agent: agent, event: event, hold: hold, raw: raw,
                              env: HookEnv(cwd: "/Users/dev/api", branch: "main"), ts: t)
        let evs = Adapters.normalize(msg)
        all += evs
        store.apply(evs)
    }
    return all
}

@MainActor
@Suite("Adapters replay recorded and documented payloads (AGENTS.md §17)")
struct AdapterTests {
    @Test("Claude Code, real run: steps, then a finished turn with the last message")
    func claudeRunAndStop() throws {
        let store = SessionStore(clock: TestClock())
        _ = try replay("claude-code/2.1/run-and-stop", agent: "claude-code", store: store, until: "SessionEnd")
        let s = try #require(store.sessions["claude-code:75f85da1-5962-4b06-b6d0-fe44e1e663f6"])
        #expect(s.title == "api")
        #expect(s.state == .done)
        #expect(s.lastMessage == "done")
        #expect(s.model == "claude-haiku-5-5")
        #expect(s.steps.map(\.title) == ["Run echo done"])
        #expect(s.steps.first?.state == .done)
    }

    @Test("Claude Code, real run: PermissionRequest marks the waiting step; SessionEnd drops it")
    func claudePermission() throws {
        let store = SessionStore(clock: TestClock())
        var gone: [ResolutionSource] = []
        store.onPermissionGone = { _, src in gone.append(src) }
        _ = try replay("claude-code/2.1/permission-headless", agent: "claude-code", store: store, until: "SessionEnd")
        let key = "claude-code:f3894d1c-e66d-48d3-830d-f02080234a7d"
        var s = try #require(store.sessions[key])
        #expect(s.state == .needsPermission)
        #expect(s.pending.first?.title == "Run ls /nonexistent-dir-xyz")
        #expect(s.steps.map(\.title) == ["Read hello.txt", "Run echo hi", "Run ls /nonexistent-dir-xyz"])
        #expect(s.steps.last?.state == .waiting)
        #expect(s.pending.first?.canDecide == false, "observe mode")
        _ = try replay("claude-code/2.1/permission-headless", agent: "claude-code", store: store, from: "SessionEnd")
        s = try #require(store.sessions[key])
        #expect(s.state == .ended)
        #expect(gone.contains(.ended))
    }

    @Test("Codex (documented shape): force push is flagged destructive; finishing the step resolves it from the terminal")
    func codex() throws {
        let store = SessionStore(clock: TestClock())
        var gone: [ResolutionSource] = []
        store.onPermissionGone = { _, src in gone.append(src) }
        _ = try replay("codex/docs", agent: "codex", store: store, until: "04-")
        var s = try #require(store.sessions["codex:cx-1"])
        #expect(s.state == .needsPermission)
        #expect(s.pending.first?.risk.isDestructive == true)
        #expect(s.steps.first?.title == "Run tests")
        _ = try replay("codex/docs", agent: "codex", store: store, from: "04-")
        s = try #require(store.sessions["codex:cx-1"])
        #expect(s.state == .done)
        #expect(s.lastMessage == "Tests pass.")
        #expect(gone == [.terminal])
    }

    @Test("Copilot CLI (documented shape): camelCase fields, string toolArgs, question, stop")
    func copilot() throws {
        let store = SessionStore(clock: TestClock())
        _ = try replay("copilot/docs", agent: "copilot", store: store, until: "05-")
        var s = try #require(store.sessions["copilot:cp-1"])
        #expect(s.steps.first?.title == "Edit README.md")
        #expect(s.state == .needsAnswer)
        #expect(s.question?.contains("license") == true)
        _ = try replay("copilot/docs", agent: "copilot", store: store, from: "05-")
        s = try #require(store.sessions["copilot:cp-1"])
        #expect(s.state == .done)
    }

    @Test("Custom agents: explicit vocabulary, Sparkle (no logo), steps array becomes the checklist")
    func custom() {
        let store = SessionStore(clock: TestClock())
        let raw = #"{"session":"deploy","title":"Deploy","steps":[{"title":"Build","state":"done"},{"title":"Upload","state":"running"}]}"#
        store.apply(Adapters.normalize(HookMessage(agent: "deploy-bot", event: "start", raw: raw, env: HookEnv(cwd: "/x"))))
        let s = store.sessions["deploy-bot:deploy"]!
        #expect(s.title == "Deploy")
        #expect(s.state == .running)
        #expect(s.tasks.map(\.subject) == ["Build", "Upload"])
        #expect(s.tasksDone == 1)
        #expect(s.agent.logoAsset == nil)
    }
}
