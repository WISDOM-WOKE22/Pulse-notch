import Foundation

/// The per-agent approval modes (AGENTS.md §8.1), written by the app and read by `pulsenotch-hook`
/// so the hook knows whether to hold a permission request. Missing or unreadable file = Observe for
/// every agent, so the hook never holds unless the user switched Decide on.
public struct AgentModes: Codable, Sendable, Equatable {
    public enum Mode: String, Codable, Sendable, CaseIterable { case observe, decide, off }

    public var modes: [String: Mode]
    /// Seconds the hook waits for a decision before falling back to the agent's own prompt.
    public var decisionTimeout: Double

    public init(modes: [String: Mode] = [:], decisionTimeout: Double = 60) {
        self.modes = modes
        self.decisionTimeout = decisionTimeout
    }

    public func mode(for agent: String) -> Mode { modes[agent] ?? .observe }

    /// The decision timeout's range (Settings › Agents › Approvals). Installed approval hooks always allow
    /// the maximum, so changing the timeout never needs a reinstall.
    public static let minDecisionTimeout: Double = 15
    public static let maxDecisionTimeout: Double = 300

    /// Agents whose decision output is documented and implemented; others can never be put in Decide.
    public static let decideCapable: Set<String> = ["claude-code", "codex", "copilot"]

    /// Overridable with `PULSENOTCH_MODES` (tests, `pn simulate`).
    public static var fileURL: URL {
        if let p = ProcessInfo.processInfo.environment["PULSENOTCH_MODES"], !p.isEmpty { return URL(fileURLWithPath: p) }
        return PulseProtocol.supportDirectory.appending(path: "agent-modes.json")
    }

    public static func load(from url: URL = fileURL) -> AgentModes {
        guard let data = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(AgentModes.self, from: data) else { return AgentModes() }
        return AgentModes(modes: m.modes, decisionTimeout: min(max(m.decisionTimeout, minDecisionTimeout), maxDecisionTimeout))
    }

    public func save(to url: URL = fileURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        try e.encode(self).write(to: url, options: .atomic)
    }
}
