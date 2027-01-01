import Foundation
import PNProtocol

/// AGENTS.md §2.4: `(raw agent event) → [NormalizedEvent]`, one per agent. Pure, so fixtures replay in tests.
public enum Adapters {
    public static func normalize(_ msg: HookMessage) -> [NormalizedEvent] {
        let json = (try? JSONSerialization.jsonObject(with: Data(msg.raw.utf8))) as? [String: Any] ?? [:]
        let p = Payload(json: json, msg: msg)
        switch AgentKind(wire: msg.agent) {
        case .claudeCode: return ClaudeAdapter.map(p)
        case .codex: return CodexAdapter.map(p)
        case .copilot: return CopilotAdapter.map(p)
        case .cursor: return CursorAdapter.map(p)
        case .gemini: return GeminiAdapter.map(p)
        default: return CustomAdapter.map(p)
        }
    }
}

/// Field access shared by every adapter (snake_case and camelCase).
struct Payload {
    let json: [String: Any]
    let msg: HookMessage

    var agent: AgentKind { AgentKind(wire: msg.agent) }
    var event: String { msg.event }

    func string(_ keys: String...) -> String? {
        for k in keys { if let s = json[k] as? String, !s.isEmpty { return s } }
        return nil
    }

    func object(_ keys: String...) -> [String: Any] {
        for k in keys {
            if let o = json[k] as? [String: Any] { return o }
            if let s = json[k] as? String, let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] { return o }
        }
        return [:]
    }

    var cwd: String? { string("cwd") ?? msg.env.cwd }
    var sessionID: String {
        string("session_id", "sessionId", "conversation_id", "conversationId", "session")
            ?? msg.env.pid.map { "pid-\($0)" } ?? "default"
    }

    func event(_ kind: EventKind) -> NormalizedEvent {
        var env = msg.env
        if let c = string("cwd") { env.cwd = c } // the agent's project, not the hook's working directory
        var e = NormalizedEvent(sessionKey: "\(msg.agent):\(sessionID)", agent: agent, kind: kind, at: msg.ts, env: env)
        e.turnId = string("turn_id", "prompt_id", "generation_id", "turnId")
        e.model = string("model")
        if let id = string("agent_id", "agentId") { e.subagentID = id; e.subagentType = string("agent_type", "agentType", "agentName") }
        return e
    }

    func step(_ kind: EventKind, tool: String?, input: [String: Any], id: String?) -> NormalizedEvent {
        var e = event(kind)
        let toolName = tool ?? "tool"
        let stepID = id ?? "\(e.turnId ?? "")|\(toolName)|\(StepBuilder.compactJSON(input, limit: 400) ?? "")"
        e.step = StepBuilder.step(tool: toolName, input: input, id: stepID, cwd: cwd, at: msg.ts)
        e.dedupeID = "\(event)|\(stepID)"
        return e
    }

    func permission(tool: String?, input: [String: Any], canDecide: Bool) -> NormalizedEvent {
        var e = event(.permissionRequested)
        let toolName = tool ?? "tool"
        let (_, title, detail) = StepBuilder.describe(tool: toolName, input: input, cwd: cwd)
        e.permission = PermissionAsk(id: PermissionAsk.newID(), sessionKey: e.sessionKey, toolName: toolName,
                                     title: SecretMasker.mask(title), detail: detail.map(SecretMasker.mask),
                                     risk: RiskClassifier.classify(tool: toolName, input: input, cwd: cwd),
                                     canDecide: canDecide, via: e.subagentType, at: msg.ts)
        return e
    }

    func withMessage(_ kind: EventKind, _ keys: String...) -> NormalizedEvent {
        var e = event(kind)
        for k in keys { if let s = json[k] as? String, !s.isEmpty { e.message = SecretMasker.mask(String(s.prefix(2000))); break } }
        return e
    }
}

// MARK: - Claude Code (AGENTS.md §4.2; Claude Code hooks reference)

enum ClaudeAdapter {
    static func map(_ p: Payload) -> [NormalizedEvent] {
        let tool = p.string("tool_name")
        let input = p.object("tool_input")
        switch p.event {
        case "SessionStart":
            var e = p.event(.sessionStarted); e.title = p.string("session_title"); return [e]
        case "UserPromptSubmit":
            var e = p.event(.turnStarted); e.title = p.string("session_title"); return [e]
        case "PreToolUse":
            if let tasks = TaskTools.events(p, tool: tool, input: input) { return tasks }
            if TaskTools.isTaskTool(tool) { return [] }
            return [p.step(.stepStarted, tool: tool, input: input, id: p.string("tool_use_id"))]
        case "PostToolUse":
            if TaskTools.isTaskTool(tool) { return [] }
            return [p.step(.stepEnded, tool: tool, input: input, id: p.string("tool_use_id"))]
        case "PostToolUseFailure":
            if TaskTools.isTaskTool(tool) { return [] }
            var e = p.step(.stepFailed, tool: tool, input: input, id: p.string("tool_use_id"))
            e.message = p.string("error").map { SecretMasker.mask(String($0.prefix(500))) }
            return [e]
        case "PermissionRequest":
            return [p.permission(tool: tool, input: input, canDecide: p.msg.hold)]
        case "Notification":
            switch p.string("notification_type") ?? "" {
            case "permission_prompt":
                // Observe-only signal; the store merges it with a PermissionRequest for the same session.
                var e = p.permission(tool: nil, input: [:], canDecide: false)
                e.permission?.title = p.string("message") ?? "Needs your permission"
                e.message = p.string("message")
                return [e]
            case "idle_prompt": return [p.withMessage(.waitingForUser, "message")]
            case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
                return [p.withMessage(.questionAsked, "message")]
            default: return []
            }
        case "TaskCreated":
            var e = p.event(.taskCreated)
            e.task = AgentTask(id: p.string("task_id") ?? UUID().uuidString, subject: p.string("task_subject") ?? "Task", done: false)
            return [e]
        case "TaskCompleted":
            var e = p.event(.taskCompleted)
            e.task = AgentTask(id: p.string("task_id") ?? "", subject: p.string("task_subject") ?? "", done: true)
            return [e]
        case "SubagentStart": return [p.event(.subagentStarted)]
        case "SubagentStop": return [p.withMessage(.subagentEnded, "last_assistant_message")]
        case "Stop": return [p.withMessage(.turnEnded, "last_assistant_message")]
        case "StopFailure": return [p.withMessage(.turnFailed, "error", "message")]
        case "Interrupt": return [p.event(.interrupted)]
        case "PreCompact": return [p.event(.compacting)]
        case "SessionEnd": return [p.event(.sessionEnded)]
        case "Statusline": return Usage.claudeStatusline(p)
        default: return []
        }
    }
}

/// Claude task tools seen in PreToolUse (AGENTS.md §6.3; ⚠︎ shapes vary by version).
enum TaskTools {
    static func isTaskTool(_ tool: String?) -> Bool {
        ["TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "update_plan"].contains(tool ?? "")
    }

    static func events(_ p: Payload, tool: String?, input: [String: Any]) -> [NormalizedEvent]? {
        switch tool {
        case "TodoWrite":
            guard let todos = input["todos"] as? [[String: Any]] else { return nil }
            return todos.enumerated().map { i, todo in
                var e = p.event((todo["status"] as? String) == "completed" ? .taskCompleted : .taskCreated)
                let subject = (todo["content"] as? String) ?? (todo["activeForm"] as? String) ?? "Task \(i + 1)"
                e.task = AgentTask(id: (todo["id"] as? String) ?? "todo-\(i)", subject: subject, done: (todo["status"] as? String) == "completed")
                return e
            }
        case "TaskUpdate":
            guard let id = (input["taskId"] as? String) ?? (input["task_id"] as? String), (input["status"] as? String) == "completed" else { return nil }
            var e = p.event(.taskCompleted)
            e.task = AgentTask(id: id, subject: "", done: true)
            return [e]
        case "update_plan": // Codex plan tool
            guard let plan = input["plan"] as? [[String: Any]] else { return nil }
            return plan.enumerated().map { i, item in
                let done = (item["status"] as? String) == "completed"
                var e = p.event(done ? .taskCompleted : .taskCreated)
                e.task = AgentTask(id: "plan-\(i)", subject: (item["step"] as? String) ?? "Step \(i + 1)", done: done)
                return e
            }
        default: return nil
        }
    }
}

// MARK: - Codex (Codex hooks docs: same event names, session_id + turn_id; no Notification)

enum CodexAdapter {
    static func map(_ p: Payload) -> [NormalizedEvent] {
        let tool = p.string("tool_name")
        let input = p.object("tool_input")
        switch p.event {
        case "SessionStart": return [p.event(.sessionStarted)]
        case "UserPromptSubmit": return [p.event(.turnStarted)]
        case "PreToolUse":
            if let tasks = TaskTools.events(p, tool: tool, input: input) { return tasks }
            return [p.step(.stepStarted, tool: tool, input: input, id: p.string("tool_use_id"))]
        case "PostToolUse": return [p.step(.stepEnded, tool: tool, input: input, id: p.string("tool_use_id"))]
        case "PermissionRequest": return [p.permission(tool: tool, input: input, canDecide: p.msg.hold)]
        case "SubagentStart": return [p.event(.subagentStarted)]
        case "SubagentStop": return [p.withMessage(.subagentEnded, "last_assistant_message")]
        case "Stop": return [p.withMessage(.turnEnded, "last_assistant_message")]
        case "Interrupt": return [p.event(.interrupted)]
        case "PreCompact": return [p.event(.compacting)]
        case "SessionEnd": return [p.event(.sessionEnded)]
        default: return []
        }
    }
}

// MARK: - Copilot CLI (camelCase events; PascalCase VS Code form too)

enum CopilotAdapter {
    static func map(_ p: Payload) -> [NormalizedEvent] {
        let tool = p.string("toolName", "tool_name")
        let input = p.object("toolArgs", "tool_input")
        switch p.event {
        case "sessionStart", "SessionStart": return [p.event(.sessionStarted)]
        case "userPromptSubmitted", "UserPromptSubmit": return [p.event(.turnStarted)]
        case "preToolUse", "PreToolUse": return [p.step(.stepStarted, tool: tool, input: input, id: p.string("toolCallId", "tool_use_id"))]
        case "postToolUse", "PostToolUse": return [p.step(.stepEnded, tool: tool, input: input, id: p.string("toolCallId", "tool_use_id"))]
        case "postToolUseFailure", "PostToolUseFailure":
            var e = p.step(.stepFailed, tool: tool, input: input, id: p.string("toolCallId", "tool_use_id"))
            e.message = p.string("error")
            return [e]
        case "permissionRequest", "PermissionRequest": return [p.permission(tool: tool, input: input, canDecide: p.msg.hold)]
        case "notification", "Notification":
            switch p.string("notification_type") ?? "" {
            case "agent_idle": return [p.withMessage(.waitingForUser, "message")]
            case "elicitation_dialog": return [p.withMessage(.questionAsked, "message")]
            case "permission_prompt":
                var e = p.permission(tool: nil, input: [:], canDecide: false)
                e.permission?.title = p.string("message") ?? "Needs your permission"
                return [e]
            default: return []
            }
        case "agentStop", "Stop": return [p.withMessage(.turnEnded, "response", "last_assistant_message")]
        case "errorOccurred", "ErrorOccurred":
            if (p.json["recoverable"] as? Bool) == true { return [] }
            var e = p.event(.turnFailed)
            e.message = (p.object("error")["message"] as? String).map { SecretMasker.mask(String($0.prefix(500))) }
            return [e]
        case "subagentStart": return [p.event(.subagentStarted)]
        case "subagentStop", "SubagentStop": return [p.withMessage(.subagentEnded, "response")]
        case "preCompact", "PreCompact": return [p.event(.compacting)]
        case "sessionEnd", "SessionEnd": return [p.event(.sessionEnded)]
        default: return []
        }
    }
}

// MARK: - Cursor (⚠︎ docs unconfirmed, AGENTS.md §20 Q2): status only, never decides

enum CursorAdapter {
    static func map(_ p: Payload) -> [NormalizedEvent] {
        var input = p.object("tool_input")
        if let cmd = p.string("command") { input["command"] = cmd }
        if let path = p.string("file_path") { input["file_path"] = path }
        let tool = p.string("tool_name") ?? (p.string("command") != nil ? "Shell" : p.event == "afterFileEdit" ? "Edit" : p.event == "beforeReadFile" ? "Read" : nil)
        switch p.event {
        case "sessionStart": return [p.event(.sessionStarted)]
        case "beforeSubmitPrompt": return [p.event(.turnStarted)]
        case "preToolUse", "beforeShellExecution", "beforeMCPExecution", "beforeReadFile":
            return [p.step(.stepStarted, tool: tool, input: input, id: p.string("tool_use_id", "generation_id").map { "\($0)|\(tool ?? "")" })]
        case "postToolUse", "afterShellExecution", "afterFileEdit", "afterMCPExecution":
            return [p.step(.stepEnded, tool: tool, input: input, id: p.string("tool_use_id", "generation_id").map { "\($0)|\(tool ?? "")" })]
        case "postToolUseFailure": return [p.step(.stepFailed, tool: tool, input: input, id: p.string("tool_use_id"))]
        case "stop":
            switch p.string("status") ?? "completed" {
            case "error": return [p.withMessage(.turnFailed, "error")]
            case "aborted": return [p.event(.interrupted)]
            default: return [p.event(.turnEnded)]
            }
        case "subagentStart": return [p.event(.subagentStarted)]
        case "subagentStop": return [p.event(.subagentEnded)]
        case "preCompact": return [p.event(.compacting)]
        case "sessionEnd": return [p.event(.sessionEnded)]
        default: return []
        }
    }
}

// MARK: - Gemini CLI (tier 2; observe only)

enum GeminiAdapter {
    static func map(_ p: Payload) -> [NormalizedEvent] {
        let tool = p.string("tool_name")
        let input = p.object("tool_input")
        switch p.event {
        case "SessionStart": return [p.event(.sessionStarted)]
        case "BeforeAgent": return [p.event(.turnStarted)]
        case "BeforeTool": return [p.step(.stepStarted, tool: tool, input: input, id: nil)]
        case "AfterTool": return [p.step(.stepEnded, tool: tool, input: input, id: nil)]
        case "Notification":
            if p.string("notification_type") == "ToolPermission" {
                var e = p.permission(tool: tool, input: input, canDecide: false)
                if tool == nil { e.permission?.title = p.string("message") ?? "Needs your permission" }
                return [e]
            }
            return [p.withMessage(.waitingForUser, "message")]
        case "AfterAgent": return [p.withMessage(.turnEnded, "prompt_response")]
        case "PreCompress": return [p.event(.compacting)]
        case "SessionEnd": return [p.event(.sessionEnded)]
        default: return []
        }
    }
}

// MARK: - Custom agents, scripts, `pn`, MCP (F3.4): a small explicit vocabulary

/// Events: `start`, `turn`, `step`, `step-done`, `step-failed`, `question`, `waiting`, `done`, `failed`,
/// `end`, `usage`. Fields: `session`, `title`, `step` (title), `detail`, `id`, `message`, `steps`
/// (array of `{title, state}`), `icon` (SF Symbol). No event can approve anything (PRD §8.5).
enum CustomAdapter {
    static func map(_ p: Payload) -> [NormalizedEvent] {
        func titled(_ kind: EventKind) -> NormalizedEvent {
            var e = p.event(kind)
            e.title = p.string("title")
            e.message = p.string("message").map { SecretMasker.mask(String($0.prefix(2000))) }
            return e
        }
        func customStep(_ kind: EventKind) -> NormalizedEvent {
            var e = titled(kind)
            let title = p.string("step") ?? p.string("title") ?? "Working"
            let id = p.string("id") ?? title
            e.step = Step(id: id, tool: .other("custom"), title: SecretMasker.mask(title),
                          detail: p.string("detail").map(SecretMasker.mask), startedAt: p.msg.ts)
            e.dedupeID = "\(p.event)|\(id)|\(p.msg.ts.timeIntervalSince1970)"
            return e
        }
        var out: [NormalizedEvent] = []
        switch p.event {
        case "start": out = [titled(.sessionStarted), titled(.turnStarted)]
        case "turn": out = [titled(.turnStarted)]
        case "step": out = [customStep(.stepStarted)]
        case "step-done": out = [customStep(.stepEnded)]
        case "step-failed": out = [customStep(.stepFailed)]
        case "question": out = [titled(.questionAsked)]
        case "waiting": out = [titled(.waitingForUser)]
        case "done": out = [titled(.turnEnded)]
        case "failed": out = [titled(.turnFailed)]
        case "end": out = [titled(.sessionEnded)]
        case "usage": out = Usage.custom(p)
        default: return []
        }
        if let steps = p.json["steps"] as? [[String: Any]] {
            for (i, s) in steps.enumerated() {
                var e = p.event((s["state"] as? String) == "done" ? .taskCompleted : .taskCreated)
                e.task = AgentTask(id: "step-\(i)", subject: (s["title"] as? String) ?? "Step \(i + 1)", done: (s["state"] as? String) == "done")
                out.append(e)
            }
        }
        return out
    }
}

// MARK: - Usage (F13)

enum Usage {
    /// Claude Code statusline JSON (AGENTS.md §12). Every field is optional: limits appear only for
    /// Pro/Max plans after the first response.
    static func claudeStatusline(_ p: Payload) -> [NormalizedEvent] {
        var e = p.event(.usageUpdated)
        let limits = p.object("rate_limits", "rateLimits")
        let five = (limits["five_hour"] ?? limits["fiveHour"]) as? [String: Any]
        let week = (limits["seven_day"] ?? limits["sevenDay"]) as? [String: Any]
        let context = p.object("context_window", "contextWindow")
        var contextUsed = UsageParsing.number(context["used_percentage"] ?? context["usedPercentage"])
        if contextUsed == nil, let left = UsageParsing.number(context["remaining_percentage"] ?? context["remainingPercentage"]) {
            contextUsed = max(0, 100 - left)
        }
        func used(_ o: [String: Any]?) -> Double? { UsageParsing.number(o?["used_percentage"] ?? o?["usedPercentage"]) }
        func resets(_ o: [String: Any]?) -> Date? { UsageParsing.date(o?["resets_at"] ?? o?["resetsAt"]) }
        e.usage = UsageSample(fiveHourUsed: used(five), fiveHourResetsAt: resets(five),
                              weekUsed: used(week), weekResetsAt: resets(week),
                              contextUsed: contextUsed,
                              costUSD: UsageParsing.number(p.object("cost")["total_cost_usd"] ?? p.object("cost")["totalCostUsd"]))
        // `model` is an object here ({id, display_name}); `cwd` may only be in `workspace`.
        let model = p.object("model")
        if let name = (model["display_name"] as? String) ?? (model["id"] as? String) { e.model = name }
        if e.env.cwd == nil || p.string("cwd") == nil, let dir = p.object("workspace")["current_dir"] as? String { e.env.cwd = dir }
        return [e]
    }

    static func custom(_ p: Payload) -> [NormalizedEvent] {
        var e = p.event(.usageUpdated)
        let u = p.object("usage")
        e.usage = UsageSample(fiveHourUsed: u["used_percentage"] as? Double, contextUsed: u["context_percentage"] as? Double,
                              costUSD: u["cost_usd"] as? Double)
        return [e]
    }
}
