import Foundation

/// One request found in an agent's log.
public struct UsageEntry: Hashable, Sendable {
    public var agent: AgentKind
    public var at: Date
    public var tokens: TokenTally
    /// Estimated USD at list prices; nil when the model has no known price.
    public var cost: Double?
}

/// What one agent used today, by local clock hour. In memory only.
public struct AgentDay: Hashable, Sendable {
    public var tokensByHour = [Int](repeating: 0, count: 24)
    public var cost: Double = 0
    public var cacheReads = 0
    /// New tokens that count towards `cost`, and those from models without a known price.
    public var pricedTokens = 0
    public var unpricedTokens = 0

    public init() {}
    public var tokens: Int { tokensByHour.reduce(0, +) }

    public mutating func add(_ e: UsageEntry, hour: Int) {
        tokensByHour[min(23, max(0, hour))] += e.tokens.new
        cacheReads += e.tokens.cacheRead
        if let c = e.cost { cost += c; pricedTokens += e.tokens.new } else { unpricedTokens += e.tokens.new }
    }
}

/// Today's usage per agent; starts again at local midnight.
public struct DailyUsage: Hashable, Sendable {
    public var dayStart: Date
    public var agents: [AgentKind: AgentDay] = [:]

    public init(dayStart: Date = Calendar.current.startOfDay(for: Date()), agents: [AgentKind: AgentDay] = [:]) {
        self.dayStart = dayStart; self.agents = agents
    }

    public mutating func add(_ e: UsageEntry, calendar: Calendar = .current) {
        guard e.at >= dayStart, calendar.isDate(e.at, inSameDayAs: dayStart) else { return }
        agents[e.agent, default: AgentDay()].add(e, hour: calendar.component(.hour, from: e.at))
    }
}
