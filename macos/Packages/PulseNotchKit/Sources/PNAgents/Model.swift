import Foundation
import PNProtocol

/// AGENTS.md §4 — one model for every agent.
public enum AgentKind: Hashable, Sendable, Codable {
    case claudeCode, codex, cursor, copilot, gemini, opencode, amp, aider
    case custom(String)

    public init(wire: String) {
        switch wire {
        case "claude-code", "claude": self = .claudeCode
        case "codex": self = .codex
        case "cursor": self = .cursor
        case "copilot": self = .copilot
        case "gemini": self = .gemini
        case "opencode": self = .opencode
        case "amp": self = .amp
        case "aider": self = .aider
        default: self = .custom(wire)
        }
    }

    public var wire: String {
        switch self {
        case .claudeCode: "claude-code"
        case .codex: "codex"
        case .cursor: "cursor"
        case .copilot: "copilot"
        case .gemini: "gemini"
        case .opencode: "opencode"
        case .amp: "amp"
        case .aider: "aider"
        case .custom(let n): n
        }
    }

    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .copilot: "Copilot CLI"
        case .gemini: "Gemini CLI"
        case .opencode: "OpenCode"
        case .amp: "Amp"
        case .aider: "Aider"
        case .custom(let n): n.isEmpty ? "Agent" : n
        }
    }

    /// Asset name of the official logo (AGENTS.md §1.1); nil → Sparkle.
    public var logoAsset: String? {
        switch self {
        case .claudeCode: "logo-claude-code" // the Claude Code mark (Figma Logo/Claude Code); logo-claude is the Claude app
        case .codex: "logo-codex"
        case .cursor: "logo-cursor"
        case .copilot: "logo-copilot"
        case .gemini: "logo-gemini-cli"
        case .opencode: "logo-opencode"
        case .amp: "logo-amp"
        case .aider, .custom: nil
        }
    }

    /// Marks that are their own rounded square (Codex, Gemini CLI) fill the tile; the others sit
    /// on the dark tile with padding (Figma *Agent Tile* set).
    public var logoFillsTile: Bool { self == .codex || self == .gemini }
}

public enum ToolKind: Hashable, Sendable {
    case edit, write, read, bash, search, web, mcp, task, subagent
    case other(String)
}

public enum StepState: String, Sendable { case running, done, failed, waiting }

public struct Step: Identifiable, Hashable, Sendable {
    public var id: String
    public var tool: ToolKind
    public var title: String
    public var detail: String?
    public var state: StepState
    public var startedAt: Date
    public var endedAt: Date?
    /// Ids of steps merged into this one (collapsed reads), so their end events still match.
    public var aliases: [String] = []
    /// Steps of a collapsed group still running.
    public var openParts: Int = 1

    /// Files in a collapsed "Read N files" step, else 1.
    public var groupCount: Int {
        guard title.hasPrefix("Read "), title.hasSuffix(" files"), let n = Int(title.dropFirst(5).dropLast(6)) else { return 1 }
        return n
    }

    public init(id: String, tool: ToolKind, title: String, detail: String? = nil, state: StepState = .running,
                startedAt: Date, endedAt: Date? = nil) {
        self.id = id; self.tool = tool; self.title = title; self.detail = detail
        self.state = state; self.startedAt = startedAt; self.endedAt = endedAt
    }
}

public struct AgentTask: Identifiable, Hashable, Sendable {
    public var id: String
    public var subject: String
    public var done: Bool
}

public enum Risk: Hashable, Sendable {
    case none
    case destructive(String)
    case privileged(String)
    case outsideProject(String)
    case exfiltration(String)

    public var reason: String? {
        switch self {
        case .none: nil
        case .destructive(let r), .privileged(let r), .outsideProject(let r), .exfiltration(let r): r
        }
    }
    public var isDestructive: Bool { if case .destructive = self { true } else { false } }
    public var isRisky: Bool { self != .none }
}

public struct PermissionAsk: Identifiable, Hashable, Sendable {
    /// Random 128-bit id (AGENTS.md §15).
    public var id: String
    public var sessionKey: String
    public var toolName: String
    public var title: String
    public var detail: String?
    public var risk: Risk
    /// True when a hook connection is held open and PulseNotch can answer (Decide mode).
    public var canDecide: Bool
    public var via: String?
    public var at: Date

    public static func newID() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<2).map { _ in String(format: "%016llx", g.next() as UInt64) }.joined()
    }
}

public enum ResolutionSource: String, Sendable { case notch, terminal, timeout, ended }

public struct UsageSample: Hashable, Sendable {
    public var fiveHourUsed: Double?
    public var fiveHourResetsAt: Date?
    public var weekUsed: Double?
    public var weekResetsAt: Date?
    public var contextUsed: Double?
    public var costUSD: Double?

    public init(fiveHourUsed: Double? = nil, fiveHourResetsAt: Date? = nil, weekUsed: Double? = nil, weekResetsAt: Date? = nil,
                contextUsed: Double? = nil, costUSD: Double? = nil) {
        self.fiveHourUsed = fiveHourUsed; self.fiveHourResetsAt = fiveHourResetsAt
        self.weekUsed = weekUsed; self.weekResetsAt = weekResetsAt
        self.contextUsed = contextUsed; self.costUSD = costUSD
    }
}

public enum EventKind: Hashable, Sendable {
    case sessionStarted, turnStarted, stepStarted, stepEnded, stepFailed
    case permissionRequested, permissionResolved(ResolutionSource)
    case waitingForUser, questionAsked
    case turnEnded, turnFailed, interrupted
    case subagentStarted, subagentEnded
    case taskCreated, taskCompleted
    case compacting, usageUpdated, sessionEnded
}

public struct NormalizedEvent: Sendable {
    public var sessionKey: String
    public var agent: AgentKind
    public var kind: EventKind
    public var at: Date
    public var turnId: String?
    /// Sub-agent id for events from a sub-agent; the session is then a child of `sessionKey`.
    public var subagentID: String?
    public var subagentType: String?
    public var step: Step?
    public var permission: PermissionAsk?
    public var task: AgentTask?
    public var message: String?
    public var usage: UsageSample?
    public var title: String?
    public var env: HookEnv
    public var model: String?
    /// Dedupe key (AGENTS.md §14).
    public var dedupeID: String?

    public init(sessionKey: String, agent: AgentKind, kind: EventKind, at: Date, env: HookEnv) {
        self.sessionKey = sessionKey; self.agent = agent; self.kind = kind; self.at = at; self.env = env
    }
}
