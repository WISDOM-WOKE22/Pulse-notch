import Foundation
import PNCore

/// Pure L11 rules. Id `system.lowPower` (renderer `lowpower`, 2 s, meta `enabled` = "1"/"0").
public struct LowPowerLogic: Sendable {
    public static let activityID = "system.lowPower"
    public var mode: ActivityMode = .peek
    public var peekSeconds: TimeInterval = 2
    private(set) var enabled: Bool?

    public init() {}

    /// The first reading is the baseline: no peek at launch.
    public mutating func update(_ on: Bool, at now: Date) -> [ActivityEffect] {
        defer { enabled = on }
        guard let old = enabled, old != on, mode.publishes else { return [] }
        return [.upsert(Activity(
            id: Self.activityID, kind: .connection, category: .batteryAndHUDs,
            lifetime: .transient(seconds: peekSeconds), style: .banner,
            content: .init(title: on ? "Low Power Mode on" : "Low Power Mode off",
                           symbol: on ? "battery.25percent" : "battery.100percent", status: .info,
                           meta: ["enabled": on ? "1" : "0"]),
            renderer: "lowpower", startedAt: now, showsInPeek: mode.peeks))]
    }
}

/// L11: `ProcessInfo.isLowPowerModeEnabled` + `NSProcessInfoPowerStateDidChange` (public).
@MainActor
public final class LowPowerModeService: NotchService {
    public let id = "system.lowPower"
    public let category = ActivityCategory.batteryAndHUDs

    public var mode: ActivityMode {
        get { logic.mode }
        set { logic.mode = newValue }
    }
    public var isEnabled: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    var logic = LowPowerLogic()
    let runner = EffectRunner()
    private var observer: (any NSObjectProtocol)?

    public init() {}

    public func start(sink: any ActivitySink) async throws {
        runner.sink = sink
        _ = logic.update(isEnabled, at: Date())
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.runner.apply(self.logic.update(self.isEnabled, at: Date()))
            }
        }
    }

    public func stop() async {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        runner.cancelAll()
    }
}
