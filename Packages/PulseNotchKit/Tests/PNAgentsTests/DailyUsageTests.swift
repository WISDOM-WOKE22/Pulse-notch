import AppKit
import Foundation
import SwiftUI
import Testing
@testable import PNAgents

private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
private func at(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }

/// A throwaway home folder with agent logs in it.
private final class Logs {
    let home = FileManager.default.temporaryDirectory.appending(path: "pn-usage-\(UUID())")
    deinit { try? FileManager.default.removeItem(at: home) }

    func append(_ path: String, _ text: String, modified: Date) throws {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: url) {
            try h.seekToEnd(); try h.write(contentsOf: Data(text.utf8)); try h.close()
        } else { try Data(text.utf8).write(to: url) }
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }
}

private func claude(_ id: String, _ time: String, input: Int = 0, output: Int = 0, read: Int = 0, w5: Int = 0, w1: Int = 0,
                    model: String = "claude-opus-5-5", extra: String = "") -> String {
    #"{"type":"assistant","timestamp":"\#(time)","requestId":"r\#(id)","message":{"id":"m\#(id)","model":"\#(model)","content":[],"usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_input_tokens":\#(read),"cache_creation_input_tokens":\#(w5 + w1),"cache_creation":{"ephemeral_5m_input_tokens":\#(w5),"ephemeral_1h_input_tokens":\#(w1)}\#(extra)}}}"# + "\n"
}

private func codex(_ time: String, input: Int, cached: Int, output: Int, last: (Int, Int, Int)) -> String {
    #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"output_tokens":\#(output),"total_tokens":\#(input + output)},"last_token_usage":{"input_tokens":\#(last.0),"cached_input_tokens":\#(last.1),"output_tokens":\#(last.2),"total_tokens":\#(last.0 + last.2)}}}}"# + "\n"
}

@Suite("Usage · today's tokens and spend")
struct DailyUsageTests {
    let now = at("2027-01-01T15:30:00Z")
    let path = ".claude/projects/p/a.jsonl"

    @Test("Prices: list prices per kind of token, dated ids, long context; an unknown model has none")
    func prices() throws {
        let million = TokenTally(input: 1_000_000, cacheWrite5m: 1_000_000, cacheWrite1h: 1_000_000, cacheRead: 1_000_000, output: 1_000_000)
        #expect(abs(try #require(TokenPrice.of(model: "claude-opus-5-6")).cost(million) - 37.2) < 1e-9)
        #expect(TokenPrice.of(model: "claude-opus-4-5-20251101") == TokenPrice.of(model: "claude-opus-4-5"))
        #expect(TokenPrice.of(model: "claude-opus-5-5[1m]") == TokenPrice.of(model: "claude-opus-5-5"))
        #expect(TokenPrice.of(model: "claude-opus-9") == nil)
        let haiku = try #require(TokenPrice.of(model: "claude-haiku-5-5"))
        #expect(abs(haiku.cost(TokenTally(input: 100_000)) - 0.01) < 1e-9)
        #expect(abs(haiku.cost(TokenTally(input: 1, cacheRead: 200_000)) - 0.0100005) < 1e-9)
    }

    @Test("Each request counts once, across repeated lines and resumed files; yesterday doesn't count")
    func dedupe() throws {
        let logs = Logs()
        let one = claude("1", "2027-01-01T09:05:00.123Z", input: 100, output: 50, read: 9000, w1: 1000)
        try logs.append(path, claude("0", "2026-12-31T23:59:59Z", output: 7777) + one + one
            + #"{"type":"user","message":{"content":"\"usage\" \"type\":\"assistant\""}}"# + "\n" + "garbage \"usage\"\n"
            + claude("2", "2027-01-01T09:06:00Z", output: 999, model: "<synthetic>"), modified: now)
        try logs.append(".claude/projects/p/b/subagents/c.jsonl", one + claude("3", "2027-01-01T15:01:00Z", output: 10), modified: now)
        let u = UsageLogScanner(home: logs.home, calendar: utc, now: now).scan(now: now)
        let day = try #require(u.agents[.claudeCode])
        #expect(day.tokensByHour[9] == 1150, "new tokens only; cache reads are kept apart")
        #expect(day.tokensByHour[15] == 10)
        #expect(day.cacheReads == 9000)
        #expect(abs(day.cost - (100 * 4 + 1000 * 8 + 9000 * 0.2 + 60 * 20) / 1e6) < 1e-12)
    }

    @Test("Only what was added is read, a half-written line waits, a shortened file starts over; any chunk size", arguments: [16, 300, 4 << 20])
    func incremental(chunk: Int) throws {
        let logs = Logs()
        let s = UsageLogScanner(home: logs.home, calendar: utc, now: now, chunk: chunk)
        try logs.append(path, claude("1", "2027-01-01T10:00:00Z", output: 1), modified: now)
        #expect(s.scan(now: now).agents[.claudeCode]?.tokens == 1)
        let next = claude("2", "2027-01-01T11:00:00Z", output: 20), cut = next.index(next.startIndex, offsetBy: 90)
        try logs.append(path, String(next[..<cut]), modified: now)
        #expect(s.scan(now: now).agents[.claudeCode]?.tokens == 1)
        try logs.append(path, String(next[cut...]), modified: now)
        #expect(s.scan(now: now).agents[.claudeCode]?.tokens == 21)
        #expect(s.scan(now: now).agents[.claudeCode]?.tokens == 21)
        try FileManager.default.removeItem(at: logs.home.appending(path: path))
        try logs.append(path, claude("3", "2027-01-01T12:00:00Z", output: 300), modified: now)
        #expect(s.scan(now: now).agents[.claudeCode]?.tokens == 321)
    }

    @Test("Midnight starts a new day")
    func midnight() throws {
        let logs = Logs()
        let s = UsageLogScanner(home: logs.home, calendar: utc, now: now)
        try logs.append(path, claude("1", "2027-01-01T10:00:00Z", output: 5), modified: now)
        #expect(s.scan(now: now).agents[.claudeCode]?.tokens == 5)
        let tomorrow = at("2027-01-02T00:10:00Z")
        #expect(s.scan(now: tomorrow).agents.isEmpty)
        try logs.append(path, claude("2", "2027-01-01T23:59:00Z", output: 5) + claude("3", "2027-01-02T00:05:00Z", output: 8), modified: tomorrow)
        #expect(s.scan(now: tomorrow).agents[.claudeCode]?.tokensByHour[0] == 8)
    }

    @Test("Fast mode, US inference and web searches change the price; a model without one still counts its tokens")
    func modifiers() throws {
        let logs = Logs()
        try logs.append(path, claude("1", "2027-01-01T10:00:00Z", output: 1_000_000, extra: #","speed":"fast","inference_geo":"us","server_tool_use":{"web_search_requests":2}"#)
            + claude("2", "2027-01-01T10:00:00Z", output: 500, model: "claude-next"), modified: now)
        let d = try #require(UsageLogScanner(home: logs.home, calendar: utc, now: now).scan(now: now).agents[.claudeCode])
        #expect(abs(d.cost - (20 * 2 * 1.1 + 0.02)) < 1e-9)
        #expect(d.unpricedTokens == 500)
        #expect(UsageOverview.cost(d) == "≈ $44.02+")
    }

    @Test("Codex: requests are differences of the running total, repeats are ignored, a resumed total isn't counted")
    func codexTotals() throws {
        let logs = Logs()
        let p = ".codex/sessions/2027/01/01/rollout-2027-01-01T09-00-00-x.jsonl"
        try logs.append(p, #"{"timestamp":"2027-01-01T09:00:00Z","type":"turn_context","payload":{"model":"gpt-6.2-sol"}}"# + "\n"
            + codex("2027-01-01T09:01:00Z", input: 50_000, cached: 40_000, output: 900, last: (1000, 400, 100))
            + codex("2027-01-01T09:01:01Z", input: 50_000, cached: 40_000, output: 900, last: (1000, 400, 100))
            + codex("2027-01-01T10:00:00Z", input: 52_000, cached: 41_000, output: 1000, last: (2000, 1000, 100)), modified: now)
        let d = try #require(UsageLogScanner(home: logs.home, calendar: utc, now: now).scan(now: now).agents[.codex])
        #expect(d.tokensByHour[9] == 700)
        #expect(d.tokensByHour[10] == 1100)
        #expect(abs(d.cost - (1600 * 2 + 1400 * 0.1 + 200 * 10) / 1e6) < 1e-12)
    }

    @Test("Overview: busiest first, totals, limits only when known and not already reset")
    func overview() {
        var c = AgentDay(), x = AgentDay()
        c.add(UsageEntry(agent: .claudeCode, at: now, tokens: TokenTally(output: 3_200_000), cost: 8.42), hour: 15)
        x.add(UsageEntry(agent: .codex, at: now, tokens: TokenTally(output: 1_100_000), cost: 2.96), hour: 9)
        let limits: [AgentKind: UsageSample] = [
            .claudeCode: UsageSample(fiveHourUsed: 38, fiveHourResetsAt: now + 60),
            .codex: UsageSample(fiveHourUsed: 84, fiveHourResetsAt: now - 60, weekUsed: 10, weekResetsAt: now + 9999),
        ]
        let daily = DailyUsage(dayStart: utc.startOfDay(for: now), agents: [.claudeCode: c, .codex: x])
        let o = UsageOverview(daily: daily, limits: limits, sessions: [.copilot], now: now, calendar: utc)
        #expect(o.rows.map(\.agent) == [.claudeCode, .codex, .copilot])
        #expect(abs((o.rows[0].left ?? 0) - 0.62) < 1e-9)
        #expect(o.rows[1].left == nil && o.rows[1].weekLeft == 0.9)
        #expect(o.rows[2].day == nil && o.rows[2].left == nil)
        #expect(o.costText == "≈ $11.38")
        #expect(o.tokens == 4_300_000 && o.tokensThisHour == 3_200_000)
        #expect(o.chartHours == 8...15)
        #expect(UsageOverview(daily: daily, limits: [:], sessions: [], now: now + 86400, calendar: utc).rows.isEmpty)
    }

    @Test("Numbers stay short", arguments: [(0, "0"), (950, "950"), (1000, "1K"), (9_960, "10K"), (12_400, "12K"), (310_000, "310K"),
                                              (999_600, "1M"), (3_210_000, "3.2M"), (48_000_000, "48M"), (1_200_000_000, "1.2B")])
    func short(n: Int, text: String) { #expect(UsageOverview.count(n) == text) }

    @MainActor
    @Test("Strip: a click on the song opens Media, on the usage opens Usage")
    func stripClicks() async throws {
        let service = AgentsService(hub: AgentHub())
        var day = AgentDay()
        day.add(UsageEntry(agent: .claudeCode, at: Date(), tokens: TokenTally(output: 3_200_000), cost: 8.42), hour: 0)
        service.showUsage(DailyUsage(agents: [.claudeCode: day]))
        var opened: [String] = []
        let w = NSWindow(contentRect: CGRect(x: -3000, y: -3000, width: 450, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: UsageStripView(service: service, presenting: false, hasSong: true,
                                                               openSong: { opened.append("song") }, openUsage: { opened.append("usage") }) { Text("Night Drive") }
            .frame(width: 450, height: 40))
        w.orderFrontRegardless()
        defer { w.close() }
        try await Task.sleep(for: .milliseconds(200))
        for x in [150.0, 420] {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                w.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 8), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                try await Task.sleep(for: .milliseconds(30))
            }
        }
        #expect(opened == ["song", "usage"])
    }
}
