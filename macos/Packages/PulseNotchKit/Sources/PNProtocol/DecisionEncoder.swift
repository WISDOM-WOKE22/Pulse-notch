import Foundation

/// Turns PulseNotch's decision into what each agent reads from a permission hook (AGENTS.md §8.3).
///
/// Safety rule (§1.3): only an explicit `.allow` reply ever produces an allow. `.none`, a timeout, a
/// crash or anything unknown produces "no output", which every supported agent documents as
/// "fall back to the normal permission prompt".
public enum DecisionEncoder {
    public struct Output: Equatable, Sendable {
        public var stdout: String?
        public var exitCode: Int32
        public static let passThrough = Output(stdout: nil, exitCode: 0)
    }

    public static func encode(_ reply: DecisionReply, agent: String, event: String) -> Output {
        guard reply.decision != .none else { return .passThrough }
        let message = reply.message.map { String($0.prefix(2000)) }
        switch (agent, event) {
        case ("claude-code", "PermissionRequest"), ("codex", "PermissionRequest"):
            // Claude Code hooks reference / Codex hooks docs: hookSpecificOutput.decision.behavior.
            var decision: [String: Any] = ["behavior": reply.decision == .allow ? "allow" : "deny"]
            if reply.decision == .deny, let message, !message.isEmpty { decision["message"] = message }
            return json(["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]])
        case ("copilot", "permissionRequest"), ("copilot", "PermissionRequest"):
            // Copilot CLI hooks reference: top-level behavior / message.
            var out: [String: Any] = ["behavior": reply.decision == .allow ? "allow" : "deny"]
            if reply.decision == .deny, let message, !message.isEmpty { out["message"] = message }
            return json(out)
        default:
            // Cursor, Gemini and every other agent/event: not implemented, so never decide.
            return .passThrough
        }
    }

    /// Events on which a hook may hold for a decision.
    public static func isApprovalEvent(agent: String, event: String) -> Bool {
        switch agent {
        case "claude-code", "codex": event == "PermissionRequest"
        case "copilot": event == "permissionRequest" || event == "PermissionRequest"
        default: false
        }
    }

    private static func json(_ object: [String: Any]) -> Output {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return .passThrough }
        return Output(stdout: s, exitCode: 0)
    }
}
