import Foundation
import Testing
@testable import PNAgents
import PNProtocol
import PNTestSupport

/// AGENTS.md §17 safety suite: no timeout, crash, malformed payload or socket error turns into allow.
@Suite("Safety: never fail open")
struct SafetyTests {
    @Test("Garbage replies never parse as allow", arguments: 0..<300)
    func fuzzReply(seed: Int) {
        var rng = SplitMix(seed: UInt64(seed))
        let alphabet = Array(#"{}":,allowdenynoe decision message " \ ALLOW Allow true 1"#.utf8)
        let len = Int(rng.next() % 80)
        let bytes = (0..<len).map { _ in alphabet[Int(rng.next() % UInt64(alphabet.count))] }
        let r = DecisionReply.parse(Data(bytes))
        let exact = (try? JSONSerialization.jsonObject(with: Data(bytes))) as? [String: Any]
        if r.decision == .allow { #expect(exact?["decision"] as? String == "allow") }
    }

    @Test("Only an explicit allow encodes to an allow, for every agent and event")
    func encoder() {
        let agents = ["claude-code", "codex", "copilot", "cursor", "gemini", "opencode", "custom"]
        let events = ["PermissionRequest", "permissionRequest", "PreToolUse", "beforeShellExecution", "Stop"]
        for a in agents {
            for e in events {
                #expect(DecisionEncoder.encode(.noDecision, agent: a, event: e) == .passThrough)
                let deny = DecisionEncoder.encode(DecisionReply(decision: .deny, message: "no"), agent: a, event: e)
                #expect(deny.stdout?.contains("allow") != true)
                let allow = DecisionEncoder.encode(DecisionReply(decision: .allow), agent: a, event: e)
                if !DecisionEncoder.isApprovalEvent(agent: a, event: e) { #expect(allow == .passThrough, "\(a) \(e)") }
            }
        }
        #expect(DecisionEncoder.encode(DecisionReply(decision: .allow), agent: "claude-code", event: "PermissionRequest").stdout
                == #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#)
        #expect(DecisionEncoder.encode(DecisionReply(decision: .deny, message: "use the staging DB"), agent: "copilot", event: "permissionRequest").stdout
                == #"{"behavior":"deny","message":"use the staging DB"}"#)
        #expect(!AgentModes.decideCapable.contains("cursor"))
    }

    @Test("Missing or broken modes file means Observe for everyone")
    func modes() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pn-modes-\(UUID()).json")
        #expect(AgentModes.load(from: url).mode(for: "claude-code") == .observe)
        try Data("{nope".utf8).write(to: url)
        #expect(AgentModes.load(from: url).mode(for: "claude-code") == .observe)
        try AgentModes(modes: ["claude-code": .decide], decisionTimeout: 5).save(to: url)
        let m = AgentModes.load(from: url)
        #expect(m.mode(for: "claude-code") == .decide)
        #expect(m.decisionTimeout == 15, "clamped to 15–300 s")
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
