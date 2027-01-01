import Foundation
import Observation

/// A source of "now", so tests and demos can control time.
public protocol Clock: Sendable {
    var now: Date { get }
}

public struct SystemClock: Clock {
    public init() {}
    public var now: Date { Date() }
}

/// How open the island is.
public enum IslandPresentation: String, Sendable, Equatable {
    /// Matches the hardware notch; may show indicator dots.
    case idle
    /// Notch plus wings: an ongoing activity (volume, now playing, charging).
    case compact
    /// A banner below the notch: a moment (device connected, permission request, battery low).
    case peek
    /// The hover strip: a line below the notch with the song and today's AI usage; a click opens the rest.
    case strip
    /// The full island with modules.
    case expanded
}

/// The single source of truth the shell renders from (PRD §8.6).
///
/// Services call `upsert` / `remove`. The store keeps the active set, asks the arbiter what to show,
/// and schedules itself to re-resolve when a peek ends on its own.
@MainActor
@Observable
public final class NotchStateStore {
    public private(set) var activities: [String: Activity] = [:]
    public private(set) var resolution: ArbiterResolution = .empty
    /// Set by the shell (hover, click, Keyboard Mode). The store only suggests compact/idle.
    public var isExpandedByUser = false
    /// Set by the shell while the pointer rests on the island. A banner (a permission request, a
    /// connected device) still comes first.
    public var isStripShown = false

    /// True while the island should redact text (Presenting mode, F20).
    public var isPresenting = false
    /// Activities › Peek length: short peeks ×0.6, long ×1.6 (Settings). Applied once per activity.
    public var peekScale: Double = 1
    /// Asked for each new activity: true = show it as a dot only (no peek). The app uses it for
    /// device activities during Focus or over a full-screen app (Activities › Devices).
    @ObservationIgnored public var keepsQuiet: (@MainActor (Activity) -> Bool)?

    public var presentation: IslandPresentation {
        if isExpandedByUser { return .expanded }
        let base = basePresentation
        return isStripShown && base != .peek ? .strip : base
    }

    /// What the island shows when the user hasn't opened it.
    public var basePresentation: IslandPresentation {
        guard let owner = resolution.peekOwner else { return .idle }
        return owner.style == .banner ? .peek : .compact
    }

    /// Activities the user dismissed (swipe up / esc). They stay active but never peek again
    /// for the same event; a new event with a new id peeks normally (LIVE_ACTIVITIES.md §5).
    @ObservationIgnored private var dismissed: Set<String> = []
    @ObservationIgnored private var actionHandlers: [(prefix: String, handler: @MainActor (Activity, ActivityAction) -> Void)] = []
    @ObservationIgnored private var arbiter: ActivityArbiter
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private var wakeTask: Task<Void, Never>?

    public init(config: ArbiterConfig = .init(), clock: any Clock = SystemClock()) {
        arbiter = ActivityArbiter(config: config)
        self.clock = clock
    }

    public var config: ArbiterConfig {
        get { arbiter.config }
        set { arbiter.config = newValue; refresh() }
    }

    /// Adds or updates an activity. Keeps the original `startedAt` so "oldest waiting" stays fair.
    public func upsert(_ activity: Activity) {
        var a = activity
        if peekScale != 1, a.content.meta["pn.peekScaled"] == nil {
            switch a.lifetime {
            case .transient(let s): a.lifetime = .transient(seconds: s * peekScale)
            case .transientThenDot(let s): a.lifetime = .transientThenDot(seconds: s * peekScale)
            case .sticky, .persistent: break
            }
            a.content.meta["pn.peekScaled"] = "1"
        }
        if let existing = activities[a.id] { a.startedAt = existing.startedAt }
        if dismissed.contains(a.id) { a.showsInPeek = false }
        if a.showsInPeek, activities[a.id] == nil, keepsQuiet?(a) == true { a.showsInPeek = false }
        activities[a.id] = a
        refresh()
    }

    public func remove(id: String) {
        dismissed.remove(id)
        guard activities.removeValue(forKey: id) != nil else { return }
        refresh()
    }

    /// Stops an activity peeking (it stays in the expanded view and as a dot until it ends).
    public func dismiss(id: String) {
        guard var a = activities[id] else { return }
        dismissed.insert(id)
        a.showsInPeek = false
        activities[id] = a
        refresh()
    }

    /// Dismisses whatever owns the peek right now (swipe up, esc).
    public func dismissPeek() {
        guard let owner = resolution.peekOwner else { return }
        if resolution.peekGroupCount > 1 {
            activities.values.filter { $0.kind == owner.kind }.forEach { dismiss(id: $0.id) }
        } else {
            dismiss(id: owner.id)
        }
    }

    /// Modules register what their buttons do, by activity id prefix (e.g. "system.battery").
    public func registerActionHandler(prefix: String, _ handler: @escaping @MainActor (Activity, ActivityAction) -> Void) {
        actionHandlers.append((prefix, handler))
    }

    /// Bumped on every action, so a click on the island can tell whether a button inside handled it.
    @ObservationIgnored public private(set) var actionSerial = 0

    public func perform(_ action: ActivityAction, on activity: Activity) {
        actionSerial += 1
        guard let h = actionHandlers.last(where: { activity.id.hasPrefix($0.prefix) }) else {
            Log.core.error("No handler for action \(action.id, privacy: .public) on \(activity.id, privacy: .public)")
            return
        }
        h.handler(activity, action)
    }

    public func removeAll(in category: ActivityCategory) {
        activities = activities.filter { $0.value.category != category }
        refresh()
    }

    /// Re-runs the arbiter now. Called on every change and when a scheduled change is due.
    public func refresh() {
        let now = clock.now
        let pruned = ActivityArbiter.prune(Array(activities.values), now: now)
        if pruned.count != activities.count {
            activities = Dictionary(uniqueKeysWithValues: pruned.map { ($0.id, $0) })
        }
        let newResolution = arbiter.resolve(pruned, now: now)
        if newResolution != resolution { resolution = newResolution }
        scheduleWake(at: nextWake(now: now))
    }

    private func nextWake(now: Date) -> Date? {
        let expiries = activities.values.compactMap(\.expiresAt)
        return ([resolution.nextChangeAt] + expiries).compactMap { $0 }.filter { $0 > now }.min()
    }

    private func scheduleWake(at date: Date?) {
        wakeTask?.cancel()
        guard let date else { return }
        let delay = max(0, date.timeIntervalSince(clock.now))
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay) + .milliseconds(5))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
