import Foundation

/// Spots a real `git push` in a Bash step's command (AGENTS.md §11.2), e.g. `git push`,
/// `git push origin main`, `cd api && git push -u origin HEAD`, `git -C api push`.
/// Dry runs (`--dry-run`, `-n`), `--help` and `git push` text inside other commands (`echo "git push"`) don't count.
public enum GitPushDetector {
    public struct Push: Hashable, Sendable {
        /// Directory from a `cd x &&` prefix or `git -C x`, as written (may be relative to the session's cwd).
        public var directory: String?
        public var remote: String?
        /// Explicit branch from the refspec (`main`, `HEAD:main` → `main`); nil means "current branch".
        public var branch: String?
    }

    public static func isPush(command: String) -> Bool { parse(command: command) != nil }

    public static func parse(command: String) -> Push? {
        var dir: String?
        for segment in segments(command) {
            var words = tokenize(segment)
            // Leading env assignments (GIT_SSH_COMMAND=… git push).
            while let w = words.first, w.contains("="), !w.hasPrefix("-"), w.first?.isLetter == true || w.first == "_" { words.removeFirst() }
            guard let head = words.first else { continue }
            if head == "cd" || head == "pushd" {
                dir = words.dropFirst().first(where: { !$0.hasPrefix("-") })
                continue
            }
            if let p = push(in: words, dir: dir) { return p }
        }
        return nil
    }

    static func push(in words: [String], dir: String?) -> Push? {
        var w = words[...]
        // command / exec / time / sudo wrappers.
        while let f = w.first, ["command", "exec", "time", "nohup", "sudo", "env"].contains(f) { w = w.dropFirst() }
        guard w.first == "git" || w.first?.hasSuffix("/git") == true else { return nil }
        w = w.dropFirst()
        var directory = dir
        // git global options before the subcommand.
        while let f = w.first, f.hasPrefix("-") {
            w = w.dropFirst()
            if f == "-C", let d = w.first { directory = d; w = w.dropFirst() }
            else if f == "-c" || f == "--git-dir" || f == "--work-tree" || f == "--namespace" { w = w.dropFirst() }
        }
        guard w.first == "push" else { return nil }
        let rest = Array(w.dropFirst())
        if rest.contains(where: { $0 == "--dry-run" || $0 == "-n" || $0 == "--help" || $0 == "-h" }) { return nil }
        // Short flags combined with n (e.g. -nv) are dry runs too.
        if rest.contains(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.count > 2 && $0.contains("n") }) { return nil }
        let positional = positionalArgs(rest)
        var push = Push(directory: directory, remote: positional.first, branch: nil)
        if positional.count >= 2 {
            let spec = positional[1].hasPrefix("+") ? String(positional[1].dropFirst()) : positional[1]
            let dst = spec.split(separator: ":", omittingEmptySubsequences: false).last.map(String.init) ?? spec
            let name = dst.hasPrefix("refs/heads/") ? String(dst.dropFirst("refs/heads/".count)) : dst
            push.branch = name.isEmpty || name == "HEAD" ? nil : name
        }
        return push
    }

    /// Positional arguments, skipping options and the values of options that take one.
    static func positionalArgs(_ args: [String]) -> [String] {
        let withValue: Set<String> = ["-o", "--push-option", "--repo", "--receive-pack", "--exec"]
        var out: [String] = []
        var skip = false
        for a in args {
            if skip { skip = false; continue }
            if withValue.contains(a) { skip = true; continue }
            if a.hasPrefix("-") { continue }
            out.append(a)
        }
        return out
    }

    /// Splits on `&&`, `||`, `;`, `|` and newlines outside quotes.
    static func segments(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        var chars = Array(s)[...]
        while let c = chars.first {
            chars = chars.dropFirst()
            if let q = quote {
                cur.append(c)
                if c == q { quote = nil }
                continue
            }
            switch c {
            case "'", "\"": quote = c; cur.append(c)
            case ";", "\n", "|", "&":
                if (c == "|" || c == "&"), chars.first == c { chars = chars.dropFirst() }
                out.append(cur); cur = ""
            case "(", ")": cur.append(" ")
            default: cur.append(c)
            }
        }
        out.append(cur)
        return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Whitespace split that respects simple quotes and strips them.
    static func tokenize(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        var has = false
        for c in s {
            if let q = quote {
                if c == q { quote = nil } else { cur.append(c) }
                continue
            }
            if c == "'" || c == "\"" { quote = c; has = true; continue }
            if c == " " || c == "\t" {
                if has || !cur.isEmpty { out.append(cur) }
                cur = ""; has = false
                continue
            }
            cur.append(c)
        }
        if has || !cur.isEmpty { out.append(cur) }
        return out
    }
}
