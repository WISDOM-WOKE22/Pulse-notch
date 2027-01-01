import Foundation

/// Statusline relay for Claude Code (AGENTS.md §12), opt-in with a diff preview.
/// Install sets `statusLine` to `<hook> statusline`, wrapping a statusline the user already has as
/// `<hook> statusline --chain '<old command>'` so their terminal status line is unchanged.
/// Uninstall gives back the exact original bytes when nothing else touched the file since; otherwise
/// it puts back only the original `statusLine` value (or removes the key if there was none).
extension HookInstaller {
    public struct StatuslinePlan: Sendable {
        public let url: URL
        public let before: Data?
        public let after: Data?
        /// The `statusLine` value found before install (JSON), kept so uninstall can restore it.
        let previous: Data?
        public var diff: String { LineDiff.unified(old: before.map { String(decoding: $0, as: UTF8.self) } ?? "",
                                                   new: after.map { String(decoding: $0, as: UTF8.self) } ?? "") }
        public var changes: Bool { before != after }
        /// The user's existing statusline command that the relay will chain to, if any.
        public let chainedCommand: String?
    }

    struct StatuslineRecord: Codable { var original: Data?; var writtenHash: String; var previous: Data? }

    public var claudeSettingsURL: URL { Target.claudeCode.configURL(home: home) }

    func statuslineCommand(chain: String?) -> String {
        let base = "\(shellQuote(hookPath)) statusline"
        guard let chain, !chain.isEmpty else { return base }
        return base + " --chain " + Self.singleQuote(chain)
    }

    /// Always single-quoted, so any command (pipes, `$(…)`, quotes) survives `sh` parsing byte for byte.
    static func singleQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func isRelay(_ command: String?) -> Bool {
        guard let command else { return false }
        return command.contains("pulsenotch-hook") && command.contains(" statusline")
    }

    public func isStatuslineInstalled(settingsURL: URL? = nil) -> Bool {
        let url = settingsURL ?? claudeSettingsURL
        guard let data = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return Self.isRelay((root["statusLine"] as? [String: Any])?["command"] as? String)
    }

    public func planStatuslineInstall(settingsURL: URL? = nil) throws -> StatuslinePlan {
        let url = settingsURL ?? claudeSettingsURL
        let before = try? Data(contentsOf: url)
        var root: [String: Any] = [:]
        if let before, !before.isEmpty {
            guard let obj = (try? JSONSerialization.jsonObject(with: before)) as? [String: Any] else { throw InstallError.unreadable(url) }
            root = obj
        }
        let existing = root["statusLine"] as? [String: Any]
        var previous: Data?
        var chain: String?
        if Self.isRelay(existing?["command"] as? String) {
            // Reinstall: keep chaining to what the user had before the first install.
            let record = loadStatuslineRecord(url)
            previous = record?.previous
            chain = previous.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }?["command"] as? String
        } else if let value = root["statusLine"] {
            previous = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
            if (existing?["type"] as? String ?? "command") == "command" { chain = existing?["command"] as? String }
        }
        // Keep the user's other keys (padding …) when we wrap their command or reinstall over ours.
        var line: [String: Any] = Self.isRelay(existing?["command"] as? String) || chain != nil ? existing ?? [:] : [:]
        line["type"] = "command"
        line["command"] = statuslineCommand(chain: chain)
        root["statusLine"] = line
        return StatuslinePlan(url: url, before: before, after: try encode(root), previous: previous,
                              chainedCommand: chain.flatMap { $0.isEmpty ? nil : $0 })
    }

    public func planStatuslineUninstall(settingsURL: URL? = nil) throws -> StatuslinePlan {
        let url = settingsURL ?? claudeSettingsURL
        let before = try? Data(contentsOf: url)
        let record = loadStatuslineRecord(url)
        guard let before else { return StatuslinePlan(url: url, before: nil, after: nil, previous: nil, chainedCommand: nil) }
        if let record, record.writtenHash == hash(before) {
            return StatuslinePlan(url: url, before: before, after: record.original, previous: record.previous, chainedCommand: nil)
        }
        guard let root = (try? JSONSerialization.jsonObject(with: before)) as? [String: Any] else { throw InstallError.unreadable(url) }
        // Not ours any more (the user replaced it): leave the file alone.
        guard Self.isRelay((root["statusLine"] as? [String: Any])?["command"] as? String) else {
            return StatuslinePlan(url: url, before: before, after: before, previous: nil, chainedCommand: nil)
        }
        var cleaned = root
        if let prev = record?.previous, let value = try? JSONSerialization.jsonObject(with: prev, options: .fragmentsAllowed) {
            cleaned["statusLine"] = value
        } else {
            cleaned.removeValue(forKey: "statusLine")
        }
        return StatuslinePlan(url: url, before: before, after: try encode(cleaned), previous: record?.previous, chainedCommand: nil)
    }

    /// Backup first, then an atomic write. `after == nil` deletes the file (it didn't exist before install).
    public func applyStatusline(_ plan: StatuslinePlan, isInstall: Bool) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: stateDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let before = plan.before, plan.changes {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try before.write(to: stateDir.appending(path: "claude-code-statusline-\(stamp).bak"), options: .atomic)
        }
        if plan.changes {
            if let after = plan.after {
                try fm.createDirectory(at: plan.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try after.write(to: plan.url, options: .atomic)
            } else if fm.fileExists(atPath: plan.url.path) {
                try fm.removeItem(at: plan.url)
            }
        }
        let recordURL = statuslineRecordURL(plan.url)
        if isInstall {
            let old = loadStatuslineRecord(plan.url)
            let record = StatuslineRecord(original: old.map(\.original) ?? plan.before,
                                          writtenHash: plan.after.map(hash) ?? "",
                                          previous: old?.previous ?? plan.previous)
            try JSONEncoder().encode(record).write(to: recordURL, options: .atomic)
        } else {
            try? fm.removeItem(at: recordURL)
        }
    }

    func statuslineRecordURL(_ settings: URL) -> URL {
        // One record per settings file (normally just ~/.claude/settings.json).
        let tag = settings.standardizedFileURL.path == claudeSettingsURL.standardizedFileURL.path
            ? "claude-code" : "claude-code-" + String(hash(Data(settings.standardizedFileURL.path.utf8)).prefix(12))
        return stateDir.appending(path: "\(tag).statusline.json")
    }

    func loadStatuslineRecord(_ settings: URL) -> StatuslineRecord? {
        (try? Data(contentsOf: statuslineRecordURL(settings))).flatMap { try? JSONDecoder().decode(StatuslineRecord.self, from: $0) }
    }
}
