import Foundation
import PNCore
import PNProtocol

/// Ingest → adapter → store, plus the broker (AGENTS.md §2). One per app.
@MainActor
public final class AgentHub {
    public let store: SessionStore
    public let broker: ApprovalBroker
    public private(set) var modes: AgentModes
    private var server: SocketServer?
    public private(set) var lastEventAt: Date?
    public private(set) var eventCount = 0
    /// `pn run` / `pn push --agent pn` messages go to the Command Watcher (PNCommands), not the agents store.
    public var onCommandMessage: ((HookMessage) -> Void)?
    /// Every batch of normalized events after the store applied them (CI handoff, F16).
    public var onEvents: (([NormalizedEvent]) -> Void)?

    public init(store: SessionStore = SessionStore(), modes: AgentModes = AgentModes.load()) {
        self.store = store
        self.broker = ApprovalBroker(store: store)
        self.modes = modes
        broker.decisionTimeout = modes.decisionTimeout
        store.onPermissionGone = { [weak self] ask, _ in self?.broker.gone(ask.id) }
    }

    public func start(socketPath: String = PulseProtocol.socketPath) throws {
        let server = SocketServer(path: socketPath)
        try server.start { [weak self] msg, conn in self?.ingest(msg, connection: conn) }
        self.server = server
    }

    public func stop() {
        server?.stop()
        server = nil
    }

    public func setModes(_ m: AgentModes, persist: Bool = true) {
        var m = m
        for (agent, mode) in m.modes where mode == .decide && !AgentModes.decideCapable.contains(agent) { m.modes[agent] = .observe }
        modes = m
        broker.decisionTimeout = m.decisionTimeout
        if persist { try? m.save() }
    }

    /// Entry point for every message (socket, tests, `pn simulate`).
    public func ingest(_ msg: HookMessage, connection: HookConnection?) {
        eventCount += 1
        lastEventAt = Date()
        if msg.event == "Doctor" {
            connection?.reply(DecisionReply(decision: .none, message: "PulseNotch is listening (\(store.sessions.count) sessions)"))
            return
        }
        if msg.agent == "pn" {
            onCommandMessage?(msg)
            if msg.hold { connection?.reply(.noDecision) }
            return
        }
        let mode = modes.mode(for: msg.agent)
        var events = Adapters.normalize(msg)
        if mode == .off { events.removeAll { $0.kind == .permissionRequested } }
        var heldBy: PermissionAsk?
        for i in events.indices where events[i].kind == .permissionRequested {
            let canDecide = msg.hold && connection != nil && mode == .decide && AgentModes.decideCapable.contains(msg.agent)
            events[i].permission?.canDecide = canDecide
            if canDecide { heldBy = events[i].permission }
        }
        store.apply(events)
        onEvents?(events)
        if let ask = heldBy, let connection, store.permission(id: ask.id) != nil {
            broker.hold(ask, on: connection)
        } else if msg.hold {
            connection?.reply(.noDecision)
        }
    }
}
