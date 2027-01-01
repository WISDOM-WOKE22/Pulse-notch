import Darwin
import Foundation
import PNProtocol

// pn run [--progress] <command…>  watch a command in the notch (F14); --progress reads % / counts
// pn shell-init zsh|bash         prints shell integration: commands ≥ 3 s show without `pn run`
// pn push <event> [options]    report status from any script or custom agent (F3.4)
// pn simulate <scenario>       drive scripted agent sessions into the running app (AGENTS.md §17)
//
// Like the hook, pn never lets PulseNotch get in the way: if the app isn't running, `pn run`
// just runs the command, and `pn push` exits 0 silently.

let args = Array(CommandLine.arguments.dropFirst())

/// `pid` is only sent for `pn run` (the Command Watcher). Simulated and pushed sessions send none:
/// otherwise the PID watcher would end them the moment this short-lived process exits.
func send(agent: String, event: String, raw: [String: Any], hold: Bool = false, timeout: Double = 0.15, pid: Int32? = nil) -> SocketClient? {
    guard let data = try? JSONSerialization.data(withJSONObject: raw),
          let line = try? PulseCoding.line(HookMessage(agent: agent, event: event, hold: hold, raw: String(decoding: data, as: UTF8.self),
                                                       env: HookEnv(pid: pid, cwd: FileManager.default.currentDirectoryPath))),
          let c = SocketClient(timeout: timeout), c.send(line) else { return nil }
    return c
}

func fail(_ s: String, _ code: Int32 = 64) -> Never {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    exit(code)
}

switch args.first {
case "--version":
    print("pn 0.1.0 (protocol v\(PulseProtocol.version))")
case "run":
    var rest = Array(args.dropFirst())
    let progress = rest.first == "--progress" || rest.first == "-p"
    if progress { rest.removeFirst() }
    guard !rest.isEmpty else { fail("usage: pn run [--progress] <command> [args…]") }
    exit(progress ? Run.runWithProgress(rest) : Run.run(rest))
case "shell-init":
    Shell.printInit(args.count > 1 ? args[1] : (ProcessInfo.processInfo.environment["SHELL"].map { ($0 as NSString).lastPathComponent } ?? "zsh"))
case "_shell":
    Shell.handle(Array(args.dropFirst()))
case "push":
    guard args.count > 1 else { fail("usage: pn push <start|step|step-done|done|failed|question|end|progress> [--session ID] [--title T] [--step S] [--message M] [--progress 0.5] [--agent NAME]") }
    var opts: [String: String] = [:]
    var i = 2
    while i < args.count {
        if args[i].hasPrefix("--"), i + 1 < args.count { opts[String(args[i].dropFirst(2))] = args[i + 1]; i += 2 } else { i += 1 }
    }
    var raw: [String: Any] = ["session": opts["session"] ?? "pn-\(getppid())"]
    for k in ["title", "step", "message", "detail", "id"] { if let v = opts[k] { raw[k] = v } }
    if let p = opts["progress"].flatMap(Double.init) { raw["progress"] = p }
    _ = send(agent: opts["agent"] ?? "script", event: args[1], raw: raw)
case "simulate":
    Simulate.run(args.count > 1 ? args[1] : "help")
default:
    print("""
    usage: pn run [--progress] <command>  watch a command in the notch (--progress: read % from its output)
           pn shell-init zsh|bash         shell integration: add `eval "$(pn shell-init zsh)"` to ~/.zshrc
           pn push <event> [options]      report status from a script (Sparkle tile)
           pn simulate <scenario>         scripted agent sessions; `pn simulate help` lists them
           pn --version
    """)
}

// MARK: - pn run

enum Run {
    /// Runs the command with the terminal's own stdin/stdout/stderr (no PTY, so no overhead and no
    /// change in behaviour), and tells PulseNotch when it starts and ends.
    static func run(_ command: [String]) -> Int32 {
        let id = "\(getpid())"
        let title = command.joined(separator: " ")
        let start = Date()
        _ = send(agent: "pn", event: "start", raw: ["session": id, "title": title, "detail": FileManager.default.currentDirectoryPath], pid: getpid())
        var pid: pid_t = 0
        let argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        let rc = posix_spawnp(&pid, command[0], nil, nil, argv, environ)
        guard rc == 0 else {
            _ = send(agent: "pn", event: "failed", raw: ["session": id, "title": title, "message": "command not found"])
            fail("pn: \(command[0]): \(String(cString: strerror(rc)))", 127)
        }
        // Ctrl-C reaches the child through the terminal's process group; pn just waits.
        signal(SIGINT, SIG_IGN)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        let code: Int32 = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        let elapsed = Date().timeIntervalSince(start)
        _ = send(agent: "pn", event: code == 0 ? "done" : "failed",
                 raw: ["session": id, "title": title, "message": code == 0 ? "" : "exit \(code)", "elapsed": elapsed])
        return code
    }
}

extension Run {
    /// `--progress`: stdout/stderr go through a PTY (so tools still draw their bars), are copied to
    /// the terminal unchanged, and progress found in them is sent ≤ 4×/s. stdin stays the terminal.
    static func runWithProgress(_ command: [String]) -> Int32 {
        let id = "\(getpid())"
        let title = command.joined(separator: " ")
        let start = Date()
        _ = send(agent: "pn", event: "start", raw: ["session": id, "title": title, "detail": FileManager.default.currentDirectoryPath], pid: getpid())
        let master = posix_openpt(O_RDWR | O_NOCTTY)
        guard master >= 0, grantpt(master) == 0, unlockpt(master) == 0, let name = ptsname(master) else { return run(command) }
        let slave = open(name, O_RDWR | O_NOCTTY)
        guard slave >= 0 else { close(master); return run(command) }
        var ws = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0 { _ = ioctl(slave, TIOCSWINSZ, &ws) }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, slave, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, slave, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, master)
        var pid: pid_t = 0
        let argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) }; posix_spawn_file_actions_destroy(&actions) }
        let rc = posix_spawnp(&pid, command[0], &actions, nil, argv, environ)
        close(slave)
        guard rc == 0 else {
            close(master)
            _ = send(agent: "pn", event: "failed", raw: ["session": id, "title": title, "message": "command not found"])
            fail("pn: \(command[0]): \(String(cString: strerror(rc)))", 127)
        }
        signal(SIGINT, SIG_IGN)
        var buffer = [UInt8](repeating: 0, count: 8192)
        var tail = ""
        var lastSent = Date.distantPast
        var lastValue: Double?
        while true {
            let n = read(master, &buffer, buffer.count)
            if n <= 0 { if n < 0 && errno == EINTR { continue }; break } // EIO once the child closes the PTY
            buffer.withUnsafeBytes { _ = write(STDOUT_FILENO, $0.baseAddress, n) }
            tail = String((tail + String(decoding: buffer[0..<n], as: UTF8.self)).suffix(4096))
            if Date().timeIntervalSince(lastSent) >= 0.25, let p = ProgressParser.progress(in: tail), p != lastValue {
                _ = send(agent: "pn", event: "progress", raw: ["session": id, "progress": p])
                lastSent = Date()
                lastValue = p
            }
        }
        close(master)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        let code: Int32 = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        _ = send(agent: "pn", event: code == 0 ? "done" : "failed",
                 raw: ["session": id, "title": title, "message": code == 0 ? "" : "exit \(code)", "elapsed": Date().timeIntervalSince(start)])
        return code
    }
}

// MARK: - Shell integration (F14)

enum Shell {
    /// Commands shorter than this never reach PulseNotch (the shell kills the pending report).
    static let threshold = 3

    static func printInit(_ shell: String) {
        switch shell {
        case "zsh":
            print("""
            # PulseNotch: commands running ≥ \(threshold) s show in the notch. Remove this line to turn it off.
            zmodload zsh/datetime 2>/dev/null
            _pn_preexec() {
              _pn_id="sh-$$-$RANDOM"; _pn_t=$EPOCHREALTIME; _pn_cmd="$1"
              ( sleep \(threshold) && command pn _shell start "$_pn_id" "$PWD" "$_pn_cmd" ) &>/dev/null &!
              _pn_bg=$!
            }
            _pn_precmd() {
              local rc=$?
              [[ -z $_pn_id ]] && return
              kill $_pn_bg &>/dev/null
              (( EPOCHREALTIME - _pn_t >= \(threshold) )) && ( command pn _shell end "$_pn_id" $rc $(( EPOCHREALTIME - _pn_t )) &>/dev/null &! )
              _pn_id=
            }
            autoload -Uz add-zsh-hook
            add-zsh-hook preexec _pn_preexec
            add-zsh-hook precmd _pn_precmd
            """)
        case "bash":
            print("""
            # PulseNotch: commands running ≥ \(threshold) s show in the notch. Remove this line to turn it off.
            _pn_preexec() {
              [[ -n $_pn_id || $BASH_COMMAND == _pn_precmd* || -n $COMP_LINE ]] && return
              _pn_id="sh-$$-$RANDOM"; _pn_t=$SECONDS
              ( sleep \(threshold) && command pn _shell start "$_pn_id" "$PWD" "$BASH_COMMAND" ) &>/dev/null &
              _pn_bg=$!; disown $_pn_bg 2>/dev/null
            }
            _pn_precmd() {
              local rc=$?
              [[ -z $_pn_id ]] && return
              kill $_pn_bg &>/dev/null
              (( SECONDS - _pn_t >= \(threshold) )) && ( command pn _shell end "$_pn_id" $rc $(( SECONDS - _pn_t )) &>/dev/null & )
              _pn_id=
            }
            trap '_pn_preexec' DEBUG
            PROMPT_COMMAND="_pn_precmd${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
            """)
        default:
            fail("pn shell-init: zsh or bash")
        }
    }

    /// `pn _shell start <id> <cwd> <command…>` / `pn _shell end <id> <exit> <seconds>`.
    static func handle(_ a: [String]) {
        guard a.count >= 3 else { exit(0) }
        switch a[0] {
        case "start":
            let command = a.dropFirst(3).joined(separator: " ")
            guard ProgressParser.shouldReport(command) else { exit(0) }
            _ = send(agent: "pn", event: "start", raw: ["session": a[1], "title": command, "detail": a[2], "source": "shell"])
        case "end":
            let code = Int(a[2]) ?? 0
            // Ctrl-C (130) is the user stopping it, not a failure worth a red peek.
            let ok = code == 0 || code == 130
            _ = send(agent: "pn", event: ok ? "done" : "failed",
                     raw: ["session": a[1], "message": ok ? "" : "exit \(code)", "elapsed": Double(a.count > 3 ? a[3] : "0") ?? 0, "source": "shell"])
        default: break
        }
        exit(0)
    }
}

// MARK: - pn simulate (AGENTS.md §17)

enum Simulate {
    static let scenarios: [String: String] = [
        "running": "one Claude Code session working through steps (40 s)",
        "permission": "a session asks for permission; Decide mode holds for your click, Observe shows Jump",
        "risky": "a destructive command asks for permission (red card, second Allow)",
        "answer-in-terminal": "permission is answered in the terminal: the notch clears by itself",
        "crash-mid-approval": "the agent dies while waiting: the request clears, nothing is allowed",
        "question": "a session asks a question",
        "three-agents": "Claude Code, Codex and Copilot in parallel; one needs you",
        "subagents": "a session delegates to two sub-agents",
        "plan": "a session with a 7-task plan",
        "failed": "a turn fails",
        "done": "three sessions finish within 3 s (one grouped peek)",
    ]

    static func run(_ name: String) {
        guard let s = scenarios[name] else {
            print("scenarios:")
            for (k, v) in scenarios.sorted(by: { $0.key < $1.key }) { print("  \(k.padding(toLength: 20, withPad: " ", startingAt: 0)) \(v)") }
            return
        }
        print("pn simulate \(name): \(s)")
        let sid = "sim-\(name)-\(Int(Date().timeIntervalSince1970) % 100000)"
        switch name {
        case "running":
            ev("claude-code", "SessionStart", sid, ["source": "startup"])
            ev("claude-code", "UserPromptSubmit", sid, [:])
            steps("claude-code", sid, [("Read", ["file_path": "/Users/dev/api/Sources/SessionStore.swift"]),
                                       ("Grep", ["pattern": "permissionQueue"]),
                                       ("Edit", ["file_path": "/Users/dev/api/Sources/SessionStore.swift"]),
                                       ("Bash", ["command": "swift test"])], pause: 8)
            ev("claude-code", "Stop", sid, ["last_assistant_message": "Added the queue ordering and its tests. All 112 tests pass."])
        case "permission", "risky":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            let cmd = name == "risky" ? "rm -rf build/ && git push --force origin main" : "npm install left-pad"
            tool("claude-code", "PreToolUse", sid, "Bash", ["command": cmd], id: "t1")
            let reply = permission("claude-code", sid, "Bash", ["command": cmd])
            print("decision: \(reply.decision.rawValue)\(reply.message.map { " — \($0)" } ?? "")")
            if reply.decision == .allow { tool("claude-code", "PostToolUse", sid, "Bash", ["command": cmd], id: "t1") }
            ev("claude-code", "Stop", sid, ["last_assistant_message": reply.decision == .deny ? "Understood, I won't run that. \(reply.message ?? "")" : "Done."])
        case "answer-in-terminal":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            tool("claude-code", "PreToolUse", sid, "Bash", ["command": "make release"], id: "t1")
            ev("claude-code", "PermissionRequest", sid, ["tool_name": "Bash", "tool_input": ["command": "make release"]])
            sleep(6)
            print("(answered in the terminal)")
            tool("claude-code", "PostToolUse", sid, "Bash", ["command": "make release"], id: "t1")
            sleep(3)
            ev("claude-code", "Stop", sid, ["last_assistant_message": "Release built."])
        case "crash-mid-approval":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            // Holds like a Decide-mode hook, then the "agent" dies: the connection closes.
            if let c = send(agent: "claude-code", event: "PermissionRequest",
                            raw: ["session_id": sid, "cwd": "/Users/dev/api", "tool_name": "Bash", "tool_input": ["command": "terraform apply"]], hold: true, timeout: 1) {
                sleep(5)
                print("(agent crashed)")
                _ = c
            }
            sleep(1)
            ev("claude-code", "SessionEnd", sid, ["reason": "other"])
        case "question":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            tool("claude-code", "PreToolUse", sid, "Read", ["file_path": "/Users/dev/api/package.json"], id: "r")
            tool("claude-code", "PostToolUse", sid, "Read", ["file_path": "/Users/dev/api/package.json"], id: "r")
            ev("claude-code", "Notification", sid, ["notification_type": "elicitation_dialog",
                                                    "message": "Which database should the migration target?\n1. staging\n2. production"])
        case "three-agents":
            let a = sid + "-a", b = sid + "-b", c = sid + "-c"
            ev("claude-code", "UserPromptSubmit", a, [:], cwd: "/Users/dev/api")
            ev("codex", "UserPromptSubmit", b, ["turn_id": "1"], cwd: "/Users/dev/web")
            ev("copilot", "userPromptSubmitted", c, [:], cwd: "/Users/dev/docs")
            tool("claude-code", "PreToolUse", a, "Bash", ["command": "cargo build"], id: "1", cwd: "/Users/dev/api")
            tool("codex", "PreToolUse", b, "apply_patch", ["command": "*** Begin Patch\n*** Update File: src/App.tsx\n"], id: "1", cwd: "/Users/dev/web")
            ev("copilot", "preToolUse", c, ["toolName": "edit", "toolArgs": "{\"path\":\"/Users/dev/docs/README.md\"}"], cwd: "/Users/dev/docs")
            sleep(4)
            ev("codex", "PermissionRequest", b, ["turn_id": "1", "tool_name": "Bash", "tool_input": ["command": "npm run deploy"]], cwd: "/Users/dev/web")
            sleep(20)
            ev("copilot", "agentStop", c, ["stopReason": "end_turn"], cwd: "/Users/dev/docs")
        case "subagents":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            ev("claude-code", "SubagentStart", sid, ["agent_id": "s1", "agent_type": "code-reviewer"])
            ev("claude-code", "SubagentStart", sid, ["agent_id": "s2", "agent_type": "test-runner"])
            tool("claude-code", "PreToolUse", sid, "Grep", ["pattern": "TODO", "agent_id": "s1", "agent_type": "code-reviewer"], id: "g", extra: ["agent_id": "s1", "agent_type": "code-reviewer"])
            tool("claude-code", "PreToolUse", sid, "Bash", ["command": "npm test"], id: "t", extra: ["agent_id": "s2", "agent_type": "test-runner"])
            sleep(10)
            ev("claude-code", "SubagentStop", sid, ["agent_id": "s1", "agent_type": "code-reviewer", "last_assistant_message": "2 issues"])
            sleep(6)
            ev("claude-code", "SubagentStop", sid, ["agent_id": "s2", "agent_type": "test-runner", "last_assistant_message": "green"])
            ev("claude-code", "Stop", sid, ["last_assistant_message": "Review done: 2 small issues fixed, tests green."])
        case "plan":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            let tasks = ["Read the auth flow", "Write failing test", "Fix token refresh", "Update docs", "Run tests", "Open PR", "Notify team"]
            for (i, t) in tasks.enumerated() { ev("claude-code", "TaskCreated", sid, ["task_id": "\(i)", "task_subject": t]) }
            for i in 0..<3 { ev("claude-code", "TaskCompleted", sid, ["task_id": "\(i)"]); sleep(1) }
            tool("claude-code", "PreToolUse", sid, "Edit", ["file_path": "/Users/dev/api/docs/auth.md"], id: "e")
        case "failed":
            ev("claude-code", "UserPromptSubmit", sid, [:])
            tool("claude-code", "PreToolUse", sid, "Bash", ["command": "npm test"], id: "t")
            sleep(3)
            ev("claude-code", "PostToolUseFailure", sid, ["tool_name": "Bash", "tool_input": ["command": "npm test"], "tool_use_id": "t", "error": "3 tests failed"])
            ev("claude-code", "StopFailure", sid, ["error": "API Error: overloaded (529)"])
        case "done":
            for (i, dir) in ["api", "web", "docs"].enumerated() {
                ev("claude-code", "UserPromptSubmit", "\(sid)-\(i)", [:], cwd: "/Users/dev/\(dir)")
            }
            sleep(2)
            for (i, dir) in ["api", "web", "docs"].enumerated() {
                ev("claude-code", "Stop", "\(sid)-\(i)", ["last_assistant_message": "Finished."], cwd: "/Users/dev/\(dir)")
                usleep(700_000)
            }
        default: break
        }
    }

    static func ev(_ agent: String, _ event: String, _ sid: String, _ fields: [String: Any], cwd: String = "/Users/dev/api") {
        var raw = fields
        raw[agent == "copilot" ? "sessionId" : "session_id"] = sid
        raw["cwd"] = cwd
        _ = send(agent: agent, event: event, raw: raw)
        usleep(120_000)
    }

    static func tool(_ agent: String, _ event: String, _ sid: String, _ name: String, _ input: [String: Any], id: String,
                     cwd: String = "/Users/dev/api", extra: [String: Any] = [:]) {
        var f: [String: Any] = ["tool_name": name, "tool_input": input, "tool_use_id": id]
        f.merge(extra) { $1 }
        ev(agent, event, sid, f, cwd: cwd)
    }

    static func steps(_ agent: String, _ sid: String, _ list: [(String, [String: Any])], pause: UInt32) {
        for (i, (name, input)) in list.enumerated() {
            tool(agent, "PreToolUse", sid, name, input, id: "s\(i)")
            sleep(pause)
            tool(agent, "PostToolUse", sid, name, input, id: "s\(i)")
        }
    }

    /// Sends a permission request the way the hook does: held only in Decide mode, so only a
    /// click in the notch can answer it.
    static func permission(_ agent: String, _ sid: String, _ tool: String, _ input: [String: Any]) -> DecisionReply {
        let modes = AgentModes.load()
        let hold = modes.mode(for: agent) == .decide
        guard let c = send(agent: agent, event: "PermissionRequest",
                           raw: ["session_id": sid, "cwd": "/Users/dev/api", "tool_name": tool, "tool_input": input], hold: hold, timeout: 1) else {
            print("PulseNotch isn't running")
            return .noDecision
        }
        guard hold else {
            print("Observe mode: answer would happen in the terminal; waiting 8 s")
            sleep(8)
            return .noDecision
        }
        print("waiting for your decision in the notch (up to \(Int(modes.decisionTimeout)) s)…")
        return c.readLine(timeout: modes.decisionTimeout).map(DecisionReply.parse) ?? .noDecision
    }
}
