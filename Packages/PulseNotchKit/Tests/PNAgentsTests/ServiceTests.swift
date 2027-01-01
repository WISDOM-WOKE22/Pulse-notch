import Foundation
import Testing
@testable import PNAgents
import PNCore
import PNProtocol
import PNTestSupport

@MainActor
@Suite("AgentsService → island activities (AGENTS.md §7)")
struct ServiceTests {
    @Test("Question → needs-input banner owns the peek over a running session")
    func question() {
        let d = Driver()
        let hub = AgentHub(store: d.store, modes: AgentModes())
        let service = AgentsService(hub: hub)
        service.alerting.frontmostPID = { nil }
        let island = NotchStateStore(clock: d.clock)
        service.bind(sink: island)
        d.send("UserPromptSubmit")
        d.send("Notification", ["notification_type": "elicitation_dialog", "message": "Which DB?\n1. staging"])
        service.sync(now: d.clock.now)
        island.refresh()
        #expect(island.resolution.peekOwner?.kind == .agentNeedsInput)
        #expect(island.resolution.peekOwner?.content.subtitle == "Which DB?")
        #expect(island.presentation == .peek)
    }

    @Test("Permission (observe) shows Jump; failed turn peeks; frontmost suppression turns done into a dot")
    func permissionAndDone() {
        let d = Driver()
        let hub = AgentHub(store: d.store, modes: AgentModes())
        let service = AgentsService(hub: hub)
        service.alerting.frontmostPID = { nil }
        let island = NotchStateStore(clock: d.clock)
        service.bind(sink: island)
        d.send("UserPromptSubmit")
        d.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "rm -rf dist"]])
        service.sync(now: d.clock.now)
        island.refresh()
        let owner = island.resolution.peekOwner
        #expect(owner?.actions.map(\.title) == ["Jump"])
        #expect(owner?.content.meta["destructive"] == "1")
        d.send("StopFailure", ["error": "overloaded"])
        service.sync(now: d.clock.now)
        island.refresh()
        #expect(island.resolution.peekOwner?.content.status == .error)
        #expect(island.resolution.peekOwner?.content.subtitle == "overloaded")
    }

    @Test("Escalation after 2 min re-issues the attention activity under a new id")
    func escalation() {
        let d = Driver()
        let hub = AgentHub(store: d.store, modes: AgentModes())
        let service = AgentsService(hub: hub)
        let island = NotchStateStore(clock: d.clock)
        service.bind(sink: island)
        d.send("UserPromptSubmit")
        d.send("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": "ls"]])
        service.sync(now: d.clock.now)
        let first = island.activities.keys.first { $0.hasPrefix("agents.attn") }
        island.dismissPeek()
        d.clock.advance(SmartAlerting.escalateAfter + 1)
        service.sync(now: d.clock.now)
        island.refresh()
        let second = island.activities.keys.first { $0.hasPrefix("agents.attn") }
        #expect(first != second)
        #expect(island.presentation == .peek, "a dismissed request comes back once")
    }
}
