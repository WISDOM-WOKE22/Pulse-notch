import Foundation
import PNCore

/// A Bluetooth device as the service sees it on connect (Sendable copy of IOBluetoothDevice).
public struct BluetoothDevice: Sendable, Equatable {
    public var name: String
    /// Normalized: uppercase with colons (`DeviceClassifier.normalize`).
    public var address: String
    public var majorClass: UInt32?
    public var minorClass: UInt32?
    public var vendorID: Int?
    public var productID: Int?

    public init(name: String, address: String, majorClass: UInt32? = nil, minorClass: UInt32? = nil,
                vendorID: Int? = nil, productID: Int? = nil) {
        self.name = name
        self.address = DeviceClassifier.normalize(address: address)
        self.majorClass = majorClass
        self.minorClass = minorClass
        self.vendorID = vendorID
        self.productID = productID
    }

    public var kind: DeviceKind {
        DeviceClassifier.classify(name: name, majorClass: majorClass, minorClass: minorClass,
                                  vendorID: vendorID, productID: productID)
    }
}

/// Pure rules for L01/L03/L04 (connect), L05 (disconnect), L06 (low battery) and the AirPods
/// compact wing. No IOBluetooth, no timers: every call returns the effects to apply.
///
/// Activity ids (stable; `<ADDR>` = normalized address of the device, for a burst the first one):
/// - `devices.connect.<ADDR>`     connect peek (also a coalesced burst)
/// - `devices.disconnect.<ADDR>`  disconnect peek
/// - `devices.lowBattery.<ADDR>`  low battery (peek 5 s, then a dot until charged / disconnected)
/// - `devices.compact.<ADDR>`     60 s compact wing after an audio device's connect peek
public struct DeviceEventLogic: Sendable {
    public static let connectPrefix = "devices.connect."
    public static let disconnectPrefix = "devices.disconnect."
    public static let lowBatteryPrefix = "devices.lowBattery."
    public static let compactPrefix = "devices.compact."

    public var graceSeconds: TimeInterval = 2
    public var coalesceWindow: TimeInterval = 1.5
    public var audioPeekSeconds: TimeInterval = 4
    public var otherPeekSeconds: TimeInterval = 3
    public var disconnectSeconds: TimeInterval = 2
    /// Earbuds often drop and rejoin within seconds (case opened, phone handoff, flaky link). The
    /// disconnect peek waits this long, so a drop that heals in time shows nothing at all.
    public var disconnectDelay: TimeInterval = 4
    /// A device back within this window rejoins quietly: no second connect peek, its last battery
    /// reading is restored at once, and only the compact wing returns.
    public var quietReconnectSeconds: TimeInterval = 45
    public var compactSeconds: TimeInterval = 60
    public var lowPeekSeconds: TimeInterval = 5
    /// Descending. ≤ 10 uses `.batteryCritical`, otherwise `.batteryLow`.
    public var lowThresholds: [Int] = [20, 10]
    /// A threshold re-arms once the level is this much above it (no double alerts at 20 → 21 → 20).
    public var rearmMargin = 5
    /// Mode per `DeviceKind.modeKey` ("airpods", "bluetooth"); missing = `.peek`.
    public var modes: [String: ActivityMode] = [:]
    /// Normalized addresses the user chose "Don't show for this device" for.
    public var hiddenDevices: Set<String> = []

    struct DeviceState: Sendable {
        var device: BluetoothDevice
        var battery = DeviceBattery()
        var seenBattery: Set<DeviceBattery.Part> = []
        var fired: [DeviceBattery.Part: Set<Int>] = [:]
        var lowShown = false
    }

    struct Burst: Sendable {
        var id: String
        var firstAt: Date
        var updatedAt: Date
        var members: [String]
    }

    private var startedAt: Date?
    private(set) var devices: [String: DeviceState] = [:]
    private var burst: Burst?
    /// address → moment the compact wing becomes visible.
    private var compactFrom: [String: Date] = [:]
    private var output: (name: String, isBluetooth: Bool)?
    /// Recently disconnected devices (address → state at disconnect, time), for quiet reconnects.
    private var recent: [String: (state: DeviceState, at: Date)] = [:]

    public init() {}

    public mutating func start(at now: Date) {
        startedAt = now
        devices = [:]
        burst = nil
        compactFrom = [:]
        recent = [:]
    }

    public var connectedAddresses: [String] { Array(devices.keys) }

    public func device(_ address: String) -> BluetoothDevice? {
        devices[DeviceClassifier.normalize(address: address)]?.device
    }

    public func battery(_ address: String) -> DeviceBattery? {
        devices[DeviceClassifier.normalize(address: address)]?.battery
    }

    func mode(for kind: DeviceKind) -> ActivityMode { modes[kind.modeKey] ?? .peek }

    func inGrace(_ now: Date) -> Bool {
        guard let s = startedAt else { return true }
        return now.timeIntervalSince(s) < graceSeconds
    }

    func isShown(_ address: String) -> Bool {
        guard let d = devices[address], !hiddenDevices.contains(address) else { return false }
        return mode(for: d.device.kind).publishes
    }

    // MARK: Events

    public mutating func connected(_ device: BluetoothDevice, at now: Date) -> [ActivityEffect] {
        let addr = device.address
        if devices[addr] != nil { return [] } // duplicate notification
        recent = recent.filter { now.timeIntervalSince($0.value.at) < quietReconnectSeconds }
        if let back = recent.removeValue(forKey: addr) {
            // Quiet reconnect: keep battery and low-battery state; cancel a pending disconnect peek.
            var state = back.state
            state.device = device
            devices[addr] = state
            guard isShown(addr) else { return [.remove(id: Self.disconnectPrefix + addr)] }
            var effects: [ActivityEffect] = [.remove(id: Self.disconnectPrefix + addr)]
            if device.kind.isAudio {
                compactFrom[addr] = now
                effects.append(compactEffect(addr, now: now))
            }
            return effects
        }
        devices[addr] = DeviceState(device: device)
        guard !inGrace(now), isShown(addr) else { return [] }
        let kind = device.kind
        var effects: [ActivityEffect] = [.remove(id: Self.disconnectPrefix + addr)]

        if var b = burst, now.timeIntervalSince(b.firstAt) <= coalesceWindow, burstEnd(b) > now {
            b.members.append(addr)
            b.updatedAt = now
            burst = b
        } else {
            burst = Burst(id: Self.connectPrefix + addr, firstAt: now, updatedAt: now, members: [addr])
        }
        effects.append(.upsert(burstActivity(burst!)))

        let peeks = burstPeeks(burst!)
        if kind.isAudio {
            compactFrom[addr] = peeks ? burstEnd(burst!) : now
        }
        // Every compact wing of the burst waits for the (possibly longer) burst to end.
        for member in burst!.members where compactFrom[member] != nil {
            if peeks { compactFrom[member] = burstEnd(burst!) }
            effects.append(compactEffect(member, now: now))
        }
        return effects
    }

    public mutating func disconnected(address raw: String, at now: Date) -> [ActivityEffect] {
        let addr = DeviceClassifier.normalize(address: raw)
        guard let state = devices.removeValue(forKey: addr) else { return [] }
        recent[addr] = (state, now)
        var effects: [ActivityEffect] = []
        // Wing and connect peek go only once the drop outlasts `disconnectDelay` (a quick rejoin keeps them).
        let gone = now.addingTimeInterval(disconnectDelay)
        if compactFrom.removeValue(forKey: addr) != nil { effects.append(.removeLater(id: Self.compactPrefix + addr, at: gone)) }
        if state.lowShown { effects.append(.remove(id: Self.lowBatteryPrefix + addr)) }
        if var b = burst, b.members.contains(addr) {
            b.members.removeAll { $0 == addr }
            if b.members.isEmpty || burstEnd(b) <= now {
                effects.append(.removeLater(id: b.id, at: gone))
                burst = nil
            } else {
                burst = b
                effects.append(.upsert(burstActivity(b)))
            }
        }
        guard !inGrace(now), !hiddenDevices.contains(addr) else { return effects }
        let kind = state.device.kind
        guard mode(for: kind).peeks else { return effects }
        var meta = ["kind": kind.metaValue, "address": addr, "art": kind.art(name: state.device.name).rawValue]
        meta.merge(state.battery.meta) { a, _ in a }
        effects.append(.schedule(Activity(
            id: Self.disconnectPrefix + addr, kind: .connection, category: .devices,
            lifetime: .transient(seconds: disconnectSeconds), style: .banner,
            content: .init(title: state.device.name, subtitle: "Disconnected", symbol: Self.symbol(for: kind),
                           status: .idle, meta: meta),
            renderer: "device.disconnect", startedAt: now.addingTimeInterval(disconnectDelay)), at: now.addingTimeInterval(disconnectDelay)))
        return effects
    }

    /// New battery reading (and optionally vendor/product from system_profiler, which can
    /// reclassify a renamed AirPods).
    public mutating func batteryUpdated(address raw: String, battery: DeviceBattery,
                                        vendorID: Int? = nil, productID: Int? = nil,
                                        at now: Date) -> [ActivityEffect] {
        let addr = DeviceClassifier.normalize(address: raw)
        guard var state = devices[addr] else { return [] }
        if let vendorID { state.device.vendorID = vendorID }
        if let productID { state.device.productID = productID }
        let old = state.battery
        state.battery = old.merged(with: battery)
        devices[addr] = state
        var effects: [ActivityEffect] = []
        guard isShown(addr) else { return [] }

        if state.battery != old || vendorID != nil || productID != nil {
            if let b = burst, b.members.contains(addr), burstEnd(b) > now { effects.append(.upsert(burstActivity(b))) }
            if let from = compactFrom[addr], from.addingTimeInterval(compactSeconds) > now {
                effects.append(compactEffect(addr, now: now))
            }
        }
        effects.append(contentsOf: lowBatteryEffects(addr, reading: battery, now: now))
        return effects
    }

    /// Show the connect peek for an already-tracked device (e.g. the one connected when the user
    /// turned device peeks on, which the service only saw during its launch grace).
    public mutating func announce(name: String, at now: Date) -> [ActivityEffect] {
        guard let addr = devices.first(where: { $0.value.device.name == name })?.key, isShown(addr) else { return [] }
        let b = Burst(id: Self.connectPrefix + addr, firstAt: now, updatedAt: now, members: [addr])
        burst = b
        var effects: [ActivityEffect] = [.upsert(burstActivity(b))]
        if devices[addr]?.device.kind.isAudio == true {
            compactFrom[addr] = burstEnd(b)
            effects.append(compactEffect(addr, now: now))
        }
        return effects
    }

    /// Default output changed (from `AudioRouteService`): adds "Playing through …" to a visible peek.
    public mutating func outputChanged(name: String?, isBluetooth: Bool, at now: Date) -> [ActivityEffect] {
        output = name.map { ($0, isBluetooth) }
        guard let b = burst, burstEnd(b) > now else { return [] }
        return [.upsert(burstActivity(b))]
    }

    /// "Don't show for this device": hides it from now on and removes its activities.
    public mutating func ignore(address raw: String, at now: Date) -> [ActivityEffect] {
        let addr = DeviceClassifier.normalize(address: raw)
        hiddenDevices.insert(addr)
        var effects: [ActivityEffect] = [.remove(id: Self.disconnectPrefix + addr),
                                         .remove(id: Self.lowBatteryPrefix + addr)]
        if compactFrom.removeValue(forKey: addr) != nil { effects.append(.remove(id: Self.compactPrefix + addr)) }
        devices[addr]?.lowShown = false
        if var b = burst, b.members.contains(addr) {
            b.members.removeAll { $0 == addr }
            if b.members.isEmpty {
                effects.append(.remove(id: b.id))
                burst = nil
            } else {
                burst = b
                effects.append(.upsert(burstActivity(b)))
            }
        }
        return effects
    }

    // MARK: Low battery

    private mutating func lowBatteryEffects(_ addr: String, reading: DeviceBattery, now: Date) -> [ActivityEffect] {
        guard var state = devices[addr] else { return [] }
        var alert: (part: DeviceBattery.Part, level: Int, threshold: Int)?
        // Buds and single batteries; the case being low isn't worth a peek.
        for part in [DeviceBattery.Part.left, .right, .main] {
            guard let v = reading[part] else { continue }
            var fired = state.fired[part] ?? []
            for t in lowThresholds where v >= t + rearmMargin { fired.remove(t) }
            let crossed = lowThresholds.filter { v <= $0 && !fired.contains($0) }
            if !crossed.isEmpty {
                if state.seenBattery.contains(part), let t = crossed.min(), alert == nil || v < alert!.level {
                    alert = (part, v, t)
                }
                // First reading only sets the baseline (the connect peek already shows the ring).
                fired.formUnion(lowThresholds.filter { v <= $0 })
            }
            state.fired[part] = fired
            state.seenBattery.insert(part)
        }
        var effects: [ActivityEffect] = []
        let worn = [state.battery.left, state.battery.right, state.battery.main].compactMap { $0 }
        let lowest = lowThresholds.max() ?? 20
        if let a = alert {
            state.lowShown = true
            var meta = ["kind": state.device.kind.metaValue, "address": addr, "low": a.part.rawValue,
                        "level": String(a.level), "threshold": String(a.threshold), "art": state.device.kind.art(name: state.device.name).rawValue]
            meta.merge(state.battery.meta) { x, _ in x }
            let showsInPeek = mode(for: state.device.kind).peeks
            effects.append(.upsert(Activity(
                id: Self.lowBatteryPrefix + addr, kind: a.threshold <= 10 ? .batteryCritical : .batteryLow,
                category: .devices, lifetime: .transientThenDot(seconds: lowPeekSeconds), style: .banner,
                content: .init(title: state.device.name, subtitle: "Low battery", symbol: Self.symbol(for: state.device.kind),
                               status: a.threshold <= 10 ? .error : .needsInput, progress: Double(a.level) / 100,
                               trailing: "\(a.level)%", meta: meta),
                renderer: "device.lowBattery", startedAt: now, showsInPeek: showsInPeek)))
        } else if state.lowShown, !worn.isEmpty, worn.allSatisfy({ $0 > lowest }) || !state.battery.charging.isEmpty {
            state.lowShown = false
            effects.append(.remove(id: Self.lowBatteryPrefix + addr))
        }
        devices[addr] = state
        return effects
    }

    // MARK: Activities

    private func burstEnd(_ b: Burst) -> Date {
        let audio = b.members.contains { devices[$0]?.device.kind.isAudio == true }
        return b.updatedAt.addingTimeInterval(audio ? audioPeekSeconds : otherPeekSeconds)
    }

    private func burstPeeks(_ b: Burst) -> Bool {
        b.members.contains { devices[$0].map { mode(for: $0.device.kind).peeks } ?? false }
    }

    func burstActivity(_ b: Burst) -> Activity {
        let members = b.members.compactMap { devices[$0] }
        let primary = members.first { $0.device.kind.isAudio } ?? members.first
        let kind = primary?.device.kind ?? .other
        let audio = members.contains { $0.device.kind.isAudio }
        var meta: [String: String] = [
            "kind": kind.metaValue,
            "art": kind.art(name: primary?.device.name ?? "").rawValue,
            "address": primary?.device.address ?? "",
            "count": String(members.count),
            "devices": members.map(\.device.name).joined(separator: "\n"),
            "kinds": members.map(\.device.kind.metaValue).joined(separator: "\n"),
            "addresses": members.map(\.device.address).joined(separator: "\n"),
        ]
        if let primary { meta.merge(primary.battery.meta) { a, _ in a } }
        if let out = output, out.isBluetooth, members.contains(where: { $0.device.name == out.name }) {
            meta["route"] = "Playing through \(out.name)"
        }
        let lowest = primary?.battery.lowestWorn
        return Activity(
            id: b.id, kind: .connection, category: .devices,
            lifetime: .transient(seconds: audio ? audioPeekSeconds : otherPeekSeconds), style: .banner,
            content: .init(title: members.map(\.device.name).joined(separator: " + "), subtitle: "Connected",
                           symbol: Self.symbol(for: kind), status: .done, progress: lowest.map { Double($0) / 100 },
                           trailing: lowest.map { "\($0)%" }, meta: meta),
            renderer: "device.connect", startedAt: b.firstAt, updatedAt: b.updatedAt, showsInPeek: burstPeeks(b))
    }

    private func compactEffect(_ addr: String, now: Date) -> ActivityEffect {
        let from = compactFrom[addr] ?? now
        let a = compactActivity(addr, from: from)
        return from > now ? .schedule(a, at: from) : .upsert(a)
    }

    func compactActivity(_ addr: String, from: Date) -> Activity {
        let state = devices[addr]
        let kind = state?.device.kind ?? .other
        let lowest = state?.battery.lowestWorn
        var meta = ["kind": kind.metaValue, "address": addr, "art": kind.art(name: state?.device.name ?? "").rawValue]
        if let b = state?.battery { meta.merge(b.meta) { a, _ in a } }
        return Activity(
            id: Self.compactPrefix + addr, kind: .connection, category: .devices,
            lifetime: .transient(seconds: compactSeconds), style: .wings,
            content: .init(title: state?.device.name ?? "", symbol: Self.symbol(for: kind), status: .info,
                           progress: lowest.map { Double($0) / 100 }, trailing: lowest.map { "\($0)%" }, meta: meta),
            renderer: "device.compact", startedAt: from)
    }

    /// SF Symbol fallback (renderers use PNDesign art / Hugeicons; this is for generic shells).
    public static func symbol(for kind: DeviceKind) -> String {
        switch kind {
        case .airpods(.standard): "airpods"
        case .airpods(.pro): "airpodspro"
        case .airpods(.max): "airpodsmax"
        case .headphones: "headphones"
        case .earbuds: "earbuds"
        case .keyboard: "keyboard"
        case .mouse: "computermouse"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .gameController: "gamecontroller"
        case .speaker: "hifispeaker"
        case .other: "dot.radiowaves.left.and.right"
        }
    }
}
