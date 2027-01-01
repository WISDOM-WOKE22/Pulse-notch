import Foundation

/// The order of priorities 2–8. Priority 1 (`systemFeedback`) is fixed and never part of this list.
public struct PriorityOrder: Codable, Sendable, Equatable {
    public private(set) var reorderable: [ActivityKind]

    public static let `default` = PriorityOrder(unchecked: [
        .agentNeedsInput, .batteryCritical, .meetingSoon, .completed,
        .connection, .batteryLow, .nowPlaying, .agentRunning,
    ])

    private init(unchecked: [ActivityKind]) { reorderable = unchecked }

    /// Builds an order from a user-supplied list. Unknown, duplicate or missing kinds are
    /// repaired so the result always contains each reorderable kind exactly once.
    public init(_ kinds: [ActivityKind]) {
        var seen = Set<ActivityKind>()
        var result: [ActivityKind] = []
        for k in kinds where k != .systemFeedback && !seen.contains(k) {
            seen.insert(k)
            result.append(k)
        }
        for k in PriorityOrder.default.reorderable where !seen.contains(k) { result.append(k) }
        reorderable = result
    }

    /// 0 = highest.
    public func rank(of kind: ActivityKind) -> Int {
        if kind == .systemFeedback { return 0 }
        return 1 + (reorderable.firstIndex(of: kind) ?? reorderable.count)
    }
}

/// A queued activity shown as a small dot on the idle or compact shell.
public struct IndicatorDot: Sendable, Equatable {
    public let activityID: String
    public let kind: ActivityKind
    public let status: ActivityStatus
}

/// What the shell should show right now.
public struct ArbiterResolution: Sendable, Equatable {
    /// The activity that owns the compact peek, if any.
    public var peekOwner: Activity?
    /// At most 3 dots, in priority order (FEATURES F2 rule 3).
    public var dots: [IndicatorDot]
    /// How many more activities did not fit as dots ("+N").
    public var overflow: Int
    /// Every active activity in priority order, for the expanded view (rule 5).
    public var expanded: [Activity]
    /// When something changes on its own (a peek ends, hysteresis passes). The store re-resolves then.
    public var nextChangeAt: Date?
    /// How many peekable activities share the owner's kind ("3 agents finished", F12 batching).
    public var peekGroupCount: Int = 1
    /// The second ongoing activity, shown in a bubble right of the compact island (Split Island,
    /// LIVE_ACTIVITIES.md §3.1). Never the owner, never an announcement.
    public var companion: Activity?

    public static let empty = ArbiterResolution(peekOwner: nil, dots: [], overflow: 0, expanded: [], nextChangeAt: nil)
}

public struct ArbiterConfig: Sendable, Equatable {
    public var order: PriorityOrder
    public var disabledCategories: Set<ActivityCategory>
    public var hysteresis: TimeInterval
    public var maxDots: Int
    /// "Pause the island" (SETTINGS S01): until this time only the exempt kinds may peek.
    public var pausedUntil: Date?
    /// Permission requests still show while paused.
    public var pauseExempt: Set<ActivityKind>
    /// Kinds whose simultaneous peeks are merged into one ("3 agents finished").
    public var groupedKinds: Set<ActivityKind>
    /// Show a second ongoing activity in a bubble right of the compact island.
    public var companionEnabled: Bool
    /// When music and another ongoing activity are both live, the other one takes the island and
    /// music moves to the bubble.
    public var preferMusicCompanion: Bool

    public init(order: PriorityOrder = .default, disabledCategories: Set<ActivityCategory> = [],
                hysteresis: TimeInterval = 0.25, maxDots: Int = 3, pausedUntil: Date? = nil,
                pauseExempt: Set<ActivityKind> = [.agentNeedsInput], groupedKinds: Set<ActivityKind> = [.completed],
                companionEnabled: Bool = true, preferMusicCompanion: Bool = true) {
        self.order = order
        self.disabledCategories = disabledCategories
        self.hysteresis = hysteresis
        self.maxDots = maxDots
        self.pausedUntil = pausedUntil
        self.pauseExempt = pauseExempt
        self.groupedKinds = groupedKinds
        self.companionEnabled = companionEnabled
        self.preferMusicCompanion = preferMusicCompanion
    }

    public func isPaused(at now: Date) -> Bool { pausedUntil.map { now < $0 } ?? false }
}

/// Decides which activity owns the peek (PRD §6.1, FEATURES F2).
///
/// It's a value type with a little memory: it remembers the last peek owner, so it can apply the
/// 250 ms hysteresis after a preemption ends (rule 4). Everything else is a pure function of the
/// activities, the clock and the config.
public struct ActivityArbiter: Sendable {
    public var config: ArbiterConfig
    /// The activity that owned the peek last time we resolved.
    private var lastOwnerID: String?
    /// When the last owner's peek was due to end (nil for sticky/persistent owners).
    private var lastOwnerPeekEnd: Date?
    /// Set when the last owner ended and we are waiting out the hysteresis.
    private var holdUntil: Date?

    public init(config: ArbiterConfig = .init()) { self.config = config }

    /// Activities that are still alive at `now`. Expired transients are dropped (rule 2).
    public static func prune(_ activities: [Activity], now: Date) -> [Activity] {
        activities.filter { !$0.isExpired(at: now) }
    }

    public mutating func resolve(_ all: [Activity], now: Date) -> ArbiterResolution {
        let order = config.order
        let live = Self.prune(all, now: now)
            .filter { !config.disabledCategories.contains($0.category) }
            .sorted { a, b in
                // Charging that has been announced comes after everything else, whatever the order.
                let sa = a.stepsAside(at: now), sb = b.stepsAside(at: now)
                if sa != sb { return sb }
                let ra = order.rank(of: a.kind), rb = order.rank(of: b.kind)
                if ra != rb { return ra < rb }
                // Same kind: a time-limited event (track change, up next) beats a persistent wing.
                let pa = a.lifetime == .persistent, pb = b.lifetime == .persistent
                if pa != pb { return pb }
                if a.startedAt != b.startedAt { return a.startedAt < b.startedAt } // oldest waiting wins
                return a.id < b.id
            }

        let paused = config.isPaused(at: now)
        let exempt = config.pauseExempt
        let peekable: (Activity) -> Bool = { a in
            a.canPeek(at: now) && (!paused || exempt.contains(a.kind))
        }
        let candidate = live.first(where: peekable)
        var nextChange = live.flatMap { [$0.peekEndsAt, $0.stepsAsideAt] }.compactMap { $0 }.filter { $0 > now }.min()
        if paused, let until = config.pausedUntil { nextChange = [nextChange, until].compactMap { $0 }.min() }
        var owner: Activity?

        if let c = candidate {
            let previousStillPeeks = lastOwnerID.map { id in live.contains { $0.id == id && peekable($0) } } ?? false
            if c.id == lastOwnerID || lastOwnerID == nil || previousStillPeeks {
                // Same owner, nothing before, or a higher activity preempting a live one: show at once.
                owner = c
            } else {
                // The previous owner just ended. Fall back after the hysteresis (rule 4),
                // unless the candidate is a brand-new event, which is shown immediately.
                // It ended when its peek ran out, or (if removed by its service) when we first noticed.
                let endedAt = holdUntil.map { $0.addingTimeInterval(-config.hysteresis) }
                    ?? min(lastOwnerPeekEnd ?? now, now)
                let until = endedAt.addingTimeInterval(config.hysteresis)
                holdUntil = until
                if now < until && c.updatedAt <= endedAt {
                    nextChange = [nextChange, until].compactMap { $0 }.min()
                } else {
                    owner = c
                }
            }
        }

        // Split Island rule 1: music that merely sits in the island steps aside for any other
        // ongoing activity (agent running, command, call…) and moves to the bubble.
        let ongoing: (Activity) -> Bool = { a in a.lifetime == .persistent && a.style == .wings && peekable(a) }
        if config.companionEnabled, config.preferMusicCompanion, let o = owner, o.category == .music, ongoing(o),
           let other = live.first(where: { ongoing($0) && $0.category != .music }) {
            owner = other
        }

        if let o = owner {
            lastOwnerID = o.id
            lastOwnerPeekEnd = o.peekEndsAt
            holdUntil = nil
        } else if candidate == nil {
            lastOwnerID = nil
            lastOwnerPeekEnd = nil
            holdUntil = nil
        }

        let groupCount = owner.map { o in
            config.groupedKinds.contains(o.kind) ? live.filter { $0.kind == o.kind && $0.content.status == o.content.status && peekable($0) }.count : 1
        } ?? 1
        let groupedIDs: Set<String> = owner.map { o in
            groupCount > 1 ? Set(live.filter { $0.kind == o.kind && $0.content.status == o.content.status && peekable($0) }.map(\.id)) : [o.id]
        } ?? []
        // Split Island rule 2: the bubble takes the next ongoing activity, music first.
        var companion: Activity?
        if config.companionEnabled, let o = owner {
            let candidates = live.filter { a in
                guard a.id != o.id, !groupedIDs.contains(a.id), ongoing(a) else { return false }
                if a.category == .music && o.category == .music { return false } // a track change and its own wing
                if a.renderer == "battery" && o.renderer == "battery" { return false } // "Battery full" and its own wing
                if let s = a.content.meta["session"], s == o.content.meta["session"] { return false } // same agent session
                return true
            }
            companion = (config.preferMusicCompanion ? candidates.first { $0.category == .music } : nil) ?? candidates.first
        }
        let others = live.filter { !groupedIDs.contains($0.id) && $0.id != companion?.id }
        let dots = others.prefix(config.maxDots).map {
            IndicatorDot(activityID: $0.id, kind: $0.kind, status: $0.content.status)
        }
        return ArbiterResolution(
            peekOwner: owner,
            dots: Array(dots),
            overflow: max(0, others.count - config.maxDots),
            expanded: live,
            nextChangeAt: nextChange,
            peekGroupCount: groupCount,
            companion: companion
        )
    }
}
