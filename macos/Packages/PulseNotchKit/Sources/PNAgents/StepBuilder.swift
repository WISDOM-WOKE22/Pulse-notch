import Foundation

/// AGENTS.md §6.1: human titles for steps, with secrets masked and home paths shortened.
public enum StepBuilder {
    public static func step(tool: String, input: [String: Any], id: String, cwd: String?, at: Date) -> Step {
        let (kind, title, detail) = describe(tool: tool, input: input, cwd: cwd)
        return Step(id: id, tool: kind, title: SecretMasker.mask(title), detail: detail.map(SecretMasker.mask), startedAt: at)
    }

    public static func describe(tool: String, input: [String: Any], cwd: String?) -> (ToolKind, String, String?) {
        let t = tool.lowercased()
        func str(_ keys: String...) -> String? {
            for k in keys { if let s = input[k] as? String, !s.isEmpty { return s } }
            return nil
        }
        let path = str("file_path", "path", "filePath", "notebook_path", "target_file")
        if t.hasPrefix("mcp__") {
            let parts = tool.split(separator: "_", omittingEmptySubsequences: true)
            let server = parts.count > 1 ? String(parts[1]) : "mcp"
            let name = parts.count > 2 ? parts[2...].joined(separator: "_") : tool
            return (.mcp, "\(server) · \(name)", compactJSON(input, limit: 200))
        }
        switch t {
        case "edit", "multiedit", "str_replace", "apply_patch", "notebookedit", "edit_file", "replace":
            if t == "apply_patch", path == nil, let cmd = str("command", "input") {
                return (.edit, "Edit \(patchFile(cmd) ?? "files")", nil)
            }
            return (.edit, "Edit \(fileName(path))", path.map { display($0, cwd: cwd) })
        case "write", "create", "write_file", "create_file":
            return (.write, "Create \(fileName(path))", path.map { display($0, cwd: cwd) })
        case "read", "view", "read_file", "readfile", "cat":
            return (.read, "Read \(fileName(path))", path.map { display($0, cwd: cwd) })
        case "bash", "shell", "run_shell_command", "terminal", "exec", "local_shell", "powershell", "run_terminal_cmd":
            let cmd = str("command", "cmd") ?? ""
            return (.bash, commandTitle(cmd), cmd.isEmpty ? nil : cmd)
        case "grep", "glob", "search", "find", "ls", "codebase_search", "grep_search", "file_search", "list_dir":
            let pattern = str("pattern", "query", "glob", "path") ?? ""
            return (.search, pattern.isEmpty ? "Search" : "Search \"\(String(pattern.prefix(40)))\"", str("path"))
        case "webfetch", "web_fetch", "fetch":
            let url = str("url") ?? ""
            return (.web, "Fetch \(URL(string: url)?.host() ?? "page")", url)
        case "websearch", "web_search", "google_web_search":
            return (.web, "Search the web", str("query"))
        case "task", "agent", "subagent":
            let desc = str("description", "prompt") ?? "sub-agent"
            return (.subagent, "Delegate: \(String(desc.prefix(48)))", str("subagent_type"))
        case "todowrite", "taskcreate", "taskupdate", "tasklist", "taskget", "update_plan":
            return (.task, "Update tasks", nil)
        default:
            return (.other(tool), "Use \(tool)", compactJSON(input, limit: 200))
        }
    }

    /// `npm test` → "Run tests", `git push` → "Push", else "Run <first 48 chars>".
    /// A verb is used only for a single command (optionally after `cd dir &&`): a chained command
    /// such as `rm -rf build && git push` keeps its raw text, so a friendly verb never hides a step.
    public static func commandTitle(_ command: String) -> String {
        let c = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = c.split(separator: "\n").first.map(String.init) ?? c
        let verbs: [(String, String)] = [
            ("git commit", "Commit"), ("git push", "Push"), ("git pull", "Pull"), ("git checkout", "Switch branch"),
            ("git status", "Check git status"), ("git diff", "Review changes"), ("npm test", "Run tests"),
            ("npm run test", "Run tests"), ("pnpm test", "Run tests"), ("yarn test", "Run tests"), ("pytest", "Run tests"),
            ("cargo test", "Run tests"), ("swift test", "Run tests"), ("go test", "Run tests"), ("make test", "Run tests"),
            ("npm install", "Install packages"), ("pnpm install", "Install packages"), ("yarn install", "Install packages"),
            ("pip install", "Install packages"), ("cargo build", "Build"), ("swift build", "Build"), ("npm run build", "Build"),
            ("make build", "Build"), ("xcodebuild", "Build"),
        ]
        var single = c
        while single.hasPrefix("cd "), let r = single.range(of: "&&") {
            single = single[r.upperBound...].trimmingCharacters(in: .whitespaces)
        }
        let chained = ["&&", "||", ";", "|", "\n", "`", "$("].contains { single.contains($0) }
        if !chained { for (prefix, verb) in verbs where single.hasPrefix(prefix) { return verb } }
        if first.isEmpty { return "Run command" }
        return "Run \(first.count > 48 ? String(first.prefix(48)) + "…" : first)"
    }

    static func fileName(_ path: String?) -> String {
        guard let path, !path.isEmpty else { return "file" }
        return (path as NSString).lastPathComponent
    }

    static func patchFile(_ patch: String) -> String? {
        for line in patch.split(separator: "\n") {
            for marker in ["*** Update File: ", "*** Add File: ", "*** Delete File: "] where line.hasPrefix(marker) {
                return (String(line.dropFirst(marker.count)) as NSString).lastPathComponent
            }
        }
        return nil
    }

    /// Relative to cwd when inside it, else `~/…` under home.
    public static func display(_ path: String, cwd: String?) -> String {
        if let cwd, path.hasPrefix(cwd + "/") { return String(path.dropFirst(cwd.count + 1)) }
        return HomePath.shorten(path)
    }

    static func compactJSON(_ obj: [String: Any], limit: Int) -> String? {
        guard !obj.isEmpty, let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return nil }
        let s = String(decoding: d, as: UTF8.self)
        return s.count > limit ? String(s.prefix(limit)) + "…" : s
    }
}

public enum HomePath {
    public static func shorten(_ s: String) -> String {
        let home = NSHomeDirectory()
        return s.replacingOccurrences(of: home, with: "~")
    }
}

/// AGENTS.md §6.1 secret masking, applied before anything reaches the UI or VoiceOver.
public enum SecretMasker {
    nonisolated(unsafe) private static let patterns: [NSRegularExpression] = [
        #"sk-[A-Za-z0-9_\-]{8,}"#, #"sk-ant-[A-Za-z0-9_\-]{8,}"#, #"ghp_[A-Za-z0-9]{16,}"#, #"gho_[A-Za-z0-9]{16,}"#,
        #"github_pat_[A-Za-z0-9_]{16,}"#, #"AKIA[0-9A-Z]{16}"#, #"xox[bpar]-[A-Za-z0-9\-]{8,}"#,
        #"-----BEGIN [A-Z ]*KEY-----[\s\S]*?(-----END [A-Z ]*KEY-----|$)"#,
        #"(?i)(password|passwd|pwd)\s*[=:]\s*\S+"#,
        #"(?i)\b[A-Z0-9_]*(TOKEN|SECRET|KEY|PASSWORD)[A-Z0-9_]*\s*=\s*("[^"]*"|'[^']*'|\S+)"#,
        #"(?i)(authorization:\s*bearer\s+)\S+"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    public static func mask(_ s: String) -> String {
        var out = s
        for re in patterns {
            let range = NSRange(out.startIndex..., in: out)
            let matches = re.matches(in: out, range: range).reversed()
            for m in matches {
                guard let r = Range(m.range, in: out) else { continue }
                let text = String(out[r])
                // Keep the variable name / prefix so the line stays readable.
                if let eq = text.firstIndex(where: { $0 == "=" || $0 == ":" }), !text.hasPrefix("-----") {
                    out.replaceSubrange(r, with: String(text[...eq]) + "••••")
                } else {
                    out.replaceSubrange(r, with: String(text.prefix(4)) + "••••")
                }
            }
        }
        return out
    }
}
