import AppKit
import PNCore

/// Keyboard Mode keys for the Agents module (F11, F27): ⌘↩ Allow, ⌘⌫ Deny, ↑/↓ queue, ⌃1–9 focus.
@MainActor
public enum AgentKeys {
    public static func handle(_ e: NSEvent, service: AgentsService, ui: AgentsUIState, now: Date = Date()) -> Bool {
        let queue = service.store.permissionQueue
        let cmd = e.modifierFlags.contains(.command)
        let ctrl = e.modifierFlags.contains(.control)
        let index = min(ui.queueIndex, max(0, queue.count - 1))
        switch e.keyCode {
        case 126 where !queue.isEmpty: ui.queueIndex = max(0, index - 1); return true // ↑
        case 125 where !queue.isEmpty: ui.queueIndex = min(queue.count - 1, index + 1); return true // ↓
        case 36 where cmd, 76 where cmd: // ⌘↩
            guard let ask = queue[safe: index], ask.canDecide, now.timeIntervalSince(ui.cardShownAt) >= 0.4 else { return true }
            if ask.risk.isDestructive, ui.confirmingID != ask.id { ui.confirmingID = ask.id; return true }
            ui.confirmingID = nil
            service.hub.broker.decide(ask.id, allow: true)
            return true
        case 51 where cmd: // ⌘⌫
            guard let ask = queue[safe: index], ask.canDecide, now.timeIntervalSince(ui.cardShownAt) >= 0.4 else { return true }
            service.hub.broker.decide(ask.id, allow: false)
            return true
        default: break
        }
        if ctrl, let c = e.charactersIgnoringModifiers, let n = Int(c), (1...9).contains(n) {
            let sessions = service.store.needsYou + service.store.running + service.store.completed
            if n <= sessions.count { ui.focusedKey = sessions[n - 1].key; ui.showAll = false }
            return true
        }
        return false
    }

    /// ⌃⌥Space: the next session waiting for the user, oldest first, cycling (F11).
    public static func nextWaiting(service: AgentsService, ui: AgentsUIState) -> AgentSession? {
        let waiting = service.store.needsYou
        guard !waiting.isEmpty else { return nil }
        let current = waiting.firstIndex { $0.key == ui.focusedKey }
        let next = waiting[current.map { ($0 + 1) % waiting.count } ?? 0]
        ui.focusedKey = next.key
        ui.showAll = false
        if let i = service.store.permissionQueue.firstIndex(where: { $0.sessionKey == next.key }) { ui.queueIndex = i }
        return next
    }
}
