import Foundation
import IOBluetooth
import PNCore

/// L01–L06: Bluetooth connect / disconnect / low battery (FEATURES F25, LIVE_ACTIVITIES §4.1–4.2).
///
/// The app sets `modes` (from `Settings.liveActivityModes`, keys "airpods" / "bluetooth") and
/// `hiddenDevices` (from `Settings.hiddenDevices`, normalized addresses) and forwards
/// `AudioRouteService.onChange` to `audioOutputChanged`. Rules live in `DeviceEventLogic`.
///
/// All IOBluetooth calls run on a private thread with its own run loop: IOBluetooth's first call
/// waits for setup delivered on the main queue, so calling it on the main thread deadlocks (S06).
@MainActor
public final class BluetoothDeviceService: NotchService {
    public let id = "devices.bluetooth"
    public let category = ActivityCategory.devices

    public var modes: [String: ActivityMode] {
        get { logic.modes }
        set { logic.modes = newValue }
    }
    /// Normalized addresses (`DeviceClassifier.normalize`). Setting it doesn't remove live activities;
    /// use `ignore(address:)` for the "Don't show for this device" action.
    public var hiddenDevices: Set<String> {
        get { logic.hiddenDevices }
        set { logic.hiddenDevices = Set(newValue.map(DeviceClassifier.normalize)) }
    }
    /// Called after `ignore(address:)` so the app can persist `Settings.hiddenDevices`.
    public var onIgnore: (@MainActor (String) -> Void)?
    /// Battery re-read while devices stay connected (catches L06 crossings). system_profiler is
    /// still throttled to once per 60 s.
    public var batteryRefreshInterval: TimeInterval = 600

    var logic = DeviceEventLogic()
    let runner = EffectRunner()
    private let profiler: SystemProfilerBattery
    private let hidReader: @Sendable () -> [HIDBatteryEntry]
    private let now: () -> Date
    private var bluetooth: BluetoothBridge?
    private var refreshTask: Task<Void, Never>?
    private var batteryTasks: [String: Task<Void, Never>] = [:]

    public init() {
        profiler = SystemProfilerBattery()
        hidReader = { HIDBatteryReader.read() }
        now = { Date() }
    }

    /// Test seam: fake battery sources and clock, no IOBluetooth.
    init(profiler: SystemProfilerBattery, hidReader: @escaping @Sendable () -> [HIDBatteryEntry],
         now: @escaping () -> Date) {
        self.profiler = profiler
        self.hidReader = hidReader
        self.now = now
    }

    // MARK: Lifecycle

    public func start(sink: any ActivitySink) async throws {
        runner.sink = sink
        logic.start(at: now())
        let bridge = BluetoothBridge(
            onConnect: { [weak self] device in DispatchQueue.main.async { MainActor.assumeIsolated { self?.handleConnected(device) } } },
            onDisconnect: { [weak self] addr in DispatchQueue.main.async { MainActor.assumeIsolated { self?.handleDisconnected(addr) } } })
        bridge.start()
        bluetooth = bridge
        startRefreshLoop()
    }

    /// Starts logic and the sink without IOBluetooth (tests, demo).
    func startWithoutBluetooth(sink: any ActivitySink) {
        runner.sink = sink
        logic.start(at: now())
    }

    public func stop() async {
        bluetooth?.stop()
        bluetooth = nil
        refreshTask?.cancel()
        refreshTask = nil
        batteryTasks.values.forEach { $0.cancel() }
        batteryTasks.removeAll()
        runner.cancelAll()
    }

    // MARK: Public API

    public var connectedDevices: [BluetoothDevice] { logic.connectedAddresses.compactMap(logic.device) }
    public func battery(for address: String) -> DeviceBattery? { logic.battery(address) }

    /// "Don't show for this device".
    public func ignore(address: String) {
        let addr = DeviceClassifier.normalize(address: address)
        runner.apply(logic.ignore(address: addr, at: now()), now: now())
        onIgnore?(addr)
    }

    /// Wire to `AudioRouteService.onChange`.
    public func audioOutputChanged(name: String?, isBluetooth: Bool) {
        runner.apply(logic.outputChanged(name: name, isBluetooth: isBluetooth, at: now()), now: now())
    }

    /// Connect peek for a device that was already connected when the service started.
    /// Returns false if the device isn't tracked (yet).
    @discardableResult
    public func announce(name: String) -> Bool {
        let effects = logic.announce(name: name, at: now())
        runner.apply(effects, now: now())
        return !effects.isEmpty
    }

    /// Re-read a device's battery now (e.g. the expanded view is showing it). Throttled.
    public func refreshBattery(address: String) {
        let addr = DeviceClassifier.normalize(address: address)
        guard let device = logic.device(addr) else { return }
        readBattery(device, delay: 0, retry: false)
    }

    // MARK: Events

    func handleConnected(_ device: BluetoothDevice) {
        let t = now()
        runner.apply(logic.connected(device, at: t), now: t)
        // AirPods publish battery a few seconds after connecting; HID devices almost at once.
        // Third-party headsets: the HFP level lands about a second after connecting.
        let thirdPartyAudio = device.kind.isAudio && !device.kind.isAirPods
        readBattery(device, delay: device.kind.isHID ? 1 : (thirdPartyAudio ? 1.5 : 3), retry: true)
    }

    func handleDisconnected(_ address: String) {
        let addr = DeviceClassifier.normalize(address: address)
        batteryTasks.removeValue(forKey: addr)?.cancel()
        let t = now()
        runner.apply(logic.disconnected(address: addr, at: t), now: t)
    }

    func handleBattery(_ address: String, battery: DeviceBattery, vendorID: Int? = nil, productID: Int? = nil) {
        let t = now()
        runner.apply(logic.batteryUpdated(address: address, battery: battery, vendorID: vendorID,
                                          productID: productID, at: t), now: t)
    }

    // MARK: Battery

    private func readBattery(_ device: BluetoothDevice, delay: TimeInterval, retry: Bool) {
        let addr = device.address
        batteryTasks[addr]?.cancel()
        let profiler = self.profiler, hid = self.hidReader
        batteryTasks[addr] = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            var attempts = retry ? ((device.kind.isAudio && !device.kind.isAirPods) ? 4 : 2) : 1
            while attempts > 0, !Task.isCancelled {
                attempts -= 1
                let result = await Self.fetch(device, profiler: profiler, hid: hid)
                guard !Task.isCancelled, let self, self.logic.device(addr) != nil else { return }
                if let r = result {
                    self.handleBattery(addr, battery: r.battery, vendorID: r.vendorID, productID: r.productID)
                    if !r.battery.isEmpty { break }
                }
                // Nothing yet (or system_profiler was throttled): try once more after the window.
                guard attempts > 0 else { break }
                // Third-party headsets: the HFP level is usually logged within a second; retry soon.
                let thirdParty = device.kind.isAudio && !device.kind.isAirPods
                try? await Task.sleep(for: .seconds(thirdParty ? 2 : profiler.minimumInterval + 2))
            }
            self?.batteryTasks[addr] = nil
        }
    }

    struct BatteryResult: Sendable {
        var battery: DeviceBattery
        var vendorID: Int?
        var productID: Int?
    }

    nonisolated static func fetch(_ device: BluetoothDevice, profiler: SystemProfilerBattery,
                                  hid: @escaping @Sendable () -> [HIDBatteryEntry]) async -> BatteryResult? {
        if device.kind.isHID || device.kind == .other {
            let entries = await Task.detached(priority: .utility) { hid() }.value
            if let b = HIDBatteryReader.battery(address: device.address, name: device.name, entries: entries) {
                return BatteryResult(battery: b)
            }
            if device.kind.isHID { return nil }
        }
        // Third-party audio: the fast HFP read first; system_profiler (slow, throttled) after.
        if device.kind.isAudio && !device.kind.isAirPods {
            let address = device.address, name = device.name
            let b = await Task.detached(priority: .utility) { HeadsetBatteryReader.read(address: address, name: name) }.value
            if !b.isEmpty { return BatteryResult(battery: b) }
            // Verified on macOS 15+: bluetoothd logs the HFP level even when the properties read 0.
            let lb = await PowerSourceLogReader.read(name: name)
            if !lb.isEmpty { return BatteryResult(battery: lb) }
        }
        let d = await profiler.device(address: device.address, name: device.name)
        if device.kind.isAirPods, d?.battery.isEmpty ?? true {
            // AirPods: accessory power sources per part, then the same log.
            let name = device.name
            let ps = await Task.detached(priority: .utility) { HeadsetBatteryReader.readPowerSources(name: name) }.value
            if !ps.isEmpty { return BatteryResult(battery: ps, vendorID: d?.vendorID, productID: d?.productID) }
            let lb = await PowerSourceLogReader.read(name: device.name)
            if !lb.isEmpty { return BatteryResult(battery: lb, vendorID: d?.vendorID, productID: d?.productID) }
        }
        if let d, !d.battery.isEmpty { return BatteryResult(battery: d.battery, vendorID: d.vendorID, productID: d.productID) }
        guard let d else { return nil }
        return BatteryResult(battery: d.battery, vendorID: d.vendorID, productID: d.productID)
    }

    private func startRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = self?.batteryRefreshInterval ?? 600
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { return }
                for device in self.connectedDevices where self.batteryTasks[device.address] == nil {
                    self.readBattery(device, delay: 0, retry: false)
                }
            }
        }
    }
}

// MARK: - IOBluetooth bridge

/// Owns the IOBluetooth thread, the connect notification and one disconnect notification per device.
/// Everything here runs on `thread`; callbacks hand Sendable values back to the caller.
final class BluetoothBridge: NSObject, @unchecked Sendable {
    private let onConnect: @Sendable (BluetoothDevice) -> Void
    private let onDisconnect: @Sendable (String) -> Void
    private let thread = RunLoopThread(name: "PulseNotch.IOBluetooth")
    // Touched only on `thread`.
    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]

    init(onConnect: @escaping @Sendable (BluetoothDevice) -> Void, onDisconnect: @escaping @Sendable (String) -> Void) {
        self.onConnect = onConnect
        self.onDisconnect = onDisconnect
    }

    func start() {
        thread.start()
        thread.run { [self] in
            // Fires once for every device already connected, then for each new connection.
            // DeviceEventLogic's 2 s launch grace keeps those initial ones from peeking.
            connectNote = IOBluetoothDevice.register(forConnectNotifications: self,
                                                     selector: #selector(deviceConnected(_:device:)))
        }
    }

    func stop() {
        thread.run { [self] in
            connectNote?.unregister()
            connectNote = nil
            disconnectNotes.values.forEach { $0.unregister() }
            disconnectNotes.removeAll()
        }
        thread.finish()
    }

    @objc(deviceConnected:device:)
    func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let info = BluetoothDevice(name: device.name ?? device.nameOrAddress ?? "Bluetooth device",
                                   address: device.addressString ?? "",
                                   majorClass: device.deviceClassMajor, minorClass: device.deviceClassMinor)
        guard !info.address.isEmpty else { return }
        disconnectNotes[info.address]?.unregister()
        disconnectNotes[info.address] = device.register(forDisconnectNotification: self,
                                                        selector: #selector(deviceDisconnected(_:device:)))
        onConnect(info)
    }

    @objc(deviceDisconnected:device:)
    func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let addr = DeviceClassifier.normalize(address: device.addressString ?? "")
        disconnectNotes.removeValue(forKey: addr)?.unregister()
        note.unregister()
        onDisconnect(addr)
    }
}

/// A thread that keeps a run loop alive so IOBluetooth can deliver notifications on it.
final class RunLoopThread: Thread, @unchecked Sendable {
    private let lock = NSLock()
    private var runLoop: CFRunLoop?
    private let ready = DispatchSemaphore(value: 0)
    private var stopRequested = false

    init(name: String) {
        super.init()
        self.name = name
        qualityOfService = .utility
    }

    override func main() {
        let rl = CFRunLoopGetCurrent()!
        // A port keeps the run loop from returning immediately when it has no other sources.
        RunLoop.current.add(NSMachPort(), forMode: .default)
        lock.withLock { runLoop = rl }
        ready.signal()
        while !lock.withLock({ stopRequested }) {
            _ = RunLoop.current.run(mode: .default, before: .distantFuture)
        }
    }

    /// Runs `block` on this thread's run loop.
    func run(_ block: @escaping @Sendable () -> Void) {
        let rl: CFRunLoop? = lock.withLock { runLoop }
        let target: CFRunLoop
        if let rl { target = rl } else {
            ready.wait()
            ready.signal()
            guard let r = lock.withLock({ runLoop }) else { return }
            target = r
        }
        CFRunLoopPerformBlock(target, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(target)
    }

    func finish() {
        run { [self] in
            lock.withLock { stopRequested = true }
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
    }
}
