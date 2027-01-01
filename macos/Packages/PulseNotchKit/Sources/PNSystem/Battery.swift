import Foundation
import IOKit.ps

/// A battery snapshot from IOKit power sources (F5). S11 adds the run-loop notifications.
public struct BatterySnapshot: Equatable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isPluggedIn: Bool
    public var isCharged: Bool
    public var minutesToEmpty: Int?
    public var minutesToFull: Int?

    public init(percent: Int, isCharging: Bool, isPluggedIn: Bool, isCharged: Bool,
                minutesToEmpty: Int? = nil, minutesToFull: Int? = nil) {
        self.percent = percent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.isCharged = isCharged
        self.minutesToEmpty = minutesToEmpty
        self.minutesToFull = minutesToFull
    }

    /// nil on Macs without a battery.
    public static func current() -> BatterySnapshot? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            return parse(d)
        }
        return nil
    }

    /// Parses one power-source description (keys from IOPSKeys.h). Separate so it can be tested.
    public static func parse(_ d: [String: Any]) -> BatterySnapshot {
        let current = d[kIOPSCurrentCapacityKey] as? Int ?? 0
        let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
        let percent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
        func minutes(_ key: String) -> Int? {
            guard let m = d[key] as? Int, m > 0 else { return nil }
            return m
        }
        return BatterySnapshot(
            percent: Swift.max(0, Swift.min(100, percent)),
            isCharging: d[kIOPSIsChargingKey] as? Bool ?? false,
            isPluggedIn: (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue,
            isCharged: d[kIOPSIsChargedKey] as? Bool ?? false,
            minutesToEmpty: minutes(kIOPSTimeToEmptyKey),
            minutesToFull: minutes(kIOPSTimeToFullChargeKey))
    }
}
