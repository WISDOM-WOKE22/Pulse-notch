import AppKit
import IOKit.ps
import PNCore

/// What the battery did, worked out from two snapshots (FEATURES F5, LIVE_ACTIVITIES L07–L10).
public enum BatteryEvent: Equatable, Sendable {
    case pluggedIn(BatterySnapshot)
    case unplugged(BatterySnapshot)
    /// 100 %, or charging paused at the Optimized Charging limit (`percent` is the real value).
    case fullyCharged(BatterySnapshot)
    case low(BatterySnapshot)
    case critical(BatterySnapshot)
    /// Power connected: low/critical dots go away.
    case clearAlerts
}

/// Pure event logic, separate from IOKit so every rule can be tested.
///
/// - Each threshold alert fires once per discharge cycle and resets when plugged in.
/// - Hovering around a threshold (20 → 21 → 20) never fires twice.
/// - "Fully charged" fires once per plug-in.
public struct BatteryEventLogic: Sendable {
    public var lowPercent: Int
    public var criticalPercent: Int
    public var fullNotice: Bool
    private var last: BatterySnapshot?
    private var firedLow = false
    private var firedCritical = false
    private var firedFull = false

    public init(lowPercent: Int = 20, criticalPercent: Int = 10, fullNotice: Bool = true) {
        self.lowPercent = lowPercent
        self.criticalPercent = criticalPercent
        self.fullNotice = fullNotice
    }

    public mutating func update(_ s: BatterySnapshot) -> [BatteryEvent] {
        defer { last = s }
        guard let prev = last else {
            // First reading at launch: no plug animation, but remember thresholds already passed
            // so we don't alert about a battery that was already low before PulseNotch started.
            firedLow = !s.isPluggedIn && s.percent <= lowPercent
            firedCritical = !s.isPluggedIn && s.percent <= criticalPercent
            firedFull = s.isPluggedIn && s.isCharged
            return []
        }
        var events: [BatteryEvent] = []
        if s.isPluggedIn && !prev.isPluggedIn {
            events.append(.pluggedIn(s))
            if firedLow || firedCritical { events.append(.clearAlerts) }
            firedLow = false
            firedCritical = false
            firedFull = s.isCharged
        } else if !s.isPluggedIn && prev.isPluggedIn {
            events.append(.unplugged(s))
            firedFull = false
            // Alerts fire when the level *crosses* a threshold on battery (F5), so unplugging
            // while already low starts the cycle with those thresholds counted as passed.
            firedLow = s.percent <= lowPercent
            firedCritical = s.percent <= criticalPercent
        }
        if s.isPluggedIn {
            // Full: IOKit says charged, or charging stopped while plugged in at ≥ 80 % (charge limit).
            let limitReached = !s.isCharging && prev.isCharging && s.percent >= 80
            if fullNotice && !firedFull && (s.isCharged || limitReached) {
                events.append(.fullyCharged(s))
                firedFull = true
            }
        } else {
            if !firedCritical && s.percent <= criticalPercent {
                events.append(.critical(s))
                firedCritical = true
                firedLow = true // critical supersedes low
            } else if !firedLow && s.percent <= lowPercent {
                events.append(.low(s))
                firedLow = true
            }
        }
        return events
    }
}

/// Reads the battery with IOKit run-loop notifications (no polling) and publishes activities.
@MainActor
public final class BatteryService: NotchService {
    public let id = "system.battery"
    public let category = ActivityCategory.batteryAndHUDs
    public static let powerID = "system.battery.power"
    /// The level while plugged in: stays until the Mac is unplugged (LIVE_ACTIVITIES L07).
    public static let chargingID = "system.battery.charging"
    public static let alertID = "system.battery.alert"
    public static let settingsAction = ActivityAction(id: "battery.settings", title: "Battery Settings")

    public var logic = BatteryEventLogic()
    /// SETTINGS S09 "Show battery in the island": `.never` keeps only critical alerts.
    public var visibility: BatteryVisibility = .whenLow { didSet { if visibility != oldValue { refreshCharging() } } }
    /// Activities › "Stay while charging". Off = a 5 s glance when power is connected.
    public var keepsCharging = true { didSet { if keepsCharging != oldValue { refreshCharging() } } }
    private var latest: BatterySnapshot?
    private var showsCharging: Bool { keepsCharging && visibility != .never }
    private weak var sink: (any ActivitySink)?
    private var source: CFRunLoopSource?

    public init() {}

    public func start(sink: any ActivitySink) async throws {
        guard BatterySnapshot.current() != nil else { return } // desktop Mac: nothing to show
        self.sink = sink
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { service.read() }
        }, context)?.takeRetainedValue() else {
            throw ServiceError.unavailable("IOPSNotificationCreateRunLoopSource failed")
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        source = src
        read()
    }

    public func stop() async {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
    }

    private func read() {
        guard let s = BatterySnapshot.current() else { return }
        handle(s)
    }

    /// Where activities go, without IOKit (tests).
    func attach(_ sink: any ActivitySink) { self.sink = sink }

    func handle(_ s: BatterySnapshot, now: Date = Date()) {
        latest = s
        for event in logic.update(s) { publish(event, now: now) }
        refreshCharging()
    }

    /// Keeps the charging wing in step with the battery. Without an announcement (PulseNotch started
    /// on power, or the setting was just turned on) it takes its place quietly.
    private func refreshCharging() {
        guard let sink else { return }
        if let s = latest, s.isPluggedIn, showsCharging { sink.upsert(Self.charging(s, since: .distantPast, now: Date())) }
        else { sink.remove(id: Self.chargingID) }
    }

    static func charging(_ s: BatterySnapshot, since: Date, now: Date) -> Activity {
        let full = s.isCharged || s.percent >= 100
        return Activity(id: chargingID, kind: .connection, category: .batteryAndHUDs, lifetime: .persistent, style: .wings,
                        content: .init(title: full ? "Charged" : s.isCharging ? "Charging" : "On power",
                                       subtitle: full ? "You can unplug" : chargeNote(s), symbol: "bolt.fill", status: .done,
                                       progress: Double(s.percent) / 100, trailing: "\(s.percent)%", meta: ["event": "plugged"]),
                        renderer: "battery", startedAt: since, updatedAt: now)
    }

    /// "Full in 1 h 12", or why there's no time to show.
    private static func chargeNote(_ s: BatterySnapshot) -> String {
        if let m = s.minutesToFull { return "Full in \(format(minutes: m))" }
        return !s.isCharging && s.percent >= 80 ? "Optimized charging, holding at \(s.percent)%" : "Calculating…"
    }

    /// `IOPSGetTimeRemainingEstimate`, formatted: "about 1 h 05 left" / "Calculating…".
    static func timeRemaining() -> String {
        let t = IOPSGetTimeRemainingEstimate()
        if t == kIOPSTimeRemainingUnknown { return "Calculating…" }
        if t == kIOPSTimeRemainingUnlimited { return "On power" }
        return "about \(format(minutes: Int(t / 60))) left"
    }

    static func format(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h > 0 ? "\(h) h \(String(format: "%02d", m))" : "\(m) min"
    }

    func publish(_ event: BatteryEvent, now: Date = Date()) {
        guard let sink else { return }
        func level(_ s: BatterySnapshot) -> Double { Double(s.percent) / 100 }
        switch event {
        case .pluggedIn(let s):
            sink.remove(id: Self.powerID) // a quick unplug and replug: "On Battery" is no longer true
            if showsCharging {
                sink.upsert(Self.charging(s, since: now, now: now))
                return
            }
            // Split Island S02: compact wings (bolt battery · 81%) for 5 s, so a music bubble can stay.
            sink.upsert(Activity(id: Self.powerID, kind: .connection, category: category,
                                 lifetime: .transient(seconds: 5), style: .wings,
                                 content: .init(title: "Charging", subtitle: Self.chargeNote(s), symbol: "bolt.fill", status: .done,
                                                progress: level(s), trailing: "\(s.percent)%", meta: ["event": "plugged"]),
                                 renderer: "battery", startedAt: now))
        case .unplugged(let s):
            sink.upsert(Activity(id: Self.powerID, kind: .connection, category: category,
                                 lifetime: .transient(seconds: 2),
                                 content: .init(title: "On Battery", subtitle: Self.timeRemaining(), symbol: "battery.100percent",
                                                status: .info, progress: level(s), trailing: "\(s.percent)%", meta: ["event": "unplugged"]),
                                 renderer: "battery", startedAt: now))
            sink.remove(id: Self.chargingID)
        case .fullyCharged(let s):
            sink.upsert(Activity(id: Self.powerID, kind: .connection, category: category,
                                 lifetime: .transient(seconds: 3),
                                 content: .init(title: s.percent >= 100 ? "Battery full" : "Charged to \(s.percent)%",
                                                subtitle: "You can unplug", symbol: "battery.100percent.bolt", status: .done,
                                                progress: level(s), trailing: "\(s.percent)%", meta: ["event": "full"]),
                                 renderer: "battery", startedAt: now))
        case .low(let s):
            guard visibility != .never else { return }
            sink.upsert(Activity(id: Self.alertID, kind: .batteryLow, category: category,
                                 content: .init(title: "\(s.percent)% battery", subtitle: Self.timeRemaining(),
                                                symbol: "battery.25percent", status: .needsInput, progress: level(s),
                                                trailing: "\(s.percent)%", meta: ["event": "low"]),
                                 actions: [Self.settingsAction], renderer: "battery", startedAt: now))
        case .critical(let s):
            sink.upsert(Activity(id: Self.alertID, kind: .batteryCritical, category: category,
                                 content: .init(title: "\(s.percent)% battery", subtitle: Self.timeRemaining(),
                                                symbol: "battery.0percent", status: .error, progress: level(s),
                                                trailing: "\(s.percent)%", meta: ["event": "critical"]),
                                 actions: [Self.settingsAction], renderer: "battery", startedAt: now))
        case .clearAlerts:
            sink.remove(id: Self.alertID)
        }
    }

    /// Publishes an event as if IOKit had reported it (Demo menu and debug URLs).
    public func debugPublish(_ event: BatteryEvent) {
        if sink == nil { return }
        publish(event)
    }

    /// Opens System Settings › Battery. Low Power Mode needs admin rights, so we only link to it.
    public static func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

public enum ServiceError: Error, LocalizedError {
    case unavailable(String)
    public var errorDescription: String? {
        switch self { case .unavailable(let s): s }
    }
}
