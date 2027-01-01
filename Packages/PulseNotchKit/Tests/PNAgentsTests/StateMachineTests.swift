import Foundation
import Testing
@testable import PNAgents
import PNCore
import PNProtocol
import PNTestSupport

@MainActor
struct Driver {
    let clock = TestClock()
    let store: SessionStore
    var gone: [ResolutionSource] { box.gone }
    final class Box { var gone: [ResolutionSource] = [] }
    let box = Box()
    let key = "claude-code:s1"

    init() {
        store = SessionStore(clock: clock)
        let b = box
        store.onPermissionGone = { _, src in b.gone.append(src) }
    }

    var state: SessionState? { store.sessions[key]?.state }
    var session: AgentSession { store.sessions[key]! }

    func send(_ event: String, _ fields: [String: Any] = [:], hold: Bool = false, pid: Int32? = nil) {
        clock.advance(1)
        var obj = fields
        obj["session_id"] = "s1"
        obj["cwd"] = "/Users/dev/api"
        let raw = String(decoding: try! JSONSerialization.data(withJSONObject: obj), as: UTF8.self)
        store.apply(Adapters.normalize(HookMessage(agent: "claude-code", event: event, hold: hold, raw: raw,
                                                   env: HookEnv(pid: pid, cwd: "/Users/dev/api"), ts: clock.now)))
    }

    func tool(_ e: String, _ name: String, _ input: [String: Any], id: String) {
        send(e, ["tool_name": name, "tool_input": input, "tool_use_id": id])
    }
}

@MainActor
@Suite("Session state machine (AGENTS.md §5.3)")
struct StateMachineTests {
    @Test("starting → running → done → idle → running")
    func happyPath() {
        let d = Driver()
        d.send("SessionStart", ["source": "startup"])
        #expect(d.state == .starting)
        d.send("UserPromptSubmit")
        #expect(d.state == .running)
        d.tool("PreToolUse", "Bash", ["command": "npm test"], id: "a")
        #expect(d.session.currentStep?.title == "Run tests")
        d.tool("PostToolUse", "Bash", ["command": "npm test"], id: "a")
        d.send("Stop", ["last_assistant_message": "All green"])
        #expect(d.state == .done)
        #expect(d.session.lastMessage == "All green")
        d.clock.advance(SessionStore.idleAfter)
        d.store.tick()
        #expect(d.state == .idle)
        d.send("UserPromptSubmit")
        #expect(d.state == .running)
    }

    @Test("running → needsPermission → (notch answer) → running; needsPermission wins over needsAnswer")
    func permission() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.tool("PreToolUse", "Bash", ["command": "rm -rf build"], id: "a")
        d.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "rm -rf build"]])
        #expect(d.state == .needsPermission)
        #expect(d.session.pending.first?.risk.isDestructive == true)
        #expect(d.session.steps.last?.state == .waiting)
        d.send("Notification", ["notification_type": "elicitation_dialog", "message": "Which env?"])
        #expect(d.state == .needsPermission, "permission wins")
        d.store.resolve(permissionID: d.session.pending[0].id, source: .notch)
        #expect(d.state == .needsAnswer, "the question is still open")
        #expect(d.session.steps.last?.state == .running)
    }

    @Test("Permission answered in the terminal resolves on the step's end")
    func terminalAnswer() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.tool("PreToolUse", "Bash", ["command": "make"], id: "a")
        d.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "make"]])
        d.tool("PostToolUse", "Bash", ["command": "make"], id: "a")
        #expect(d.state == .running)
        #expect(d.session.pending.isEmpty)
        #expect(d.gone == [.terminal])
        #expect(d.session.steps.last?.state == .done)
    }

    @Test("permission_prompt notification merges with a real PermissionRequest")
    func merge() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "ls"]])
        d.send("Notification", ["notification_type": "permission_prompt", "message": "Claude needs your permission to use Bash"])
        #expect(d.session.pending.count == 1)
        #expect(d.session.pending[0].toolName == "Bash")
        let e = Driver()
        e.send("UserPromptSubmit")
        e.send("Notification", ["notification_type": "permission_prompt", "message": "Claude needs your permission"])
        #expect(e.state == .needsPermission, "observe-only signal still shows")
        e.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "ls"]])
        #expect(e.session.pending.map(\.toolName) == ["Bash"], "placeholder replaced")
    }

    @Test("Question → needsAnswer → next prompt → running")
    func question() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.send("Notification", ["notification_type": "elicitation_dialog", "message": "Pick one: 1. A 2. B"])
        #expect(d.state == .needsAnswer)
        d.send("UserPromptSubmit")
        #expect(d.state == .running)
        #expect(d.session.question == nil)
    }

    @Test("idle_prompt after a normal Stop keeps done (no re-alert)")
    func idleAfterStop() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.send("Stop")
        d.send("Notification", ["notification_type": "idle_prompt", "message": "Claude is waiting for your input"])
        #expect(d.state == .done)
    }

    @Test("A failed step alone doesn't fail the session; StopFailure does; interrupt too")
    func failures() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.tool("PreToolUse", "Bash", ["command": "npm test"], id: "a")
        d.send("PostToolUseFailure", ["tool_name": "Bash", "tool_input": ["command": "npm test"], "tool_use_id": "a", "error": "exit 1"])
        #expect(d.state == .running)
        #expect(d.session.steps.last?.state == .failed)
        d.send("StopFailure", ["error": "rate limited"])
        #expect(d.state == .failed)
        #expect(d.session.lastMessage == "rate limited")
        d.send("UserPromptSubmit")
        d.send("Interrupt")
        #expect(d.state == .failed)
    }

    @Test("Ending a turn or session drops pending permissions as no-decision")
    func dropOnEnd() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.send("PermissionRequest", ["tool_name": "Write", "tool_input": ["file_path": "/etc/hosts"]])
        #expect(d.session.pending.first?.risk == .privileged("Writes system config"))
        d.send("Stop")
        #expect(d.gone == [.terminal])
        d.send("UserPromptSubmit")
        d.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "ls"]])
        d.send("SessionEnd", ["reason": "other"])
        #expect(d.state == .ended)
        #expect(d.gone == [.terminal, .ended])
    }

    @Test("Stale after 30 min without a PID; any event restores the previous state")
    func stale() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.clock.advance(SessionStore.staleAfter)
        d.store.tick()
        #expect(d.state == .stale)
        d.tool("PreToolUse", "Read", ["file_path": "/Users/dev/api/a.swift"], id: "r")
        #expect(d.state == .running)
    }

    @Test("Duplicates (two hook configs) are dropped; out-of-order end creates a done step")
    func dedupeAndOrder() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.tool("PostToolUse", "Edit", ["file_path": "/Users/dev/api/x.swift"], id: "e")
        #expect(d.session.steps.first?.state == .done)
        d.tool("PreToolUse", "Edit", ["file_path": "/Users/dev/api/x.swift"], id: "e")
        #expect(d.session.steps.count == 1)
        #expect(d.session.steps.first?.state == .done, "late start ignored")
        d.tool("PreToolUse", "Bash", ["command": "ls"], id: "b")
        d.tool("PreToolUse", "Bash", ["command": "ls"], id: "b")
        #expect(d.session.steps.count == 2)
    }

    @Test("≥3 reads within 2 s collapse into one row and finish when all reads finish")
    func readCollapse() {
        let d = Driver()
        d.send("UserPromptSubmit")
        for (i, f) in ["a", "b", "c", "d"].enumerated() {
            d.clock.advance(-0.6) // keep them within 2 s (send adds 1 s)
            d.tool("PreToolUse", "Read", ["file_path": "/Users/dev/api/\(f).swift"], id: "r\(i)")
        }
        #expect(d.session.steps.map(\.title) == ["Read 4 files"])
        #expect(d.session.steps[0].state == .running)
        for i in 0..<4 { d.tool("PostToolUse", "Read", ["file_path": "x"], id: "r\(i)") }
        #expect(d.session.steps[0].state == .done)
        #expect(d.session.steps.count == 1)
    }

    @Test("Sub-agents become child rows; their permission shows on the parent with a caption")
    func subagents() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.send("SubagentStart", ["agent_id": "ag1", "agent_type": "code-reviewer"])
        d.send("PreToolUse", ["agent_id": "ag1", "agent_type": "code-reviewer", "tool_name": "Grep", "tool_input": ["pattern": "TODO"], "tool_use_id": "g"])
        let kids = d.store.children(of: d.key)
        #expect(kids.count == 1)
        #expect(kids.first?.title == "code-reviewer")
        #expect(kids.first?.steps.first?.title == "Search \"TODO\"")
        d.send("PermissionRequest", ["agent_id": "ag1", "agent_type": "code-reviewer", "tool_name": "Bash", "tool_input": ["command": "ls"]])
        #expect(d.state == .needsPermission)
        #expect(d.session.pending.first?.via == "code-reviewer")
        d.send("SubagentStop", ["agent_id": "ag1", "agent_type": "code-reviewer", "last_assistant_message": "LGTM"])
        #expect(d.store.children(of: d.key).first?.state == .done)
    }

    @Test("Tasks: TaskCreated / TaskCompleted and TodoWrite build the checklist")
    func tasks() {
        let d = Driver()
        d.send("UserPromptSubmit")
        d.send("TaskCreated", ["task_id": "1", "task_subject": "Write tests"])
        d.send("TaskCreated", ["task_id": "2", "task_subject": "Fix bug"])
        d.send("TaskCompleted", ["task_id": "1"])
        #expect(d.session.tasks.map(\.subject) == ["Write tests", "Fix bug"])
        #expect(d.session.tasksDone == 1)
        d.tool("PreToolUse", "TodoWrite", ["todos": [["content": "Ship", "status": "completed", "id": "t9"]]], id: "tw")
        #expect(d.session.tasks.count == 3)
        #expect(d.session.steps.isEmpty, "task tools are not steps")
    }

    @Test("Groups: needs you (permission first, oldest first) · running · completed")
    func groups() {
        let store = SessionStore(clock: TestClock())
        func send(_ id: String, _ event: String, _ f: [String: Any] = [:], at: Double) {
            var o = f; o["session_id"] = id; o["cwd"] = "/p/\(id)"
            let raw = String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self)
            store.apply(Adapters.normalize(HookMessage(agent: "claude-code", event: event, raw: raw, env: HookEnv(cwd: "/p/\(id)"),
                                                       ts: Date(timeIntervalSinceReferenceDate: at))))
        }
        send("q", "UserPromptSubmit", at: 1); send("q", "Notification", ["notification_type": "agent_needs_input", "message": "?"], at: 2)
        send("p2", "UserPromptSubmit", at: 1); send("p2", "PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "x"]], at: 5)
        send("p1", "UserPromptSubmit", at: 1); send("p1", "PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "y"]], at: 3)
        send("r", "UserPromptSubmit", at: 1)
        send("d", "UserPromptSubmit", at: 1); send("d", "Stop", at: 4)
        #expect(store.needsYou.map(\.title) == ["p1", "p2", "q"])
        #expect(store.running.map(\.title) == ["r"])
        #expect(store.completed.map(\.title) == ["d"])
        #expect(store.permissionQueue.count == 2)
    }

    @Test("Same project twice gets a suffix")
    func suffix() {
        let store = SessionStore(clock: TestClock())
        for id in ["a", "b"] {
            let raw = #"{"session_id":"\#(id)","cwd":"/Users/dev/api"}"#
            store.apply(Adapters.normalize(HookMessage(agent: "claude-code", event: "UserPromptSubmit", raw: raw, env: HookEnv(cwd: "/Users/dev/api"))))
        }
        #expect(Set(store.topLevel.map(\.displayTitle)) == ["api", "api · 2"])
    }
}
