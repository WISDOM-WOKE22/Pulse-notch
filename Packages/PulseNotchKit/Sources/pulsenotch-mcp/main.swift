import Darwin
import Foundation
import PNProtocol

// pulsenotch-mcp: a stdio MCP server (JSON-RPC 2.0, one message per line) that lets any MCP client
// show its work in the notch (F15). It forwards to the PulseNotch socket as the "custom" adapter.
//
// Tools: pulsenotch_status, pulsenotch_step, pulsenotch_ask. None of them can approve anything —
// there is no approval path through MCP, by design (AGENTS.md §15).

if CommandLine.arguments.dropFirst().first == "--version" {
    print("pulsenotch-mcp 0.1.0 (protocol v\(PulseProtocol.version))")
    exit(0)
}

let session = "mcp-\(getppid())-\(Int(Date().timeIntervalSince1970))"
nonisolated(unsafe) var clientName = "mcp"
setvbuf(stdout, nil, _IOLBF, 0)

func write(_ obj: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return }
    FileHandle.standardOutput.write(d + Data("\n".utf8))
}

@MainActor func forward(_ event: String, _ fields: [String: Any]) -> Bool {
    var raw = fields
    raw["session"] = session
    guard let data = try? JSONSerialization.data(withJSONObject: raw),
          let line = try? PulseCoding.line(HookMessage(agent: clientName, event: event, hold: false, raw: String(decoding: data, as: UTF8.self),
                                                       env: HookEnv(cwd: FileManager.default.currentDirectoryPath))),
          let c = SocketClient(timeout: 0.2) else { return false }
    return c.send(line)
}

let tools: [[String: Any]] = [
    ["name": "pulsenotch_status",
     "description": "Show this session's state in the PulseNotch island on the user's Mac: started, working, done, failed or ended. Use done/failed at the end of a task so the user gets a peek.",
     "inputSchema": ["type": "object", "required": ["state"], "properties": [
        "state": ["type": "string", "enum": ["started", "working", "done", "failed", "ended"]],
        "title": ["type": "string", "description": "Short session title, e.g. the project name"],
        "message": ["type": "string", "description": "One line for the user (final summary or error)"],
     ]]],
    ["name": "pulsenotch_step",
     "description": "Show the step you are working on as the live activity line (e.g. 'Run tests'). Call with done=true when it finishes.",
     "inputSchema": ["type": "object", "required": ["title"], "properties": [
        "title": ["type": "string"], "detail": ["type": "string"],
        "id": ["type": "string", "description": "Same id for the start and the end of one step"],
        "done": ["type": "boolean"], "failed": ["type": "boolean"],
     ]]],
    ["name": "pulsenotch_ask",
     "description": "Tell the user, through the notch, that you are waiting for their answer in this client. This only notifies; the answer still comes through the client.",
     "inputSchema": ["type": "object", "required": ["question"], "properties": ["question": ["type": "string"]]]],
]

@MainActor func call(_ name: String, _ a: [String: Any]) -> (String, Bool) {
    let ok: Bool
    switch name {
    case "pulsenotch_status":
        let map = ["started": "start", "working": "turn", "done": "done", "failed": "failed", "ended": "end"]
        guard let s = a["state"] as? String, let ev = map[s] else { return ("Unknown state", true) }
        var f: [String: Any] = [:]
        if let t = a["title"] { f["title"] = t }
        if let m = a["message"] { f["message"] = m }
        ok = forward(ev, f)
    case "pulsenotch_step":
        guard let t = a["title"] as? String else { return ("title is required", true) }
        let ev = (a["failed"] as? Bool == true) ? "step-failed" : (a["done"] as? Bool == true) ? "step-done" : "step"
        var f: [String: Any] = ["step": t, "id": a["id"] as? String ?? t]
        if let d = a["detail"] { f["detail"] = d }
        ok = forward(ev, f)
    case "pulsenotch_ask":
        guard let q = a["question"] as? String else { return ("question is required", true) }
        ok = forward("question", ["message": q])
    default:
        return ("Unknown tool \(name)", true)
    }
    // Never fail the client's work because PulseNotch isn't running.
    return (ok ? "Shown in the notch." : "PulseNotch isn't running; nothing shown.", false)
}

while let line = readLine(strippingNewline: true) {
    guard let msg = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
          let method = msg["method"] as? String else { continue }
    let id = msg["id"]
    let params = msg["params"] as? [String: Any] ?? [:]
    func reply(_ result: [String: Any]) { if let id { write(["jsonrpc": "2.0", "id": id, "result": result]) } }
    switch method {
    case "initialize":
        if let info = params["clientInfo"] as? [String: Any], let n = info["name"] as? String, !n.isEmpty {
            // The client's name becomes the agent label; known vendors are not impersonated.
            let reserved = ["claude-code", "codex", "copilot", "cursor", "gemini", "opencode", "amp", "pn"]
            let clean = n.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
            clientName = reserved.contains(clean) || clean.isEmpty ? "mcp-\(clean)" : clean
        }
        reply(["protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
               "capabilities": ["tools": [:]],
               "serverInfo": ["name": "pulsenotch", "version": "0.1.0"]])
    case "tools/list":
        reply(["tools": tools])
    case "tools/call":
        let (text, isError) = call(params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:])
        reply(["content": [["type": "text", "text": text]], "isError": isError])
    case "ping":
        reply([:])
    default:
        if id != nil { write(["jsonrpc": "2.0", "id": id!, "error": ["code": -32601, "message": "Method not found"]]) }
    }
}
