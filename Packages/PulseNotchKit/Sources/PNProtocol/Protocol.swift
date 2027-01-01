import Foundation

/// The socket protocol between agent hooks / plugins / `pn` and PulseNotch.app (AGENTS.md §2.3).
/// Newline-delimited JSON, version 1. This target has no app dependencies, so the CLI tools stay tiny.
public enum PulseProtocol {
    public static let version = 1
    /// Raw agent payloads are capped (AGENTS.md §2.3).
    public static let maxRawBytes = 64 * 1024
    /// A whole line, including envelope.
    public static let maxLineBytes = 72 * 1024

    /// `~/Library/Application Support/PulseNotch`
    public static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/PulseNotch", directoryHint: .isDirectory)
    }

    /// `~/Library/Application Support/PulseNotch/pulse.sock`, overridable for tests with `PULSENOTCH_SOCKET`.
    public static var socketPath: String {
        if let override = ProcessInfo.processInfo.environment["PULSENOTCH_SOCKET"], !override.isEmpty { return override }
        return supportDirectory.appending(path: "pulse.sock").path(percentEncoded: false)
    }
}

/// Terminal / process context added by `pulsenotch-hook` for Jump to Window (AGENTS.md §2.1).
public struct HookEnv: Codable, Sendable, Equatable {
    public var pid: Int32?
    public var ppid: Int32?
    public var tty: String?
    public var term: String?
    public var termSession: String?
    public var tmux: String?
    public var tmuxPane: String?
    public var vscodePID: Int32?
    public var bundleID: String?
    public var cwd: String?
    public var branch: String?

    public init(pid: Int32? = nil, ppid: Int32? = nil, tty: String? = nil, term: String? = nil,
                termSession: String? = nil, tmux: String? = nil, tmuxPane: String? = nil,
                vscodePID: Int32? = nil, bundleID: String? = nil, cwd: String? = nil, branch: String? = nil) {
        self.pid = pid; self.ppid = ppid; self.tty = tty; self.term = term; self.termSession = termSession
        self.tmux = tmux; self.tmuxPane = tmuxPane; self.vscodePID = vscodePID; self.bundleID = bundleID
        self.cwd = cwd; self.branch = branch
    }
}

/// One message from a hook or plugin.
public struct HookMessage: Codable, Sendable, Equatable {
    public var v: Int
    /// `claude-code`, `codex`, `cursor`, `copilot`, `gemini`, `opencode`, `amp`, `pn`, or a custom name.
    public var agent: String
    /// The agent's own event name, e.g. `PreToolUse`.
    public var event: String
    /// True when the sender keeps the connection open and waits for a `DecisionReply`.
    public var hold: Bool
    /// The agent's original payload, as UTF-8 JSON text (capped at `maxRawBytes`).
    public var raw: String
    public var env: HookEnv
    public var ts: Date

    public init(agent: String, event: String, hold: Bool = false, raw: String, env: HookEnv, ts: Date = Date()) {
        v = PulseProtocol.version
        self.agent = agent
        self.event = event
        self.hold = hold
        self.raw = raw.utf8.count > PulseProtocol.maxRawBytes ? String(decoding: Array(raw.utf8.prefix(PulseProtocol.maxRawBytes)), as: UTF8.self) : raw
        self.env = env
        self.ts = ts
    }
}

/// The app's answer to a held message. Anything other than an explicit allow/deny, including a
/// timeout, a crash or a malformed reply, is `.none`: fall back to the agent's own prompt (AGENTS.md §1.3).
public struct DecisionReply: Codable, Sendable, Equatable {
    public enum Decision: String, Codable, Sendable { case allow, deny, none }
    public var decision: Decision
    public var message: String?

    public init(decision: Decision, message: String? = nil) {
        self.decision = decision
        self.message = message
    }

    public static let noDecision = DecisionReply(decision: .none)

    /// Never fails open: anything unreadable becomes `.none`.
    public static func parse(_ line: Data) -> DecisionReply {
        (try? PulseCoding.decoder.decode(DecisionReply.self, from: line)) ?? .noDecision
    }
}

public enum PulseCoding {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)))
        }
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let date = try? Date(s, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) { return date }
            if let date = try? Date(s, strategy: .iso8601) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }()

    /// One NDJSON line (no embedded newlines; JSON escapes them).
    public static func line<T: Encodable>(_ value: T) throws -> Data {
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }
}
