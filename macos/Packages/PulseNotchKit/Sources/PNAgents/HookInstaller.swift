import CryptoKit
import Foundation
import PNProtocol

/// AGENTS.md §15–16: edits only the hook entries PulseNotch owns (matched by the hook's command
/// path), shows a diff first, keeps a timestamped backup, and uninstalls back to the exact original
/// bytes when nothing else changed the file since.
public struct HookInstaller: Sendable {
    public enum Target: String, CaseIterable, Sendable {
        case claudeCode = "claude-code", codex, copilot

        public var displayName: String { AgentKind(wire: rawValue).displayName }

        public func configURL(home: URL) -> URL {
            switch self {
            case .claudeCode: home.appending(path: ".claude/settings.json")
            case .codex: home.appending(path: ".codex/hooks.json")
            case .copilot: home.appending(path: ".copilot/hooks/pulsenotch.json")
            }
        }

        /// AGENTS.md §3.2: only the events PulseNotch uses.
        public var events: [String] {
            switch self {
            case .claudeCode: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                               "PermissionRequest", "Notification", "Stop", "StopFailure", "Interrupt", "SubagentStart",
                               "SubagentStop", "TaskCreated", "TaskCompleted", "PreCompact", "SessionEnd"]
            case .codex: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop",
                          "Interrupt", "SubagentStart", "SubagentStop", "PreCompact", "SessionEnd"]
            case .copilot: ["sessionStart", "userPromptSubmitted", "preToolUse", "postToolUse", "postToolUseFailure",
                            "permissionRequest", "notification", "agentStop", "errorOccurred", "subagentStart",
                            "subagentStop", "preCompact", "sessionEnd"]
            }
        }

        /// Seconds the agent lets each hook run. Approval hooks get the longest decision timeout plus
        /// 15 s, whatever the current setting, so a longer timeout chosen later still works without a
        /// reinstall (the hook itself gives up at the *current* timeout). SessionEnd/Interrupt are capped
        /// low by Codex.
        func timeout(for event: String) -> Int {
            if DecisionEncoder.isApprovalEvent(agent: rawValue, event: event) { return Int(AgentModes.maxDecisionTimeout) + 15 }
            if self == .codex, event == "SessionEnd" || event == "Interrupt" { return 1 }
            return 5
        }
    }

    public struct Plan: Sendable {
        public let target: Target
        public let url: URL
        public let before: Data?
        public let after: Data?
        public var diff: String { LineDiff.unified(old: before.map { String(decoding: $0, as: UTF8.self) } ?? "",
                                                   new: after.map { String(decoding: $0, as: UTF8.self) } ?? "") }
        public var changes: Bool { before != after }
    }

    public enum InstallError: Error, LocalizedError {
        case unreadable(URL), timeoutTooShort
        public var errorDescription: String? {
            switch self {
            case .unreadable(let u): "\(u.path) isn't valid JSON; PulseNotch won't edit it."
            case .timeoutTooShort: "The hook timeout must be longer than the decision timeout."
            }
        }
    }

    public let home: URL
    public let hookPath: String
    public let stateDir: URL
    public var decisionTimeout: Double

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, hookPath: String,
                stateDir: URL = PulseProtocol.supportDirectory.appending(path: "hooks"), decisionTimeout: Double = 60) {
        self.home = home; self.hookPath = hookPath; self.stateDir = stateDir; self.decisionTimeout = decisionTimeout
    }

    func isOurs(_ command: String) -> Bool { command.contains("pulsenotch-hook") }

    func command(_ target: Target, _ event: String) -> String { "\(shellQuote(hookPath)) \(target.rawValue) \(event)" }

    // MARK: Health

    /// One hook entry as the agent sees it.
    struct Entry: Hashable { var event: String; var command: String; var timeout: Int }

    /// The PulseNotch entries in the agent's config file (others' hooks are ignored).
    func installedEntries(_ target: Target) -> Set<Entry> {
        guard let data = try? Data(contentsOf: target.configURL(home: home)),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any] else { return [] }
        var out = Set<Entry>()
        for (event, value) in hooks {
            for group in value as? [[String: Any]] ?? [] {
                for h in [group] + (group["hooks"] as? [[String: Any]] ?? []) {
                    guard let cmd = (h["command"] as? String) ?? (h["bash"] as? String), isOurs(cmd) else { continue }
                    out.insert(Entry(event: event, command: cmd, timeout: (h["timeout"] as? Int) ?? (h["timeoutSec"] as? Int) ?? 0))
                }
            }
        }
        return out
    }

    func expectedEntries(_ target: Target) -> Set<Entry> {
        Set(target.events.map { Entry(event: $0, command: command(target, $0), timeout: target.timeout(for: $0)) })
    }

    /// Installed, but not what this version would install: an event missing or renamed, the helper at
    /// another path, or an old timeout (e.g. an approval hook that would be cut off before the decision
    /// timeout). Compares entries, not bytes, so the agent reformatting its file isn't "outdated".
    public func needsUpdate(_ target: Target) -> Bool {
        let have = installedEntries(target)
        return !have.isEmpty && have != expectedEntries(target)
    }

    public struct Health: Equatable, Sendable {
        public var installed: Bool
        /// The helper the hooks call exists and can run.
        public var helperOK: Bool
        public var upToDate: Bool
        public var problems: [String]
        public var ok: Bool { installed && helperOK && upToDate }
    }

    public func health(_ target: Target) -> Health {
        let installed = isInstalled(target)
        let helperOK = FileManager.default.isExecutableFile(atPath: hookPath) // follows links: a dangling link fails
        let upToDate = !needsUpdate(target)
        var problems: [String] = []
        if installed, !helperOK { problems.append("The hook helper is missing at \(hookPath).") }
        if installed, !upToDate { problems.append("The hooks are from an older version: update them.") }
        return Health(installed: installed, helperOK: helperOK, upToDate: upToDate, problems: problems)
    }

    public func isInstalled(_ target: Target) -> Bool {
        // Only the "hooks" section counts: the statusline relay also mentions pulsenotch-hook.
        guard let data = try? Data(contentsOf: target.configURL(home: home)) else { return false }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return String(decoding: data, as: UTF8.self).contains("pulsenotch-hook")
        }
        guard let hooks = root["hooks"], let d = try? JSONSerialization.data(withJSONObject: hooks) else { return false }
        return String(decoding: d, as: UTF8.self).contains("pulsenotch-hook")
    }

    // MARK: Plans

    public func planInstall(_ target: Target) throws -> Plan {
        let url = target.configURL(home: home)
        let before = try? Data(contentsOf: url)
        var root: [String: Any] = [:]
        if let before, !before.isEmpty {
            guard let obj = (try? JSONSerialization.jsonObject(with: before)) as? [String: Any] else { throw InstallError.unreadable(url) }
            root = obj
        }
        root = stripped(root, target: target)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for event in target.events {
            let command = command(target, event)
            let timeout = target.timeout(for: event)
            guard timeout > Int(decisionTimeout) || !DecisionEncoder.isApprovalEvent(agent: target.rawValue, event: event) else { throw InstallError.timeoutTooShort }
            var list = hooks[event] as? [Any] ?? []
            switch target {
            case .claudeCode, .codex:
                list.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]])
            case .copilot:
                list.append(["type": "command", "bash": command, "timeoutSec": timeout])
            }
            hooks[event] = list
        }
        root["hooks"] = hooks
        if target == .copilot { root["version"] = 1 }
        return Plan(target: target, url: url, before: before, after: try encode(root))
    }

    public func planUninstall(_ target: Target) throws -> Plan {
        let url = target.configURL(home: home)
        let before = try? Data(contentsOf: url)
        guard let before else { return Plan(target: target, url: url, before: nil, after: nil) }
        // Byte-identical round trip: nothing else touched the file since we wrote it.
        if let record = loadRecord(target), record.writtenHash == hash(before) {
            return Plan(target: target, url: url, before: before, after: record.original)
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: before)) as? [String: Any] else { throw InstallError.unreadable(url) }
        let cleaned = stripped(obj, target: target)
        if target == .copilot, (cleaned["hooks"] as? [String: Any])?.isEmpty ?? true { return Plan(target: target, url: url, before: before, after: nil) }
        return Plan(target: target, url: url, before: before, after: try encode(cleaned))
    }

    // MARK: Apply

    /// Writes the plan: backup first, then an atomic write. `after == nil` deletes the file.
    public func apply(_ plan: Plan, isInstall: Bool) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: stateDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let before = plan.before {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try before.write(to: stateDir.appending(path: "\(plan.target.rawValue)-\(stamp).bak"), options: .atomic)
        }
        if let after = plan.after {
            try fm.createDirectory(at: plan.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try after.write(to: plan.url, options: .atomic)
        } else if fm.fileExists(atPath: plan.url.path) {
            try fm.removeItem(at: plan.url)
        }
        if isInstall {
            // Keep the very first original, even across reinstalls.
            let original = loadRecord(plan.target).map(\.original) ?? plan.before
            saveRecord(Record(original: original ?? nil, writtenHash: plan.after.map(hash) ?? ""), plan.target)
        } else {
            try? fm.removeItem(at: recordURL(plan.target))
        }
    }

    // MARK: Internals

    func stripped(_ root: [String: Any], target: Target) -> [String: Any] {
        var root = root
        guard var hooks = root["hooks"] as? [String: Any] else { return root }
        for (event, value) in hooks {
            guard var list = value as? [Any] else { continue }
            list = list.compactMap { entry -> Any? in
                guard var group = entry as? [String: Any] else { return entry }
                if let cmd = (group["command"] as? String) ?? (group["bash"] as? String), isOurs(cmd) { return nil }
                if var inner = group["hooks"] as? [[String: Any]] {
                    inner.removeAll { isOurs(($0["command"] as? String) ?? "") }
                    if inner.isEmpty { return nil }
                    group["hooks"] = inner
                }
                return group
            }
            if list.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = list }
        }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        return root
    }

    func encode(_ obj: [String: Any]) throws -> Data {
        var d = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        d.append(0x0A)
        return d
    }

    func shellQuote(_ s: String) -> String {
        s.allSatisfy { $0.isLetter || $0.isNumber || "/._-~".contains($0) } ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    struct Record: Codable { var original: Data?; var writtenHash: String }
    func recordURL(_ t: Target) -> URL { stateDir.appending(path: "\(t.rawValue).install.json") }
    func loadRecord(_ t: Target) -> Record? { (try? Data(contentsOf: recordURL(t))).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } }
    func saveRecord(_ r: Record, _ t: Target) { try? JSONEncoder().encode(r).write(to: recordURL(t), options: .atomic) }
    func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}

/// A compact line diff for the preview sheet.
public enum LineDiff {
    public static func unified(old: String, new: String) -> String {
        let a = old.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let b = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let n = a.count, m = b.count
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var out: [String] = []
        var i = 0, j = 0
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] { out.append("  " + a[i]); i += 1; j += 1 }
            else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] { out.append("+ " + b[j]); j += 1 }
            else { out.append("- " + a[i]); i += 1 }
        }
        return out.joined(separator: "\n")
    }
}
