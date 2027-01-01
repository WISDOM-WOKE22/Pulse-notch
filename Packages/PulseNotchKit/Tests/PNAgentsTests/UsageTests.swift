import Foundation
import Testing
@testable import PNAgents
import PNProtocol

private func fixture(_ path: String) throws -> URL {
    try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: path)
}

private func tempDir(_ tag: String) throws -> URL {
    let d = FileManager.default.temporaryDirectory.appending(path: "pn-\(tag)-\(UUID())")
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

// MARK: - Claude statusline → UsageSample

@Suite("Usage · Claude statusline (S41)")
struct ClaudeStatuslineUsageTests {
    func normalize(_ raw: String) -> NormalizedEvent? {
        Adapters.normalize(HookMessage(agent: "claude-code", event: "Statusline", raw: raw, env: HookEnv())).first
    }

    @Test("Fixture maps limits, resets, context, cost, model and session")
    func fixtureMaps() throws {
        let raw = try String(contentsOf: fixture("usage/claude/statusline.json"), encoding: .utf8)
        let e = try #require(normalize(raw))
        #expect(e.kind == .usageUpdated)
        #expect(e.sessionKey == "claude-code:9f1c7d2e-1111-4222-8333-444455556666")
        let u = try #require(e.usage)
        #expect(u.fiveHourUsed == 34.5)
        #expect(u.fiveHourResetsAt == Date(timeIntervalSince1970: 1_798_720_800))
        #expect(u.weekUsed == 12)
        #expect(u.weekResetsAt == Date(timeIntervalSince1970: 1_799_240_400))
        #expect(u.contextUsed == 22)
        #expect(u.costUSD == 1.37)
        #expect(e.model == "Opus 5.5")
        #expect(e.env.cwd == "/Users/dev/api")
    }

    @Test("Missing fields stay nil; ISO / ms resets and remaining_percentage are accepted")
    func tolerant() throws {
        let bare = try #require(normalize(#"{"session_id":"a"}"#)?.usage)
        #expect(bare == UsageSample())
        let raw = #"{"session_id":"b","context_window":{"remaining_percentage":70},"rate_limits":{"five_hour":{"used_percentage":"5","resets_at":"2026-12-31T12:00:00Z"},"seven_day":{"used_percentage":1,"resets_at":1799240400000}}}"#
        let u = try #require(normalize(raw)?.usage)
        #expect(u.contextUsed == 30)
        #expect(u.fiveHourUsed == 5)
        #expect(u.fiveHourResetsAt == (try Date("2026-12-31T12:00:00Z", strategy: .iso8601)))
        #expect(u.weekResetsAt == Date(timeIntervalSince1970: 1_799_240_400))
        #expect(normalize("not json")?.usage == UsageSample())
    }
}

// MARK: - Codex rollout reader

@Suite("Usage · Codex rollout reader (S41)")
struct CodexUsageReaderTests {
    @Test("snake_case: primary → 5 h, secondary → week, resets_in_seconds from the line time, tokens")
    func snake() throws {
        let r = try #require(CodexUsageReader(root: fixture("usage/codex/snake")).read())
        #expect(r.sessionID == "0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b")
        let lineTime = try Date("2026-12-31T09:31:12Z", strategy: .iso8601)
        #expect(r.sample.fiveHourUsed == 18)
        #expect(r.sample.fiveHourResetsAt == lineTime.addingTimeInterval(7200))
        #expect(r.sample.weekUsed == 42.5)
        #expect(r.sample.weekResetsAt == lineTime.addingTimeInterval(259_200))
        #expect(abs((r.sample.contextUsed ?? 0) - 12400.0 / 272_000 * 100) < 0.001)
        #expect(r.tokens?.totalTokens == 21292)
        #expect(r.tokens?.cachedInputTokens == 15360)
        #expect(r.tokens?.contextWindow == 272_000)
    }

    @Test("camelCase: rateLimits / usedPercent / resetsAt")
    func camel() throws {
        let r = try #require(CodexUsageReader(root: fixture("usage/codex/camel")).read())
        #expect(r.sessionID == "0199b000-0000-7000-8000-00000000c0de")
        #expect(r.sample.fiveHourUsed == 61)
        #expect(r.sample.fiveHourResetsAt == Date(timeIntervalSince1970: 1_798_716_600))
        #expect(r.sample.weekUsed == 7.25)
        #expect(r.sample.weekResetsAt == Date(timeIntervalSince1970: 1_799_234_400))
        #expect(abs((r.sample.contextUsed ?? 0) - 10) < 0.001)
        #expect(r.tokens?.inputTokens == 5000)
    }

    @Test("Newest file wins, across day folders")
    func newest() throws {
        let root = try tempDir("codex")
        let fm = FileManager.default
        let a = root.appending(path: "2026/12/30"), b = root.appending(path: "2026/12/31")
        try fm.createDirectory(at: a, withIntermediateDirectories: true)
        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        let snake = try fixture("usage/codex/snake/2026/12/31").appending(path: "rollout-2026-12-31T09-30-00-0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b.jsonl")
        let camel = try fixture("usage/codex/camel/2026/12/31").appending(path: "rollout-2026-12-31T10-00-00-0199b000-0000-7000-8000-00000000c0de.jsonl")
        let older = a.appending(path: camel.lastPathComponent), newer = b.appending(path: snake.lastPathComponent)
        try fm.copyItem(at: camel, to: older)
        try fm.copyItem(at: snake, to: newer)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: older.path)
        try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: newer.path)
        fm.createFile(atPath: b.appending(path: "notes.jsonl").path, contents: Data("{}".utf8))
        let reader = CodexUsageReader(root: root)
        #expect(reader.newestRollout()?.lastPathComponent == newer.lastPathComponent)
        #expect(reader.read()?.sample.fiveHourUsed == 18)
        #expect(CodexUsageReader(root: root.appending(path: "missing")).read() == nil)
    }

    @Test("Reads only the tail, growing it until a rate-limit line is found, up to the cap")
    func tail() throws {
        let root = try tempDir("codex-tail")
        let file = root.appending(path: "rollout-x.jsonl")
        let limits = #"{"timestamp":"2026-12-31T09:00:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":3,"window_minutes":300,"resets_in_seconds":60}}}}"#
        let filler = String(repeating: #"{"type":"response_item","payload":{"text":"\#(String(repeating: "x", count: 900))"}}"# + "\n", count: 200)
        try Data((limits + "\n" + filler).utf8).write(to: file)
        // ~180 KB of filler after the line: 16 KB tail grows to find it.
        let found = CodexUsageReader.read(file: file, tailBytes: 16 * 1024, maxTail: 1024 * 1024)
        #expect(found?.sample.fiveHourUsed == 3)
        #expect(found?.sessionID == nil)
        // A cap smaller than the distance means "not found", without reading the whole file.
        #expect(CodexUsageReader.read(file: file, tailBytes: 16 * 1024, maxTail: 64 * 1024) == nil)
    }

    @Test("Watcher reports a sample once, again only when the file changes, and only while started")
    func watcher() throws {
        let root = try tempDir("codex-watch")
        let file = root.appending(path: "rollout-2026-12-31T09-30-00-0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b.jsonl")
        func line(_ pct: Int) -> String {
            #"{"timestamp":"2026-12-31T09:00:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":\#(pct)},"secondary":{"used_percent":1}}}}"# + "\n"
        }
        try Data(line(10).utf8).write(to: file)
        let q = DispatchQueue(label: "test.cb")
        let box = Box()
        let w = CodexUsageWatcher(reader: CodexUsageReader(root: root), interval: 3600, callbackQueue: q) { id, s in box.add(id, s) }
        #expect(w.poll()?.sample.fiveHourUsed == 10)
        #expect(w.poll() == nil, "unchanged file")
        let h = try FileHandle(forWritingTo: file); try h.seekToEnd(); try h.write(contentsOf: Data(line(11).utf8)); try h.close()
        #expect(w.poll()?.sample.fiveHourUsed == 11)
        q.sync {}
        #expect(box.items.map(\.1.fiveHourUsed) == [10, 11])
        #expect(box.items.first?.0 == "0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b")
        #expect(!w.isRunning)
        w.start(); #expect(w.isRunning)
        w.stop(); #expect(!w.isRunning)
    }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var _items: [(String?, UsageSample)] = []
        func add(_ id: String?, _ s: UsageSample) { lock.withLock { _items.append((id, s)) } }
        var items: [(String?, UsageSample)] { lock.withLock { _items } }
    }
}

// MARK: - Statusline installer

@Suite("Usage · statusline relay installer (S41)")
struct StatuslineInstallerTests {
    let hook = "/Users/me/.local/bin/pulsenotch-hook"

    func sandbox() throws -> (HookInstaller, URL) {
        let root = try tempDir("sl")
        try FileManager.default.createDirectory(at: root.appending(path: ".claude"), withIntermediateDirectories: true)
        return (HookInstaller(home: root, hookPath: hook, stateDir: root.appending(path: "state")), root.appending(path: ".claude/settings.json"))
    }

    func statusLine(_ url: URL) throws -> [String: Any]? {
        (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["statusLine"] as? [String: Any]
    }

    @Test("Install with no settings file, uninstall deletes it again")
    func emptyInstall() throws {
        let (inst, url) = try sandbox()
        let plan = try inst.planStatuslineInstall()
        #expect(plan.before == nil && plan.chainedCommand == nil)
        try inst.applyStatusline(plan, isInstall: true)
        let line = try #require(try statusLine(url))
        #expect(line["type"] as? String == "command")
        #expect(line["command"] as? String == "\(hook) statusline")
        #expect(inst.isStatuslineInstalled())
        try inst.applyStatusline(try inst.planStatuslineUninstall(), isInstall: false)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    let existing = """
    {
      "model" : "opus",
      "statusLine": { "type": "command", "command": "printf '%s' \\"$(jq -r '.model.display_name')\\" | sed 's/x/y/'", "padding": 2 }
    }

    """

    @Test("Install over an existing statusLine chains it (quoted for sh) and keeps padding; uninstall is byte-identical")
    func wrapAndRoundTrip() throws {
        let (inst, url) = try sandbox()
        try Data(existing.utf8).write(to: url)
        let old = #"printf '%s' "$(jq -r '.model.display_name')" | sed 's/x/y/'"#
        let plan = try inst.planStatuslineInstall()
        #expect(plan.chainedCommand == old)
        #expect(plan.diff.contains("+ "))
        try inst.applyStatusline(plan, isInstall: true)
        let line = try #require(try statusLine(url))
        let cmd = try #require(line["command"] as? String)
        #expect(cmd.hasPrefix("\(hook) statusline --chain '"))
        #expect(line["padding"] as? Int == 2)
        // sh parses the chain argument back to the exact old command.
        let rest = String(cmd.dropFirst(hook.count))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "f() { printf '%s' \"$3\"; }; f" + rest]
        let out = Pipe(); p.standardOutput = out
        try p.run(); p.waitUntilExit()
        #expect(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == old)
        // Reinstall doesn't wrap twice.
        let again = try inst.planStatuslineInstall()
        #expect(again.chainedCommand == old)
        try inst.applyStatusline(again, isInstall: true)
        #expect(try statusLine(url)?["command"] as? String == cmd)
        try inst.applyStatusline(try inst.planStatuslineUninstall(), isInstall: false)
        #expect(try String(contentsOf: url, encoding: .utf8) == existing, "byte-identical")
        #expect(!inst.isStatuslineInstalled())
    }

    @Test("Edited after install: uninstall puts back only the original statusLine")
    func editedAfterInstall() throws {
        let (inst, url) = try sandbox()
        try Data(existing.utf8).write(to: url)
        try inst.applyStatusline(try inst.planStatuslineInstall(), isInstall: true)
        var obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        obj["theme"] = "dark"
        try JSONSerialization.data(withJSONObject: obj).write(to: url)
        try inst.applyStatusline(try inst.planStatuslineUninstall(), isInstall: false)
        let after = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(after["theme"] as? String == "dark")
        #expect(after["model"] as? String == "opus")
        let line = try #require(after["statusLine"] as? [String: Any])
        #expect(line["command"] as? String == #"printf '%s' "$(jq -r '.model.display_name')" | sed 's/x/y/'"#)
        #expect(line["padding"] as? Int == 2)
    }

    @Test("User replaced our statusLine after install: uninstall leaves the file alone")
    func replacedByUser() throws {
        let (inst, url) = try sandbox()
        try Data("{}".utf8).write(to: url)
        try inst.applyStatusline(try inst.planStatuslineInstall(), isInstall: true)
        let mine = Data(#"{"statusLine":{"type":"command","command":"~/bin/mine.sh"}}"#.utf8)
        try mine.write(to: url)
        let plan = try inst.planStatuslineUninstall()
        #expect(!plan.changes)
        try inst.applyStatusline(plan, isInstall: false)
        #expect(try Data(contentsOf: url) == mine)
    }

    @Test("Refuses broken JSON")
    func broken() throws {
        let (inst, url) = try sandbox()
        try Data("{ \"statusLine\": ".utf8).write(to: url)
        #expect(throws: HookInstaller.InstallError.self) { try inst.planStatuslineInstall() }
    }

    @Test("Hooks and statusline coexist: removing hooks keeps the relay")
    func coexist() throws {
        let (inst, url) = try sandbox()
        try Data(existing.utf8).write(to: url)
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        try inst.applyStatusline(try inst.planStatuslineInstall(), isInstall: true)
        try inst.apply(try inst.planUninstall(.claudeCode), isInstall: false)
        #expect(inst.isStatuslineInstalled())
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(root["hooks"] == nil)
        try inst.applyStatusline(try inst.planStatuslineUninstall(), isInstall: false)
        #expect(try statusLine(url)?["command"] as? String == #"printf '%s' "$(jq -r '.model.display_name')" | sed 's/x/y/'"#)
    }
}

// MARK: - pulsenotch-hook statusline (end to end, when the binary is built next to the tests)

private let hookBinary: URL? = {
    var dir = Bundle.module.bundleURL
    for _ in 0..<4 {
        dir = dir.deletingLastPathComponent()
        let candidate = dir.appending(path: "pulsenotch-hook")
        if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
    }
    return nil
}()

@MainActor
@Suite("Usage · pulsenotch-hook statusline (S41)", .serialized, .enabled(if: hookBinary != nil))
struct StatuslineRelayTests {
    nonisolated func runHook(_ args: [String], stdin: String, socket: String) async throws -> (String, Int32, TimeInterval) {
        let bin = try #require(hookBinary)
        return try await Task.detached {
            let p = Process()
            p.executableURL = bin
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PULSENOTCH_SOCKET"] = socket
            env.removeValue(forKey: "PULSENOTCH_STATUSLINE_CHAIN")
            p.environment = env
            let inPipe = Pipe(), outPipe = Pipe()
            p.standardInput = inPipe; p.standardOutput = outPipe
            let start = Date()
            try p.run()
            try inPipe.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
            try inPipe.fileHandleForWriting.close()
            let out = outPipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (String(decoding: out, as: UTF8.self), p.terminationStatus, Date().timeIntervalSince(start))
        }.value
    }

    let json = #"{"session_id":"s9","cwd":"/Users/dev/api","rate_limits":{"five_hour":{"used_percentage":50}}}"#

    @Test("No socket, no chain: prints nothing, exits 0 fast")
    func silent() async throws {
        let (out, code, t) = try await runHook(["statusline"], stdin: json, socket: "/tmp/pn-none-\(UUID()).sock")
        #expect(out.isEmpty)
        #expect(code == 0)
        #expect(t < 1)
    }

    @Test("Chained command gets the same stdin and its stdout passes through exactly")
    func chain() async throws {
        let (out, code, _) = try await runHook(["statusline", "--chain", "printf '[%s]' \"$(cat)\""], stdin: json,
                                               socket: "/tmp/pn-none-\(UUID()).sock")
        #expect(out == "[\(json)]")
        #expect(code == 0)
    }

    @Test("Forwards the JSON to the socket as claude-code / Statusline")
    func forwards() async throws {
        let path = "/tmp/pn-sl-\(UInt32.random(in: 0...UInt32.max)).sock"
        let server = SocketServer(path: path)
        let got = Got()
        try server.start { msg, _ in got.messages.append(msg) }
        defer { server.stop() }
        let (out, _, _) = try await runHook(["statusline", "--chain", "echo hi"], stdin: json, socket: path)
        #expect(out == "hi\n")
        for _ in 0..<100 where got.messages.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        let m = try #require(got.messages.first)
        #expect(m.agent == "claude-code" && m.event == "Statusline" && !m.hold)
        #expect(m.raw == json)
        #expect(Adapters.normalize(m).first?.usage?.fiveHourUsed == 50)
    }

    @MainActor final class Got { var messages: [HookMessage] = [] }
}
