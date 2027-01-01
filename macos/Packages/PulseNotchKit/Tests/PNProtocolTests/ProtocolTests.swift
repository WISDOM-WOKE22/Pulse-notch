import Foundation
import Testing
@testable import PNProtocol

@Suite("Socket protocol v1")
struct ProtocolTests {
    @Test("A hook message round-trips as one NDJSON line")
    func roundTrip() throws {
        let msg = HookMessage(agent: "claude-code", event: "PreToolUse", raw: #"{"tool_name":"Bash"}"#,
                              env: HookEnv(pid: 4121, tty: "/dev/ttys004", term: "iTerm.app", cwd: "/Users/me/api", branch: "main"),
                              ts: Date(timeIntervalSince1970: 1_798_709_263.12))
        let line = try PulseCoding.line(msg)
        #expect(line.last == 0x0A)
        #expect(line.dropLast().contains(0x0A) == false)
        let back = try PulseCoding.decoder.decode(HookMessage.self, from: line.dropLast())
        #expect(back.agent == msg.agent && back.event == msg.event && back.env == msg.env && back.v == 1)
        #expect(abs(back.ts.timeIntervalSince(msg.ts)) < 0.001)
    }

    @Test("Raw payloads are capped at 64 KB")
    func cap() {
        let big = String(repeating: "x", count: 100_000)
        #expect(HookMessage(agent: "a", event: "e", raw: big, env: .init()).raw.utf8.count == PulseProtocol.maxRawBytes)
    }

    /// AGENTS.md §1.3: fail safe, never fail open.
    @Test("Anything that isn't an explicit allow/deny is 'no decision'", arguments: [
        "", "garbage", "{}", #"{"decision":"ALLOW"}"#, #"{"decision":"yes"}"#, #"{"decision":null}"#, "[1,2]",
    ])
    func neverFailsOpen(reply: String) {
        #expect(DecisionReply.parse(Data(reply.utf8)).decision == .none)
    }

    @Test("Explicit decisions parse")
    func explicit() {
        #expect(DecisionReply.parse(Data(#"{"decision":"allow"}"#.utf8)).decision == .allow)
        let deny = DecisionReply.parse(Data(#"{"decision":"deny","message":"use pnpm"}"#.utf8))
        #expect(deny == DecisionReply(decision: .deny, message: "use pnpm"))
    }
}
