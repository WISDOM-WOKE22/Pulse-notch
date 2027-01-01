import Foundation
import PNCore
import PNProtocol

/// AGENTS.md §8: holds open hook connections for Decide-mode requests and sends the user's answer
/// back down the one connection that asked. Every non-answer path replies `.none`.
@MainActor
public final class ApprovalBroker {
    private struct Held {
        let connection: HookConnection
        let timeout: Task<Void, Never>
    }

    private var held: [String: Held] = [:]
    private unowned let store: SessionStore
    public var decisionTimeout: TimeInterval = 60

    public init(store: SessionStore) {
        self.store = store
    }

    public var heldCount: Int { held.count }
    public func isHeld(_ id: String) -> Bool { held[id] != nil }

    func hold(_ ask: PermissionAsk, on connection: HookConnection) {
        let id = ask.id
        connection.onPeerClosed = { [weak self] in
            // The agent stopped waiting (answered in the terminal, interrupted, or killed).
            guard let self, let h = self.held.removeValue(forKey: id) else { return }
            h.timeout.cancel()
            self.store.resolve(permissionID: id, source: .terminal)
        }
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.decisionTimeout ?? 60))
            guard !Task.isCancelled, let self else { return }
            self.finish(id, reply: .noDecision, source: .timeout)
        }
        held[id] = Held(connection: connection, timeout: timeout)
    }

    /// The user's answer from the notch. Only `.allow` and `.deny` are possible here.
    public func decide(_ id: String, allow: Bool, message: String? = nil) {
        finish(id, reply: DecisionReply(decision: allow ? .allow : .deny, message: allow ? nil : message), source: .notch)
    }

    /// "Terminal": fall back to the agent's own prompt.
    public func passToTerminal(_ id: String) {
        finish(id, reply: .noDecision, source: .terminal)
    }

    /// The store dropped a request (turn ended, session ended, answered elsewhere).
    func gone(_ id: String) {
        guard let h = held.removeValue(forKey: id) else { return }
        h.timeout.cancel()
        h.connection.reply(.noDecision)
    }

    /// Laptop wake: anything older than the timeout already fell back in the agent (AGENTS.md §14).
    public func dropExpired(now: Date = Date()) {
        for ask in store.permissionQueue where now.timeIntervalSince(ask.at) > decisionTimeout && held[ask.id] != nil {
            finish(ask.id, reply: .noDecision, source: .timeout)
        }
    }

    private func finish(_ id: String, reply: DecisionReply, source: ResolutionSource) {
        if let h = held.removeValue(forKey: id) {
            h.timeout.cancel()
            h.connection.reply(reply)
        }
        store.resolve(permissionID: id, source: source)
    }
}
