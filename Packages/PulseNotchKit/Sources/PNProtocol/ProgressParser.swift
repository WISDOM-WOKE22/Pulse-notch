import Foundation

/// F14: reads progress from command output (`pn run --progress`). Conservative on purpose: only
/// shapes that are almost always progress, so a date like 12/31 or "100% done" in a log line
/// elsewhere doesn't move a bar backwards.
public enum ProgressParser {
    /// Strips ANSI escape sequences (colours, cursor moves).
    public static func stripANSI(_ s: String) -> String {
        s.replacingOccurrences(of: #"\u{1B}\[[0-9;?]*[ -/]*[@-~]|\u{1B}\][^\u{07}]*\u{07}|\u{1B}[@-Z\\-_]"#, with: "", options: .regularExpression)
    }

    /// Progress 0…1 from the newest line or carriage-return segment, or nil.
    public static func progress(in chunk: String) -> Double? {
        let clean = stripANSI(chunk)
        let segments = clean.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        for segment in segments.reversed() {
            if let p = fromSegment(segment) { return p }
        }
        return nil
    }

    static func fromSegment(_ s: String) -> Double? {
        // 1. Percentages: "42%", "42.5 %", "[ 42%]" — the last one on the line.
        if let p = lastMatch(#"(?<![\d.])(\d{1,3}(?:\.\d+)?)\s?%"#, in: s).flatMap({ Double($0[0]) }), p <= 100 {
            return p / 100
        }
        // 2. Counts in brackets: "[3/10]", "(120/240)", "[ 3 / 10 ]".
        if let m = lastMatch(#"[\[(]\s*(\d+)\s*/\s*(\d+)\s*[\])]"#, in: s), let p = ratio(m) { return p }
        // 3. Counts with a unit: "120/240 crates", "3/10 tests", "Building 12/40".
        if let m = lastMatch(#"(\d+)\s*/\s*(\d+)\s+(?:files?|tests?|crates?|packages?|modules?|steps?|tasks?|targets?|items?|chunks?)\b"#, in: s), let p = ratio(m) { return p }
        if let m = lastMatch(#"(?:Building|Compiling|Downloading|Installing|Linking|Testing)\b[^\d]{0,24}(\d+)\s*/\s*(\d+)"#, in: s), let p = ratio(m) { return p }
        return nil
    }

    private static func ratio(_ m: [String]) -> Double? {
        guard m.count >= 2, let a = Double(m[0]), let b = Double(m[1]), b >= 2, a <= b else { return nil }
        return a / b
    }

    /// Capture groups of the last match.
    private static func lastMatch(_ pattern: String, in s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = s as NSString
        guard let m = re.matches(in: s, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        return (1..<m.numberOfRanges).compactMap { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    /// Interactive programs the shell integration never reports (editors, pagers, remote shells, agents).
    public static let interactive: Set<String> = [
        "vim", "nvim", "vi", "nano", "emacs", "micro", "hx", "less", "more", "man", "top", "htop", "btop", "watch",
        "ssh", "mosh", "tmux", "screen", "fzf", "lazygit", "tig", "python", "python3", "node", "irb", "psql", "mysql",
        "sqlite3", "claude", "codex", "gemini", "cursor-agent", "copilot", "opencode", "amp", "aider", "pn", "sudo",
    ]

    /// Pure: should the shell integration report this command line?
    public static func shouldReport(_ commandLine: String) -> Bool {
        var words = commandLine.split(separator: " ").map(String.init)
        while let w = words.first, w.contains("=") && !w.hasPrefix("=") { words.removeFirst() } // FOO=1 cmd
        guard let first = words.first else { return false }
        let name = (first as NSString).lastPathComponent
        return !interactive.contains(name)
    }
}
