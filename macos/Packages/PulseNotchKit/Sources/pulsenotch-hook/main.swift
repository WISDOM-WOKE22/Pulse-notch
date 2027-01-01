import Darwin
import Foundation
import PNProtocol

// pulsenotch-hook <agent> <event>        (AGENTS.md §2.1)
//
// Promises that never change:
//  • fire-and-forget: never prints, exits 0 within 200 ms whether or not PulseNotch answered;
//  • hold (approval events, Decide mode only): prints the agent's decision JSON only for an explicit
//    allow/deny from the app; timeout, crash, missing app or a garbled reply print nothing;
//  • socket missing (PulseNotch not running): exit 0 immediately.

let args = Array(CommandLine.arguments.dropFirst())
let version = "pulsenotch-hook 0.1.0 (protocol v\(PulseProtocol.version))"

if args.first == "--version" { print(version); exit(0) }
if args.first == "doctor" { Doctor.run(agent: args.count > 1 ? args[1] : nil); exit(0) }
if args.first == "statusline" { Statusline.run(arguments: Array(args.dropFirst())) }
guard args.count >= 2 else { exit(0) }

let agent = args[0]
let event = args[1]
let modes = AgentModes.load()
let hold = DecisionEncoder.isApprovalEvent(agent: agent, event: event)
    && modes.mode(for: agent) == .decide && AgentModes.decideCapable.contains(agent)

// Watchdog: whatever happens below, the agent gets its answer (none) in time.
let budget = hold ? modes.decisionTimeout + 1 : 0.2
DispatchQueue.global().asyncAfter(deadline: .now() + budget) { exit(0) }

guard FileManager.default.fileExists(atPath: PulseProtocol.socketPath) else { exit(0) }

let raw = Payload.read(arguments: Array(args.dropFirst(2)))
let env = Enrichment.collect(payload: raw)
let message = HookMessage(agent: agent, event: event, hold: hold, raw: Payload.capped(raw), env: env)
guard let line = try? PulseCoding.line(message),
      let client = SocketClient(timeout: hold ? 1 : 0.15), client.send(line) else { exit(0) }

if hold {
    let reply = client.readLine(timeout: modes.decisionTimeout).map(DecisionReply.parse) ?? .noDecision
    let out = DecisionEncoder.encode(reply, agent: agent, event: event)
    if let s = out.stdout { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
    exit(out.exitCode)
}
exit(0)

// MARK: - Payload

enum Payload {
    /// stdin, or (Codex `notify`) a JSON last argument.
    static func read(arguments: [String]) -> String {
        if let last = arguments.last, last.hasPrefix("{") { return last }
        guard isatty(STDIN_FILENO) == 0 else { return "{}" }
        let data = FileHandle.standardInput.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self)
    }

    /// Keeps the payload valid JSON under the 64 KB cap: drops tool output first, then shortens long strings.
    static func capped(_ raw: String) -> String {
        guard raw.utf8.count > PulseProtocol.maxRawBytes else { return raw }
        guard var obj = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] else { return "{}" }
        for key in ["tool_response", "toolResult", "tool_result", "last_assistant_message", "response"] where obj[key] != nil {
            obj[key] = "[omitted: too large]"
        }
        func shorten(_ v: Any) -> Any {
            switch v {
            case let s as String: return s.count > 4000 ? String(s.prefix(4000)) + "…" : s
            case let d as [String: Any]: return d.mapValues(shorten)
            case let a as [Any]: return a.prefix(50).map(shorten)
            default: return v
            }
        }
        obj = obj.mapValues(shorten)
        guard let data = try? JSONSerialization.data(withJSONObject: obj), data.count <= PulseProtocol.maxRawBytes else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - Enrichment (pid chain, TTY, terminal env, git branch)

enum Enrichment {
    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "env", "pulsenotch-hook", "timeout", "nohup"]

    static func collect(payload: String) -> HookEnv {
        let e = ProcessInfo.processInfo.environment
        let json = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any]
        let cwd = (json?["cwd"] as? String) ?? FileManager.default.currentDirectoryPath
        let agentPID = agentProcess()
        return HookEnv(pid: agentPID, ppid: agentPID.flatMap { proc($0)?.ppid },
                       tty: agentPID.flatMap(tty(of:)),
                       term: e["TERM_PROGRAM"], termSession: e["ITERM_SESSION_ID"] ?? e["TERM_SESSION_ID"],
                       tmux: e["TMUX"], tmuxPane: e["TMUX_PANE"], vscodePID: e["VSCODE_PID"].flatMap { Int32($0) },
                       bundleID: e["__CFBundleIdentifier"], cwd: cwd, branch: GitBranch.read(from: cwd))
    }

    /// The first ancestor that isn't a shell wrapper: the agent process (for the PID watcher and Jump).
    static func agentProcess() -> Int32? {
        var pid = getppid()
        for _ in 0..<8 {
            guard let p = proc(pid) else { return nil }
            if !shells.contains(p.name) { return pid }
            if p.ppid <= 1 { return nil }
            pid = p.ppid
        }
        return nil
    }

    static func proc(_ pid: Int32) -> (name: String, ppid: Int32, tdev: dev_t)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return (name, info.kp_eproc.e_ppid, info.kp_eproc.e_tdev)
    }

    static func tty(of pid: Int32) -> String? {
        guard let p = proc(pid), p.tdev != UInt32.max, p.tdev != 0, let name = devname(p.tdev, S_IFCHR) else { return nil }
        return "/dev/" + String(cString: name)
    }
}

/// Reads `.git/HEAD` directly (no `git` process), so it stays far under the 20 ms budget.
enum GitBranch {
    static func read(from cwd: String) -> String? {
        var dir = URL(fileURLWithPath: cwd)
        let fm = FileManager.default
        for _ in 0..<20 {
            let git = dir.appending(path: ".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: git.path, isDirectory: &isDir) {
                var gitDir = git
                if !isDir.boolValue, let text = try? String(contentsOf: git, encoding: .utf8),
                   let path = text.split(separator: " ").last?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    gitDir = URL(fileURLWithPath: path, relativeTo: dir)
                }
                guard let head = try? String(contentsOf: gitDir.appending(path: "HEAD"), encoding: .utf8) else { return nil }
                let h = head.trimmingCharacters(in: .whitespacesAndNewlines)
                if h.hasPrefix("ref: refs/heads/") { return String(h.dropFirst("ref: refs/heads/".count)) }
                return String(h.prefix(7)) // detached HEAD
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { return nil }
            dir = parent
        }
        return nil
    }
}

// MARK: - doctor

enum Doctor {
    static func run(agent: String?) {
        print(version)
        let path = PulseProtocol.socketPath
        let exists = FileManager.default.fileExists(atPath: path)
        print("socket      \(path): \(exists ? "present" : "missing — is PulseNotch running?")")
        let modes = AgentModes.load()
        print("timeout     decision \(Int(modes.decisionTimeout)) s (approval hooks are installed with \(Int(AgentModes.maxDecisionTimeout) + 15) s, enough for any setting)")
        guard exists else { return }
        let a = agent ?? "doctor"
        let msg = HookMessage(agent: a, event: "Doctor", hold: true, raw: "{}", env: Enrichment.collect(payload: "{}"))
        let start = Date()
        guard let line = try? PulseCoding.line(msg), let c = SocketClient(timeout: 1), c.send(line),
              let reply = c.readLine(timeout: 2) else {
            print("round trip  FAILED (app did not answer)")
            return
        }
        let r = DecisionReply.parse(reply)
        print("round trip  ok in \(Int(Date().timeIntervalSince(start) * 1000)) ms\(r.message.map { " — \($0)" } ?? "")")
        if let agent { print("mode        \(agent): \(modes.mode(for: agent).rawValue)") }
    }
}

// MARK: - statusline relay (AGENTS.md §12)

/// `pulsenotch-hook statusline [--chain '<previous command>']`
///
/// Claude Code runs this as its `statusLine` command with the statusline JSON on stdin. It forwards
/// the JSON fire-and-forget (≤ 200 ms, as agent `claude-code`, event `Statusline`), then runs the
/// user's previous statusline command with the same stdin and passes its stdout through untouched,
/// so the terminal status line is unchanged. Without a chain it prints nothing. It never adds output.
/// The chain can also come from `PULSENOTCH_STATUSLINE_CHAIN`.
enum Statusline {
    static func run(arguments: [String]) -> Never {
        signal(SIGPIPE, SIG_IGN) // a chained command that ignores stdin must not kill us
        let chain = chainCommand(arguments)
        let input = isatty(STDIN_FILENO) == 0 ? FileHandle.standardInput.readDataToEndOfFile() : Data()
        let start = Date()

        let forwarded = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            forward(input)
            forwarded.signal()
        }

        var status: Int32 = 0
        if let chain { status = runChain(chain, input: input) }
        // Give the forward the rest of its 200 ms budget, never more.
        _ = forwarded.wait(timeout: .now() + max(0, 0.2 - Date().timeIntervalSince(start)))
        exit(status)
    }

    static func chainCommand(_ arguments: [String]) -> String? {
        var i = 0
        while i < arguments.count {
            let a = arguments[i]
            if a == "--chain", i + 1 < arguments.count { return nonEmpty(arguments[i + 1]) }
            if a.hasPrefix("--chain=") { return nonEmpty(String(a.dropFirst("--chain=".count))) }
            i += 1
        }
        return nonEmpty(ProcessInfo.processInfo.environment["PULSENOTCH_STATUSLINE_CHAIN"])
    }

    static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    static func forward(_ input: Data) {
        guard FileManager.default.fileExists(atPath: PulseProtocol.socketPath) else { return }
        let raw = Payload.capped(String(decoding: input, as: UTF8.self))
        let message = HookMessage(agent: "claude-code", event: "Statusline", hold: false, raw: raw,
                                  env: Enrichment.collect(payload: raw))
        guard let line = try? PulseCoding.line(message), let client = SocketClient(timeout: 0.15) else { return }
        client.send(line)
    }

    /// `/bin/sh -c <chain>` with our stdin bytes; stdout and stderr are the chain's own (inherited).
    static func runChain(_ chain: String, input: Data) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", chain]
        let stdin = Pipe()
        p.standardInput = stdin
        p.standardOutput = FileHandle.standardOutput
        p.standardError = FileHandle.standardError
        do { try p.run() } catch { return 0 }
        let writer = stdin.fileHandleForWriting
        Thread.detachNewThread {
            try? writer.write(contentsOf: input)
            try? writer.close()
        }
        p.waitUntilExit()
        return p.terminationReason == .exit ? p.terminationStatus : 1
    }
}
