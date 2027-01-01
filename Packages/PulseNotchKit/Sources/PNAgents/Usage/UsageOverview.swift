import Foundation

/// Everything the strip, the Usage view and the Home tile show, worked out in one place.
/// What an agent doesn't report is nil, never a made-up zero (AGENTS.md §1).
public struct UsageOverview: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public var agent: AgentKind
        /// 0…1 of the 5-hour and weekly limits still available.
        public var left: Double?
        public var resetsAt: Date?
        public var weekLeft: Double?
        public var weekResetsAt: Date?
        /// nil when this agent's tokens aren't counted.
        public var day: AgentDay?
        public var id: String { agent.wire }
        /// The limit to worry about first.
        public var isLow: Bool { (left ?? 1) < 0.2 }
    }

    public var rows: [Row]
    /// The current clock hour, 0…23.
    public var hour: Int

    public var tokens: Int { rows.reduce(0) { $0 + ($1.day?.tokens ?? 0) } }
    public var tokensThisHour: Int { rows.reduce(0) { $0 + ($1.day?.tokensByHour[hour] ?? 0) } }
    public var hasTokens: Bool { tokens > 0 }
    public var costText: String? {
        Self.cost(rows.reduce(0) { $0 + ($1.day?.cost ?? 0) }, priced: rows.contains { ($0.day?.pricedTokens ?? 0) > 0 },
                  partial: rows.contains { ($0.day?.unpricedTokens ?? 0) > 0 })
    }

    /// The hours on the chart: from the first one with tokens, and at least the last eight.
    public var chartHours: ClosedRange<Int> {
        let first = (0...hour).first { h in rows.contains { ($0.day?.tokensByHour[h] ?? 0) > 0 } } ?? hour
        return max(0, min(first, hour - 7))...hour
    }

    public init(rows: [Row], hour: Int) { self.rows = rows; self.hour = hour }

    /// Agents with tokens today, a known limit or an open session; the busiest first.
    public init(daily: DailyUsage?, limits: [AgentKind: UsageSample], sessions: Set<AgentKind>, now: Date = Date(), calendar: Calendar = .current) {
        let day = daily.flatMap { calendar.isDate($0.dayStart, inSameDayAs: now) ? $0 : nil }
        func known(_ u: UsageSample) -> Bool { u.fiveHourUsed != nil || u.weekUsed != nil }
        let kinds = Set((day?.agents ?? [:]).filter { $0.value.tokens > 0 }.keys).union(sessions).union(limits.filter { known($0.value) }.keys)
        rows = kinds.map { kind in
            // Once a window has reset, the old percentage says nothing about the new one.
            func left(_ used: Double?, _ resets: Date?) -> Double? {
                guard let used, resets.map({ $0 > now }) ?? true else { return nil }
                return min(1, max(0, 1 - used / 100))
            }
            let u = limits[kind]
            let five = left(u?.fiveHourUsed, u?.fiveHourResetsAt), week = left(u?.weekUsed, u?.weekResetsAt)
            return Row(agent: kind, left: five, resetsAt: five == nil ? nil : u?.fiveHourResetsAt,
                       weekLeft: week, weekResetsAt: week == nil ? nil : u?.weekResetsAt, day: day?.agents[kind])
        }.sorted { a, b in
            let x = a.day?.tokens ?? 0, y = b.day?.tokens ?? 0
            return x != y ? x > y : a.agent.displayName < b.agent.displayName
        }
        hour = calendar.component(.hour, from: now)
    }

    // MARK: Text

    /// 950 · 12K · 310K · 3.2M · 48M
    public static func count(_ n: Int) -> String {
        func short(_ v: Double, _ unit: String) -> String {
            let one = (v * 10).rounded() / 10
            return (one < 10 && one != one.rounded() ? String(format: "%.1f", one) : String(Int(v.rounded()))) + unit
        }
        switch n {
        case ..<1000: return "\(n)"
        case ..<999_500: return short(Double(n) / 1000, "K")
        case ..<999_500_000: return short(Double(n) / 1_000_000, "M")
        default: return short(Double(n) / 1_000_000_000, "B")
        }
    }

    /// "≈ $8.42", "≈ $8.42+" when some tokens have no known price, nil when none has.
    public static func cost(_ usd: Double, priced: Bool, partial: Bool) -> String? {
        guard priced else { return nil }
        let text = usd >= 1000 ? Int(usd.rounded()).formatted(.number.locale(Locale(identifier: "en_US"))) : String(format: "%.2f", usd)
        return "≈ $\(text)\(partial ? "+" : "")"
    }

    public static func cost(_ day: AgentDay?) -> String? {
        day.flatMap { cost($0.cost, priced: $0.pricedTokens > 0, partial: $0.unpricedTokens > 0) }
    }

    public static func percentLeft(_ left: Double) -> String { "\(Int((left * 100).rounded()))% left" }
    public static func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    public static let estimateHelp = "Estimated at public API prices. A subscription isn't billed per token. "
        + "Tokens are new input and output; re-read cache isn't counted, but its price is."
}
