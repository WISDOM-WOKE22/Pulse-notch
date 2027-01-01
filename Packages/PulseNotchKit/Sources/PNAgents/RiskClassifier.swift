import Foundation

/// AGENTS.md §8.4. Informs, never blocks.
public enum RiskClassifier {
    public static func classify(tool: String, input: [String: Any], cwd: String?) -> Risk {
        let t = tool.lowercased()
        if let cmd = (input["command"] as? String) ?? (input["cmd"] as? String), ["bash", "shell", "run_shell_command", "exec", "local_shell", "powershell", "run_terminal_cmd"].contains(t) || input["command"] != nil {
            return command(cmd, cwd: cwd)
        }
        if let path = (input["file_path"] as? String) ?? (input["path"] as? String),
           ["edit", "write", "multiedit", "create", "write_file", "edit_file", "notebookedit", "apply_patch"].contains(t) {
            return writePath(path, cwd: cwd)
        }
        return .none
    }

    public static func command(_ raw: String, cwd: String?) -> Risk {
        let c = " " + raw.replacingOccurrences(of: "\n", with: " ") + " "
        func has(_ p: String) -> Bool { c.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        if has(#"\brm\s+(-[a-z]*r[a-z]*f|-[a-z]*f[a-z]*r)\b"#) || has(#"\brm\s+-rf\b"#) { return .destructive("Deletes files recursively") }
        if has(#"\brm\s+-[a-z]*r"#) && (has(#"\s/(\s|$)"#) || has(#"\s~"#) || has(#"\.\./"#)) { return .destructive("Deletes files outside the project") }
        if has(#"git\s+push\s+.*(--force|-f\b)"#) { return .destructive("Force-pushes and can overwrite history") }
        if has(#"git\s+reset\s+--hard"#) { return .destructive("Discards uncommitted changes") }
        if has(#"git\s+clean\s+-[a-z]*f"#) { return .destructive("Deletes untracked files") }
        if has(#"\b(drop\s+table|truncate\s+table|drop\s+database)\b"#) { return .destructive("Drops database data") }
        if has(#"\bmkfs\b"#) || has(#"\bdd\s+.*of="#) { return .destructive("Writes a raw disk") }
        if has(#"chmod\s+-R\s+777"#) { return .destructive("Makes files world-writable") }
        if has(#"kubectl\s+delete"#) { return .destructive("Deletes Kubernetes resources") }
        if has(#"terraform\s+destroy"#) { return .destructive("Destroys infrastructure") }
        if has(#"(^|\s|;|&&|\|)sudo\s"#) { return .privileged("Runs as administrator") }
        if has(#"(curl|wget)[^|]*\|\s*(sudo\s+)?(sh|bash|zsh)\b"#) { return .privileged("Runs a downloaded script") }
        if has(#"(^|\s|;)eval\s"#) { return .privileged("Evaluates generated code") }
        if has(#"(>|>>|tee\s+)\s*(~/\.ssh|~/\.aws|~/\.zshrc|~/\.bashrc|~/\.profile|/etc/)"#) { return .privileged("Writes sensitive config") }
        if has(#"curl\s+.*(-d|--data[a-z-]*)\s+@"#) || has(#"\bscp\s"#) || has(#"\bnc\s+.*<"#) { return .exfiltration("Sends a file over the network") }
        return .none
    }

    public static func writePath(_ path: String, cwd: String?) -> Risk {
        let home = NSHomeDirectory()
        let expanded = path.hasPrefix("~") ? home + path.dropFirst() : path
        for sensitive in ["/.ssh/", "/.aws/", "/.zshrc", "/.bashrc", "/.profile"] where expanded.hasPrefix(home) && expanded.contains(sensitive) {
            return .privileged("Writes sensitive config")
        }
        if expanded.hasPrefix("/etc/") { return .privileged("Writes system config") }
        if let cwd, expanded.hasPrefix("/"), !expanded.hasPrefix(cwd + "/"), expanded != cwd {
            return .outsideProject("Writes outside the project")
        }
        return .none
    }
}
