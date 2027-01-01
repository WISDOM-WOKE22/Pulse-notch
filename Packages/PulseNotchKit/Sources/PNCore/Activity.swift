import Foundation

/// What kind of thing is happening. The kind decides the priority (PRD §6.1, FEATURES F2).
public enum ActivityKind: String, Codable, CaseIterable, Sendable {
    /// 1 · Volume / brightness adjustment. Always first; the user can't reorder it.
    case systemFeedback
    /// 2 · Agent needs input (permission, question) or a watched command failed.
    case agentNeedsInput
    /// 3 · Battery at or below the critical level (10 %).
    case batteryCritical
    /// 4 · Meeting starts within 2 minutes.
    case meetingSoon
    /// 5 · Agent completed, command succeeded, CI passed.
    case completed
    /// 6 · Charging connected, fully charged, device connected.
    case connection
    /// 7 · Battery at or below the low level (20 %).
    case batteryLow
    /// 8 · Now Playing.
    case nowPlaying
    /// 9 · An agent turn is running (AGENTS.md §7.1): owns the peek only when nothing else does,
    /// otherwise it's a dot.
    case agentRunning
}

/// The user-facing category. Categories can be switched off as a whole
/// (Settings › Activities and the island quick menu, F29).
public enum ActivityCategory: String, Codable, CaseIterable, Sendable {
    case agents
    case commands
    case music
    case devices
    case batteryAndHUDs
    case calendar
}

/// How long an activity may own the peek.
public enum ActivityLifetime: Codable, Sendable, Equatable {
    /// Peeks for `seconds` after its last update, then disappears. Dropped if it expires while hidden.
    case transient(seconds: TimeInterval)
    /// Peeks for `seconds`, then stays active as an indicator dot until its service removes it.
    case transientThenDot(seconds: TimeInterval)
    /// Stays until resolved or dismissed (agent needs input, meeting soon).
    case sticky
    /// Stays while the condition holds (Now Playing).
    case persistent

    /// Default lifetimes from FEATURES F2.
    public static func `default`(for kind: ActivityKind) -> ActivityLifetime {
        switch kind {
        case .systemFeedback: .transient(seconds: 1.5)
        case .agentNeedsInput: .sticky
        case .batteryCritical: .transientThenDot(seconds: 6)
        case .meetingSoon: .sticky
        case .completed: .transient(seconds: 5)
        case .connection: .transient(seconds: 3)
        case .batteryLow: .transientThenDot(seconds: 4)
        case .nowPlaying, .agentRunning: .persistent
        }
    }
}

/// How an activity looks when it owns the island (LIVE_ACTIVITIES.md §2).
public enum ActivityStyle: String, Codable, Sendable {
    /// Ongoing state in the wings beside the notch: volume, now playing, charging, a running agent.
    case wings
    /// A moment, shown as a wider banner below the notch: device connected, permission request, battery low.
    case banner

    public static func `default`(for kind: ActivityKind) -> ActivityStyle {
        switch kind {
        case .systemFeedback, .completed, .nowPlaying, .agentRunning: .wings
        case .agentNeedsInput, .batteryCritical, .meetingSoon, .connection, .batteryLow: .banner
        }
    }
}

/// A button on an activity (Allow, Join, Battery Settings…). The store routes taps to the
/// handler registered for the activity's id prefix, so the shell never knows what a button does.
public struct ActivityAction: Codable, Sendable, Equatable, Identifiable {
    public enum Role: String, Codable, Sendable { case primary, secondary, join, destructive }
    public var id: String
    public var title: String
    public var symbol: String?
    public var role: Role

    public init(id: String, title: String, symbol: String? = nil, role: Role = .secondary) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.role = role
    }
}

/// A status the shell can draw without knowing which module sent it.
public enum ActivityStatus: String, Codable, Sendable {
    case running, needsInput, done, error, idle, info
}

/// Display content. Kept deliberately generic: the shell renders it; modules can register
/// richer views for their own kinds later.
public struct ActivityContent: Codable, Sendable, Equatable {
    public var title: String
    public var subtitle: String?
    /// SF Symbol name or a PNDesign icon name.
    public var symbol: String?
    public var status: ActivityStatus
    /// 0…1, for rings, bars and countdowns.
    public var progress: Double?
    /// Short text for the right wing ("64%", "0:42").
    public var trailing: String?
    /// Renderer-specific values (e.g. `nudge` for the volume edge bounce). Keep small.
    public var meta: [String: String]

    public init(title: String, subtitle: String? = nil, symbol: String? = nil,
                status: ActivityStatus = .info, progress: Double? = nil, trailing: String? = nil,
                meta: [String: String] = [:]) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.status = status
        self.progress = progress
        self.trailing = trailing
        self.meta = meta
    }
}

/// One thing happening right now. Services publish these; the arbiter decides what is shown.
public struct Activity: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var kind: ActivityKind
    public var category: ActivityCategory
    public var lifetime: ActivityLifetime
    public var content: ActivityContent
    /// First time this activity became active. Used for "oldest waiting wins" ties.
    public var startedAt: Date
    /// Last update. Transient lifetimes count from here (e.g. 1.5 s after the last volume key).
    public var updatedAt: Date
    /// False = "Don't show in peek": it appears only in the expanded view and as a dot.
    public var showsInPeek: Bool
    public var style: ActivityStyle
    public var actions: [ActivityAction]
    /// Which renderer draws it (PNDesign `ActivityRenderers`); defaults to the kind.
    public var renderer: String

    public init(id: String, kind: ActivityKind, category: ActivityCategory,
                lifetime: ActivityLifetime? = nil, style: ActivityStyle? = nil, content: ActivityContent,
                actions: [ActivityAction] = [], renderer: String? = nil,
                startedAt: Date, updatedAt: Date? = nil, showsInPeek: Bool = true) {
        self.id = id
        self.kind = kind
        self.category = category
        self.lifetime = lifetime ?? .default(for: kind)
        self.style = style ?? .default(for: kind)
        self.content = content
        self.actions = actions
        self.renderer = renderer ?? kind.rawValue
        self.startedAt = startedAt
        self.updatedAt = updatedAt ?? startedAt
        self.showsInPeek = showsInPeek
    }

    /// The moment this activity stops being allowed to own the peek, or nil if never.
    public var peekEndsAt: Date? {
        switch lifetime {
        case .transient(let s), .transientThenDot(let s): updatedAt.addingTimeInterval(s)
        case .sticky, .persistent: nil
        }
    }

    /// The moment this activity disappears entirely, or nil if its service removes it.
    public var expiresAt: Date? {
        if case .transient(let s) = lifetime { return updatedAt.addingTimeInterval(s) }
        return nil
    }

    public func canPeek(at now: Date) -> Bool {
        guard showsInPeek else { return false }
        if let end = peekEndsAt { return now < end }
        return true
    }

    /// Charging stays up until the Mac is unplugged, so it announces itself for a moment and then
    /// makes room for everything else that's live (LIVE_ACTIVITIES L07). nil = never steps aside.
    public var stepsAsideAt: Date? {
        guard category == .batteryAndHUDs, lifetime == .persistent else { return nil }
        return startedAt.addingTimeInterval(5)
    }

    public func stepsAside(at now: Date) -> Bool { stepsAsideAt.map { now >= $0 } ?? false }

    public func isExpired(at now: Date) -> Bool {
        if let end = expiresAt { return now >= end }
        return false
    }
}
