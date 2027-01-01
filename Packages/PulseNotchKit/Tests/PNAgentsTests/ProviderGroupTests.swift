import Foundation
import Testing
@testable import PNAgents
@testable import PNCore

@Suite("Running spinners grouped by provider")
struct ProviderGroupTests {
    @Test("Lead's provider first, then by count; counts per provider")
    func grouping() {
        let s = AgentsService.providerGroups([.codex, .claudeCode, .claudeCode, .gemini, .claudeCode, .gemini])
        #expect(s == "codex:1,claude-code:3,gemini:2")
    }

    @Test("Round trip through the activity meta")
    func parse() {
        let g = ProviderGroup.parse("claude-code:3,codex:2")
        #expect(g == [ProviderGroup(agent: .claudeCode, count: 3), ProviderGroup(agent: .codex, count: 2)])
        #expect(ProviderGroup.parse("") .isEmpty)
        #expect(ProviderGroup.parse("bad,claude-code:x").isEmpty)
    }

    @Test("Custom agent names with ':' or ',' stay parseable")
    func customNames() {
        let s = AgentsService.providerGroups([.custom("build:bot"), .custom("a,b"), .custom("build:bot")])
        let g = ProviderGroup.parse(s)
        #expect(g.map(\.count) == [2, 1])
        #expect(g.first?.agent == .custom("build:bot"))
    }

    @Test("Older payloads without providers fall back to the lead and its count")
    func fallback() {
        let a = Activity(id: "agents.running", kind: .agentRunning, category: .agents,
                         content: .init(title: "api", meta: ["agent": "codex", "count": "2"]), startedAt: Date())
        #expect(ProviderGroup.groups(of: a) == [ProviderGroup(agent: .codex, count: 2)])
    }
}
