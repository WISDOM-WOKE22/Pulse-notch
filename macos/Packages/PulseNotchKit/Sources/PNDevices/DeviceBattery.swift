import Foundation
import IOKit
import IOKit.ps
import IOBluetooth

/// Battery levels of one Bluetooth device, 0–100. `nil` = unknown: never invent a number.
public struct DeviceBattery: Sendable, Equatable {
    public enum Part: String, Sendable, CaseIterable { case left, right, `case`, main }

    public var left: Int?
    public var right: Int?
    public var `case`: Int?
    /// Single-battery devices (headphones, keyboard, mouse…).
    public var main: Int?
    /// Parts known to be charging. Empty when unknown (no current source reports it reliably).
    public var charging: Set<Part>

    public init(left: Int? = nil, right: Int? = nil, case: Int? = nil, main: Int? = nil, charging: Set<Part> = []) {
        self.left = left.map(Self.clamp)
        self.right = right.map(Self.clamp)
        self.case = `case`.map(Self.clamp)
        self.main = main.map(Self.clamp)
        self.charging = charging
    }

    static func clamp(_ v: Int) -> Int { max(0, min(100, v)) }

    public subscript(part: Part) -> Int? {
        switch part {
        case .left: left
        case .right: right
        case .case: self.case
        case .main: main
        }
    }

    public var isEmpty: Bool { left == nil && right == nil && self.case == nil && main == nil }

    /// Lowest bud (or the main battery): what the compact wing shows.
    public var lowestWorn: Int? {
        [left, right].compactMap { $0 }.min() ?? main
    }

    /// Fills unknown parts from `newer` and takes every known value from it.
    public func merged(with newer: DeviceBattery) -> DeviceBattery {
        DeviceBattery(left: newer.left ?? left, right: newer.right ?? right, case: newer.case ?? self.case,
                      main: newer.main ?? main, charging: newer.isEmpty ? charging : newer.charging)
    }

    /// `left`, `right`, `case`, `main` as "0"–"100" (omitted if unknown), and `charging` as a
    /// comma list of parts ("case,left") when any is known to be charging.
    public var meta: [String: String] {
        var m: [String: String] = [:]
        for part in Part.allCases { if let v = self[part] { m[part.rawValue] = String(v) } }
        if !charging.isEmpty { m["charging"] = charging.map(\.rawValue).sorted().joined(separator: ",") }
        return m
    }
}

// MARK: - system_profiler

/// One device block of `system_profiler SPBluetoothDataType`.
public struct SystemProfilerDevice: Sendable, Equatable {
    public var name: String
    /// Normalized (uppercase, colons).
    public var address: String?
    public var isConnected: Bool
    public var vendorID: Int?
    public var productID: Int?
    /// "Headphones", "Headset", "Keyboard", "Mouse"…
    public var minorType: String?
    public var battery: DeviceBattery
}

/// Parses the text output of `system_profiler SPBluetoothDataType` (macOS 13+ layout:
/// "Connected:" / "Not Connected:" groups with one indented block per device).
///
/// Battery lines seen: `Left Battery Level: 100%`, `Right Battery Level: 98%`,
/// `Case Battery Level: 85%`, `Battery Level: 64%`. Anything else is ignored.
public enum SystemProfilerBatteryParser {
    public static func parse(_ text: String) -> [SystemProfilerDevice] {
        var devices: [SystemProfilerDevice] = []
        var group: Bool? // true = Connected, false = Not Connected, nil = elsewhere (controller)
        var groupIndent = 0
        var deviceIndent: Int?
        var current: SystemProfilerDevice?

        func flush() { if let c = current { devices.append(c) }; current = nil }

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine)
            let indent = line.prefix(while: { $0 == " " }).count
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if trimmed == "Connected:" || trimmed == "Not Connected:" {
                flush()
                group = trimmed == "Connected:"
                groupIndent = indent
                deviceIndent = nil
                continue
            }
            // Leaving the group (a sibling or parent heading).
            if group != nil && indent <= groupIndent {
                flush()
                group = nil
                deviceIndent = nil
            }
            guard let connected = group else { continue }

            let isHeader = trimmed.hasSuffix(":") && !trimmed.dropLast().contains(": ")
            if isHeader && (deviceIndent == nil || indent <= deviceIndent!) {
                flush()
                deviceIndent = indent
                current = SystemProfilerDevice(name: String(trimmed.dropLast()), address: nil, isConnected: connected,
                                               vendorID: nil, productID: nil, minorType: nil, battery: DeviceBattery())
                continue
            }
            guard current != nil, let sep = trimmed.range(of: ": ") else { continue }
            let key = String(trimmed[..<sep.lowerBound])
            let value = String(trimmed[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
            switch key {
            case "Address": current?.address = DeviceClassifier.normalize(address: value)
            case "Vendor ID": current?.vendorID = hex(value)
            case "Product ID": current?.productID = hex(value)
            case "Minor Type": current?.minorType = value
            case "Left Battery Level": current?.battery.left = percent(value)
            case "Right Battery Level": current?.battery.right = percent(value)
            case "Case Battery Level": current?.battery.case = percent(value)
            case "Battery Level": current?.battery.main = percent(value)
            default: break
            }
        }
        flush()
        return devices
    }

    /// "85%" → 85. Anything that isn't a plain 0–100 percentage → nil.
    static func percent(_ s: String) -> Int? {
        let digits = s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        guard let v = Int(digits), (0...100).contains(v) else { return nil }
        return v
    }

    /// "0x004C (Apple)" → 0x4C.
    static func hex(_ s: String) -> Int? {
        let token = s.split(separator: " ").first.map(String.init) ?? s
        if token.lowercased().hasPrefix("0x") { return Int(token.dropFirst(2), radix: 16) }
        return Int(token)
    }
}

/// Runs `system_profiler SPBluetoothDataType` off the main thread, at most once per
/// `minimumInterval` (60 s): calls inside the window get the cached result. Only on demand.
public actor SystemProfilerBattery {
    public typealias Runner = @Sendable () async -> String?

    public let minimumInterval: TimeInterval
    private let runner: Runner
    private let now: @Sendable () -> Date
    private var lastRun: Date?
    private var cache: [SystemProfilerDevice] = []
    private var inFlight: Task<[SystemProfilerDevice], Never>?

    public init(minimumInterval: TimeInterval = 60, now: @escaping @Sendable () -> Date = { Date() },
                runner: Runner? = nil) {
        self.minimumInterval = minimumInterval
        self.now = now
        self.runner = runner ?? { await SystemProfilerBattery.runSystemProfiler() }
    }

    /// Every device block, from cache if the last run is younger than `minimumInterval`.
    public func devices(force: Bool = false) async -> [SystemProfilerDevice] {
        if let inFlight { return await inFlight.value }
        if !force, let last = lastRun, now().timeIntervalSince(last) < minimumInterval { return cache }
        lastRun = now()
        let runner = self.runner
        let task = Task { SystemProfilerBatteryParser.parse(await runner() ?? "") }
        inFlight = task
        let result = await task.value
        inFlight = nil
        cache = result
        return result
    }

    /// The device matching `address` (preferred) or `name`.
    public func device(address: String?, name: String?) async -> SystemProfilerDevice? {
        let all = await devices()
        if let a = address.map(DeviceClassifier.normalize), let d = all.first(where: { $0.address == a }) { return d }
        if let name { return all.first { $0.name == name } }
        return nil
    }

    /// Whether the next `devices()` call would run the command (for tests / diagnostics).
    public var isThrottled: Bool {
        guard let last = lastRun else { return false }
        return now().timeIntervalSince(last) < minimumInterval
    }

    static func runSystemProfiler() async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
                p.arguments = ["SPBluetoothDataType"]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: nil); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil)
            }
        }
    }
}

// MARK: - HID (IORegistry)

/// Battery of a HID peripheral (Magic Keyboard / Mouse / Trackpad, many controllers).
public struct HIDBatteryEntry: Sendable, Equatable {
    public var product: String?
    /// Normalized (uppercase, colons).
    public var address: String?
    public var percent: Int
}

/// Reads `AppleDeviceManagementHIDEventService` entries from IORegistry (`BatteryPercent`,
/// `Product`, `DeviceAddress`). Public IOKit, no polling of its own: call when needed.
public enum HIDBatteryReader {
    public static let serviceClass = "AppleDeviceManagementHIDEventService"

    /// Pure: one registry entry's properties → entry, or nil without a real `BatteryPercent`.
    public static func entry(from properties: [String: Any]) -> HIDBatteryEntry? {
        guard let raw = properties["BatteryPercent"] else { return nil }
        let value: Int?
        switch raw {
        case let n as NSNumber: value = n.intValue
        case let i as Int: value = i
        default: value = nil
        }
        guard let v = value, (0...100).contains(v) else { return nil }
        return HIDBatteryEntry(product: properties["Product"] as? String,
                               address: (properties["DeviceAddress"] as? String).map(DeviceClassifier.normalize),
                               percent: v)
    }

    /// All entries with a battery. Safe on any thread.
    public static func read() -> [HIDBatteryEntry] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(serviceClass), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [HIDBatteryEntry] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var props: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = props?.takeRetainedValue() as? [String: Any] else { continue }
            if let e = entry(from: dict) { result.append(e) }
        }
        return result
    }

    /// Battery for one device, matched by address, then by product name.
    public static func battery(address: String?, name: String?, entries: [HIDBatteryEntry]) -> DeviceBattery? {
        let a = address.map(DeviceClassifier.normalize)
        let e = entries.first { a != nil && $0.address == a } ?? entries.first { name != nil && $0.product == name }
        return e.map { DeviceBattery(main: $0.percent) }
    }
}

// MARK: - Third-party headsets (HFP battery)

/// Battery for non-Apple Bluetooth headsets. Many send the HFP Apple-extension battery command
/// (`AT+IPHONEACCEV`, key 1 = 0…9), which `bluetoothd` turns into one overall level ("PaID Single").
/// Read in order, first that answers wins:
/// 1. the IOBluetoothDevice battery properties (`batteryPercentSingle`, `headsetBattery`, and
///    left/right/case when a device reports parts). Not in the public header, so every key is
///    guarded with `responds(to:)` and a missing one simply reads as nothing;
/// 2. accessory power sources (`IOPSCopyPowerSourcesInfo`), matched by name.
/// `system_profiler`'s "Battery Level" is read before this by the regular path.
public enum HeadsetBatteryReader {
    /// Pure: KVC-style values → battery. Zero means "not reported" for these keys.
    public static func battery(single: Int?, combined: Int?, left: Int?, right: Int?, case caseLevel: Int?, headset: Int?) -> DeviceBattery {
        func ok(_ v: Int?) -> Int? { guard let v, v > 0, v <= 100 else { return nil }; return v }
        var b = DeviceBattery()
        b.left = ok(left)
        b.right = ok(right)
        b.case = ok(caseLevel)
        if b.left == nil, b.right == nil { b.main = ok(single) ?? ok(combined) ?? ok(headset) }
        return b
    }

    /// Pure: one power-source description → percent, if it is a Bluetooth accessory with this name.
    public static func percent(fromPowerSource d: [String: Any], name: String) -> Int? {
        guard let n = d["Name"] as? String, n.caseInsensitiveCompare(name) == .orderedSame else { return nil }
        if let t = d["Type"] as? String, t == "InternalBattery" { return nil }
        guard let cur = d["Current Capacity"] as? Int else { return nil }
        let max = (d["Max Capacity"] as? Int) ?? 100
        guard max > 0, cur >= 0 else { return nil }
        let p = Int((Double(cur) / Double(max) * 100).rounded())
        return (1...100).contains(p) ? p : nil
    }

    public static func read(address: String, name: String) -> DeviceBattery {
        // Verified live (SpaceBuds 2, macOS 15+): the device properties stay 0, while the accessory
        // power-source list carries the level ("Part Identifier" Single, or Left/Right/Case).
        let fromSources = readPowerSources(name: name)
        if !fromSources.isEmpty { return fromSources }
        return readDevice(address: address)
    }

    /// Pure: power-source descriptions → battery for `name`, by "Part Identifier".
    public static func battery(fromPowerSources list: [[String: Any]], name: String) -> DeviceBattery {
        var b = DeviceBattery()
        for d in list {
            guard let p = percent(fromPowerSource: d, name: name) else { continue }
            switch (d["Part Identifier"] as? String)?.lowercased() {
            case "left": b.left = p
            case "right": b.right = p
            case "case": b.case = p
            default: b.main = p
            }
            if (d["Is Charging"] as? Bool) == true || (d["Is Charging"] as? Int) == 1 {
                let part: DeviceBattery.Part = switch (d["Part Identifier"] as? String)?.lowercased() {
                    case "left": .left
                    case "right": .right
                    case "case": .case
                    default: .main
                }
                b.charging.insert(part)
            }
        }
        if b.left != nil || b.right != nil { b.main = nil }
        return b
    }

    static func readDevice(address: String) -> DeviceBattery {
        let dashed = address.replacingOccurrences(of: ":", with: "-")
        guard let device = IOBluetoothDevice(addressString: dashed), device.isConnected() else { return DeviceBattery() }
        func value(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)) else { return nil }
            return (device.value(forKey: key) as? NSNumber)?.intValue
        }
        return battery(single: value("batteryPercentSingle"), combined: value("batteryPercentCombined"),
                       left: value("batteryPercentLeft"), right: value("batteryPercentRight"),
                       case: value("batteryPercentCase"), headset: value("headsetBattery"))
    }

    /// `IOPSCopyPowerSourcesByType` is exported by IOKit but not in the public header; the public
    /// `IOPSCopyPowerSourcesInfo` omits accessories. Type 4 = accessories, 0 = all (both verified).
    private typealias CopyByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
    private static let copyByType: CopyByType? = {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let sym = dlsym(h, "IOPSCopyPowerSourcesByType") else { return nil }
        return unsafeBitCast(sym, to: CopyByType.self)
    }()

    static func readPowerSources(name: String) -> DeviceBattery {
        var infos: [CFTypeRef] = []
        if let f = copyByType {
            for t: Int32 in [4, 0] { if let i = f(t)?.takeRetainedValue() { infos.append(i) } }
        }
        if let i = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() { infos.append(i) }
        for info in infos {
            guard let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { continue }
            let descs = list.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            let b = battery(fromPowerSources: descs, name: name)
            if !b.isEmpty { return b }
        }
        return DeviceBattery()
    }
}

// MARK: - bluetoothd power-source log (verified source for HFP headsets)

/// `bluetoothd` logs every headset battery it receives (category `CBPowerSource`), e.g.
/// `… CBPowerSource Nm 'oraimo SpaceBuds 2', … PaID Single, … Battery 100% (FullyCharged)`.
/// On macOS 15+ that log is where the HFP level reliably shows up; the device properties may
/// stay 0. Used as the last fallback, reading only the last couple of minutes.
public enum PowerSourceLogReader {
    /// Pure: newest non-negative level logged for `name` (exact name match), or nil.
    public static func level(in text: String, name: String) -> Int? {
        let b = battery(in: text, name: name)
        return b.main ?? [b.left, b.right].compactMap { $0 }.min()
    }

    /// Pure: newest level per part (`PaID Single/Left/Right/Case`) logged for `name`.
    public static func battery(in text: String, name: String) -> DeviceBattery {
        var b = DeviceBattery()
        let needle = "Nm '\(name)'"
        for line in text.split(separator: "\n") where line.contains(needle) {
            guard let r = line.range(of: #"Battery (-?\d+)%"#, options: .regularExpression),
                  let v = Int(line[r].dropFirst("Battery ".count).dropLast()), (0...100).contains(v) else { continue }
            var part = "Single"
            if let p = line.range(of: #"PaID [A-Za-z]+"#, options: .regularExpression) { part = String(line[p].dropFirst(5)) }
            switch part.lowercased() {
            case "left": b.left = v
            case "right": b.right = v
            case "case": b.case = v
            default: b.main = v
            }
        }
        return b
    }

    public static func read(name: String, lookback: String = "3m") async -> DeviceBattery {
        await Task.detached(priority: .utility) { () -> DeviceBattery in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            p.arguments = ["show", "--last", lookback, "--style", "compact",
                           "--predicate", #"process == "bluetoothd" AND category == "CBPowerSource""#]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return DeviceBattery() }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return DeviceBattery() }
            return battery(in: text, name: name)
        }.value
    }
}
