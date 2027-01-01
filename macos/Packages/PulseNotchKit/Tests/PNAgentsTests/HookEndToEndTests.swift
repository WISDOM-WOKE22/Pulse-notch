import Foundation
import Testing
@testable import PNAgents
import PNProtocol

private final class BundleMarker {}

/// The real `pulsenotch-hook` binary, run exactly as each agent runs it: the command string from the
/// installed config, through `/bin/sh -c`, payload on stdin. A test socket server plays the app.
@MainActor
@Suite("Hooks end to end (real helper binary)", .serialized)
struct HookEndToEndTests {
    /// Built next to the test bundle by `swift test`.
    nonisolated static let helper: URL? = {
        let url = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent().appending(path: "pulsenotch-hook")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }()

    struct Run: Sendable { var status: Int32; var stdout: String; var seconds: Double }

    final class Env: @unchecked Sendable {
        let dir = FileManager.default.temporaryDirectory.appending(path: "pn-e2e-\(UUID().uuidString.prefix(8))")
        var socket: String { "/tmp/pn-e2e-\(dir.lastPathComponent.suffix(8)).sock" }
        var modes: URL { dir.appending(path: "modes.json") }
        init() { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    }

    nonisolated static func run(_ command: String, stdin: String, env: Env, socket: String? = nil) async -> Run {
        await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", command]
            var e = ProcessInfo.processInfo.environment
            e["PULSENOTCH_SOCKET"] = socket ?? env.socket
            e["PULSENOTCH_MODES"] = env.modes.path
            p.environment = e
            let input = Pipe(), output = Pipe()
            p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
            let start = Date()
            do { try p.run() } catch { return Run(status: -1, stdout: "", seconds: 0) }
            try? input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
            try? input.fileHandleForWriting.close()
            let out = output.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return Run(status: p.terminationStatus, stdout: String(decoding: out, as: UTF8.self), seconds: Date().timeIntervalSince(start))
        }.value
    }

    /// The commands the installer writes for `target`, keyed by event.
    func installedCommands(_ target: HookInstaller.Target, env: Env) throws -> [String: String] {
        let helper = try #require(Self.helper)
        let inst = HookInstaller(home: env.dir, hookPath: helper.path, stateDir: env.dir.appending(path: "state"))
        let after = try #require(try inst.planInstall(target).after)
        let obj = try JSONSerialization.jsonObject(with: after) as! [String: Any]
        var out: [String: String] = [:]
        for (event, list) in obj["hooks"] as! [String: Any] {
            for g in list as! [[String: Any]] {
                for h in [g] + (g["hooks"] as? [[String: Any]] ?? []) {
                    if let c = (h["command"] as? String) ?? (h["bash"] as? String) { out[event] = c }
                }
            }
        }
        return out
    }

    func payload(_ event: String) -> String {
        #"{"session_id":"e2e-1","sessionId":"e2e-1","cwd":"/tmp","hook_event_name":"\#(event)","tool_name":"Bash","tool_input":{"command":"ls"}}"#
    }

    func server(_ env: Env, reply: DecisionReply? = nil) throws -> (SocketServer, () -> [HookMessage]) {
        var got: [HookMessage] = []
        let s = SocketServer(path: env.socket)
        try s.start { msg, conn in
            got.append(msg)
            if msg.hold, let reply { conn.reply(reply) }
        }
        return (s, { got })
    }

    func waitFor(_ cond: () -> Bool) async {
        for _ in 0..<150 where !cond() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("Every event each agent is set up for runs, stays silent, exits 0 fast and reaches the app",
          .enabled(if: helper != nil), arguments: HookInstaller.Target.allCases)
    func everyEvent(_ target: HookInstaller.Target) async throws {
        let env = Env()
        try AgentModes(modes: [target.rawValue: .observe]).save(to: env.modes)
        let (srv, received) = try server(env)
        defer { srv.stop() }
        let commands = try installedCommands(target, env: env)
        #expect(Set(commands.keys) == Set(target.events))
        for event in target.events {
            let r = await Self.run(try #require(commands[event]), stdin: payload(event), env: env)
            #expect(r.status == 0, "\(event)")
            #expect(r.stdout.isEmpty, "\(event) prints nothing")
            #expect(r.seconds < 1.5, "\(event) took \(r.seconds) s") // the helper's own budget is 0.2 s; process start adds the rest
            await waitFor { received().contains { $0.agent == target.rawValue && $0.event == event } }
            #expect(received().contains { $0.agent == target.rawValue && $0.event == event && !$0.hold }, "\(event) reached the app")
        }
    }

    @Test("Decide: Allow and Deny from the notch become the agent's answer",
          .enabled(if: helper != nil), arguments: HookInstaller.Target.allCases)
    func decide(_ target: HookInstaller.Target) async throws {
        let env = Env()
        try AgentModes(modes: [target.rawValue: .decide], decisionTimeout: 30).save(to: env.modes)
        let commands = try installedCommands(target, env: env)
        let event = try #require(target.events.first { DecisionEncoder.isApprovalEvent(agent: target.rawValue, event: $0) })
        for (reply, behavior) in [(DecisionReply(decision: .allow), "allow"), (DecisionReply(decision: .deny, message: "not now"), "deny")] {
            let (srv, received) = try server(env, reply: reply)
            let r = await Self.run(try #require(commands[event]), stdin: payload(event), env: env)
            srv.stop()
            #expect(received().first?.hold == true)
            #expect(r.status == 0)
            let json = try #require(try JSONSerialization.jsonObject(with: Data(r.stdout.utf8)) as? [String: Any], "valid JSON: \(r.stdout)")
            let decision = (json["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any] ?? json
            #expect(decision["behavior"] as? String == behavior)
            if behavior == "deny" { #expect(decision["message"] as? String == "not now") }
        }
    }

    @Test("No decision, or the app not running: nothing printed, so the agent asks in its own terminal",
          .enabled(if: helper != nil))
    func noDecision() async throws {
        let env = Env()
        try AgentModes(modes: ["claude-code": .decide], decisionTimeout: 30).save(to: env.modes)
        let commands = try installedCommands(.claudeCode, env: env)
        let command = try #require(commands["PermissionRequest"])
        let (srv, _) = try server(env, reply: DecisionReply(decision: .none))
        let silent = await Self.run(command, stdin: payload("PermissionRequest"), env: env)
        srv.stop()
        #expect(silent.status == 0 && silent.stdout.isEmpty)

        let missing = await Self.run(command, stdin: payload("PermissionRequest"), env: env, socket: env.dir.appending(path: "none.sock").path)
        #expect(missing.status == 0 && missing.stdout.isEmpty)
        #expect(missing.seconds < 1.5, "doesn't wait when the app isn't running")
    }

    @Test("Observe mode never holds a permission request", .enabled(if: helper != nil))
    func observeDoesNotHold() async throws {
        let env = Env()
        try AgentModes(modes: ["claude-code": .observe]).save(to: env.modes)
        let (srv, received) = try server(env, reply: DecisionReply(decision: .allow))
        defer { srv.stop() }
        let commands = try installedCommands(.claudeCode, env: env)
        let command = try #require(commands["PermissionRequest"])
        let r = await Self.run(command, stdin: payload("PermissionRequest"), env: env)
        #expect(r.stdout.isEmpty, "never allows on its own")
        await waitFor { !received().isEmpty }
        #expect(received().first?.hold == false)
    }

    @Test("Status line: forwards to the app and the user's own status line still prints", .enabled(if: helper != nil))
    func statusline() async throws {
        let env = Env()
        let (srv, received) = try server(env)
        defer { srv.stop() }
        let helper = try #require(Self.helper).path
        let r = await Self.run("'\(helper)' statusline --chain 'printf mine'", stdin: #"{"session_id":"e2e-1","model":{"display_name":"Opus"}}"#, env: env)
        #expect(r.status == 0 && r.stdout == "mine")
        await waitFor { !received().isEmpty }
        #expect(received().first?.event == "Statusline")
    }
}
