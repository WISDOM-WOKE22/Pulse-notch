import Foundation
import Testing
import PNCore
@testable import PNDevices

let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
let pods = BluetoothDevice(name: "AirPods Pro", address: "aa-bb-cc-00-00-01", majorClass: 4, minorClass: 6)
let keyboard = BluetoothDevice(name: "Magic Keyboard", address: "AA:BB:CC:00:00:02", majorClass: 5, minorClass: 0x10)
let mouse = BluetoothDevice(name: "Magic Mouse", address: "AA:BB:CC:00:00:03", majorClass: 5, minorClass: 0x20)

extension Array where Element == ActivityEffect {
    var upserts: [Activity] { compactMap { if case .upsert(let a) = $0 { a } else { nil } } }
    var scheduled: [(Activity, Date)] { compactMap { if case .schedule(let a, let d) = $0 { (a, d) } else { nil } } }
    var removed: [String] { compactMap { if case .remove(let id) = $0 { id } else { nil } } }
    var removedLater: [(String, Date)] { compactMap { if case .removeLater(let id, let d) = $0 { (id, d) } else { nil } } }
}

func started() -> DeviceEventLogic {
    var l = DeviceEventLogic()
    l.start(at: t0)
    return l
}

@Suite("Device event logic (L01–L06)")
struct DeviceEventLogicTests {
    @Test("Devices already connected at launch don't peek, but are tracked")
    func grace() {
        var l = started()
        #expect(l.connected(pods, at: t0 + 0.5).isEmpty)
        #expect(l.connectedAddresses == ["AA:BB:CC:00:00:01"])
        // A later disconnect still shows.
        let e = l.disconnected(address: pods.address, at: t0 + 30)
        #expect(e.scheduled.map(\.0.id) == ["devices.disconnect.AA:BB:CC:00:00:01"])
    }

    @Test("AirPods connect: 4 s banner, then a 60 s compact wing scheduled after the peek")
    func airpodsConnect() throws {
        var l = started()
        let e = l.connected(pods, at: t0 + 10)
        let a = try #require(e.upserts.first)
        #expect(a.id == "devices.connect.AA:BB:CC:00:00:01")
        #expect(a.renderer == "device.connect")
        #expect(a.kind == .connection && a.style == .banner)
        #expect(a.lifetime == .transient(seconds: 4))
        #expect(a.content.title == "AirPods Pro" && a.content.subtitle == "Connected")
        #expect(a.content.meta["kind"] == "airpods.pro")
        #expect(a.content.meta["address"] == "AA:BB:CC:00:00:01")
        #expect(a.content.meta["count"] == "1")
        #expect(a.content.meta["left"] == nil, "battery unknown yet → omitted")
        let (compact, at) = try #require(e.scheduled.first)
        #expect(compact.id == "devices.compact.AA:BB:CC:00:00:01")
        #expect(compact.renderer == "device.compact" && compact.style == .wings)
        #expect(compact.lifetime == .transient(seconds: 60))
        #expect(at == t0 + 14)
    }

    @Test("Keyboard: 3 s, no compact wing")
    func keyboardConnect() throws {
        var l = started()
        let e = l.connected(keyboard, at: t0 + 10)
        #expect(try #require(e.upserts.first).lifetime == .transient(seconds: 3))
        #expect(e.scheduled.isEmpty)
    }

    @Test("Battery arriving later updates the same activity and the scheduled wing")
    func lateBattery() throws {
        var l = started()
        _ = l.connected(pods, at: t0 + 10)
        let e = l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 82, right: 90, case: 40), at: t0 + 12)
        let a = try #require(e.upserts.first)
        #expect(a.id == "devices.connect.AA:BB:CC:00:00:01")
        #expect(a.updatedAt == t0 + 10, "a refresh doesn't extend the peek")
        #expect(a.content.meta["left"] == "82" && a.content.meta["right"] == "90" && a.content.meta["case"] == "40")
        #expect(a.content.trailing == "82%")
        let (compact, at) = try #require(e.scheduled.first)
        #expect(at == t0 + 14)
        #expect(compact.content.trailing == "82%")
        #expect(compact.content.meta["left"] == "82")
    }

    @Test("Connects within 1.5 s coalesce into one peek")
    func coalesce() throws {
        var l = started()
        _ = l.connected(keyboard, at: t0 + 10)
        let e = l.connected(pods, at: t0 + 11)
        let a = try #require(e.upserts.first)
        #expect(a.id == "devices.connect.AA:BB:CC:00:00:02", "the burst keeps the first device's id")
        #expect(a.content.title == "Magic Keyboard + AirPods Pro")
        #expect(a.content.meta["count"] == "2")
        #expect(a.content.meta["devices"] == "Magic Keyboard\nAirPods Pro")
        #expect(a.content.meta["kind"] == "airpods.pro", "the audio device is the hero")
        #expect(a.lifetime == .transient(seconds: 4))
        #expect(a.startedAt == t0 + 10 && a.updatedAt == t0 + 11)
        #expect(e.scheduled.first?.1 == t0 + 15)
        // Outside the window: a new peek.
        let later = l.connected(mouse, at: t0 + 12.6)
        #expect(later.upserts.first?.id == "devices.connect.AA:BB:CC:00:00:03")
    }

    @Test("Modes: silent = no peek + compact at once; off = nothing")
    func modes() throws {
        var l = started()
        l.modes = ["airpods": .silent, "bluetooth": .off]
        let e = l.connected(pods, at: t0 + 10)
        #expect(try #require(e.upserts.first(where: { $0.renderer == "device.connect" })).showsInPeek == false)
        #expect(e.upserts.contains { $0.renderer == "device.compact" }, "silent: compact immediately")
        #expect(l.connected(keyboard, at: t0 + 20).isEmpty)
        #expect(l.disconnected(address: pods.address, at: t0 + 30).upserts.isEmpty, "silent: no disconnect peek")
    }

    @Test("Hidden devices and ignore()")
    func hidden() {
        var l = started()
        l.hiddenDevices = ["AA:BB:CC:00:00:02"]
        #expect(l.connected(keyboard, at: t0 + 10).isEmpty)
        _ = l.connected(pods, at: t0 + 20)
        let e = l.ignore(address: "aa-bb-cc-00-00-01", at: t0 + 21)
        #expect(e.removed.contains("devices.connect.AA:BB:CC:00:00:01"))
        #expect(e.removed.contains("devices.compact.AA:BB:CC:00:00:01"))
        #expect(l.hiddenDevices.contains("AA:BB:CC:00:00:01"))
        #expect(l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 5), at: t0 + 22).isEmpty)
    }

    @Test("Disconnect: peek after 4 s (a drop that heals sooner shows nothing), wing removed then")
    func disconnect() throws {
        var l = started()
        _ = l.connected(pods, at: t0 + 10)
        let e = l.disconnected(address: pods.address, at: t0 + 30)
        #expect(e.upserts.isEmpty)
        #expect(e.removedLater.contains { $0.0 == "devices.compact.AA:BB:CC:00:00:01" && $0.1 == t0 + 34 })
        let (a, at) = try #require(e.scheduled.first)
        #expect(at == t0 + 34)
        #expect(a.renderer == "device.disconnect" && a.lifetime == .transient(seconds: 2))
        #expect(a.content.subtitle == "Disconnected")
        #expect(l.disconnected(address: pods.address, at: t0 + 31).isEmpty, "unknown device: nothing")
    }

    @Test("Flaky link: a quick rejoin is quiet, keeps the battery and cancels the disconnect peek")
    func quietReconnect() throws {
        var l = started()
        _ = l.connected(pods, at: t0 + 10)
        _ = l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 90, right: 85), at: t0 + 13)
        _ = l.disconnected(address: pods.address, at: t0 + 20)
        // Back after 2 s (before the disconnect peek) and again after 25 s: no connect peek either time.
        for back in [t0 + 22, t0 + 60] {
            let e = l.connected(pods, at: back)
            #expect(e.removed.contains("devices.disconnect.AA:BB:CC:00:00:01"))
            #expect(!e.upserts.contains { $0.renderer == "device.connect" })
            let wing = try #require(e.upserts.first { $0.id == "devices.compact.AA:BB:CC:00:00:01" })
            #expect(wing.content.meta["left"] == "90" && wing.content.meta["right"] == "85")
            #expect(l.battery(pods.address)?.left == 90)
            _ = l.disconnected(address: pods.address, at: back + 10)
        }
        // Long after: a real new connection peeks again.
        let e = l.connected(pods, at: t0 + 300)
        #expect(e.upserts.contains { $0.renderer == "device.connect" })
    }

    @Test("Low battery: once per threshold crossing, baseline on first reading, clears when charged")
    func lowBattery() throws {
        var l = started()
        _ = l.connected(pods, at: t0 + 10)
        // First reading at 15 %: baseline, the connect peek already shows it.
        #expect(l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 15, right: 60), at: t0 + 12)
            .upserts.allSatisfy { $0.renderer != "device.lowBattery" })
        // 15 → 10 crosses 10.
        let e = l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 9, right: 58), at: t0 + 600)
        let low = try #require(e.upserts.first { $0.renderer == "device.lowBattery" })
        #expect(low.id == "devices.lowBattery.AA:BB:CC:00:00:01")
        #expect(low.kind == .batteryCritical)
        #expect(low.lifetime == .transientThenDot(seconds: 5))
        #expect(low.content.meta["low"] == "left" && low.content.meta["level"] == "9" && low.content.meta["threshold"] == "10")
        // Hovering doesn't refire.
        #expect(l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 10), at: t0 + 700)
            .upserts.allSatisfy { $0.renderer != "device.lowBattery" })
        #expect(l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 8), at: t0 + 800)
            .upserts.allSatisfy { $0.renderer != "device.lowBattery" })
        // Charged above 20 → dot removed.
        #expect(l.batteryUpdated(address: pods.address, battery: DeviceBattery(left: 80, right: 80), at: t0 + 3000)
            .removed == ["devices.lowBattery.AA:BB:CC:00:00:01"])
    }

    @Test("Low battery 20 % on a keyboard uses batteryLow")
    func lowTwenty() throws {
        var l = started()
        _ = l.connected(keyboard, at: t0 + 10)
        _ = l.batteryUpdated(address: keyboard.address, battery: DeviceBattery(main: 30), at: t0 + 11)
        let e = l.batteryUpdated(address: keyboard.address, battery: DeviceBattery(main: 20), at: t0 + 900)
        let low = try #require(e.upserts.first { $0.renderer == "device.lowBattery" })
        #expect(low.kind == .batteryLow && low.content.meta["low"] == "main")
    }

    @Test("Audio route adds 'Playing through' to a visible peek")
    func route() throws {
        var l = started()
        _ = l.connected(pods, at: t0 + 10)
        let e = l.outputChanged(name: "AirPods Pro", isBluetooth: true, at: t0 + 11)
        #expect(try #require(e.upserts.first).content.meta["route"] == "Playing through AirPods Pro")
        #expect(l.outputChanged(name: "AirPods Pro", isBluetooth: true, at: t0 + 30).isEmpty, "peek over")
    }

    @Test("system_profiler ids reclassify a renamed AirPods")
    func reclassify() throws {
        var l = started()
        let beans = BluetoothDevice(name: "Beans", address: "AA:BB:CC:00:00:07")
        _ = l.connected(beans, at: t0 + 10)
        let e = l.batteryUpdated(address: beans.address, battery: DeviceBattery(left: 50), vendorID: 0x4C, productID: 0x2014, at: t0 + 11)
        #expect(try #require(e.upserts.first).content.meta["kind"] == "airpods.pro")
    }
}

@MainActor
final class FakeSink: ActivitySink {
    var activities: [String: Activity] = [:]
    var log: [String] = []
    func upsert(_ activity: Activity) { activities[activity.id] = activity; log.append("+\(activity.id)") }
    func remove(id: String) { activities[id] = nil; log.append("-\(id)") }
}

@Suite("Bluetooth service wiring")
@MainActor
struct BluetoothServiceTests {
    @Test("Connect → battery read from fakes updates the activity; ignore persists")
    func service() async throws {
        let profiler = SystemProfilerBattery(runner: {
            systemProfilerFixture.replacingOccurrences(of: "Test AirPods Pro", with: "AirPods Pro")
        })
        let clock = TestNow(t0)
        let svc = BluetoothDeviceService(profiler: profiler, hidReader: { [] }, now: { clock.now })
        let sink = FakeSink()
        svc.startWithoutBluetooth(sink: sink)
        clock.now = t0 + 10
        svc.handleConnected(pods)
        let id = "devices.connect.AA:BB:CC:00:00:01"
        #expect(sink.activities[id] != nil)
        svc.handleBattery(pods.address, battery: DeviceBattery(left: 100, right: 9, case: 85))
        #expect(sink.activities[id]?.content.meta["right"] == "9")
        var ignored: String?
        svc.onIgnore = { ignored = $0 }
        svc.ignore(address: pods.address)
        #expect(ignored == "AA:BB:CC:00:00:01")
        #expect(sink.activities[id] == nil)
        await svc.stop()
    }

    @Test("Battery fetch: HID for keyboards, system_profiler for audio")
    func fetch() async {
        let profiler = SystemProfilerBattery(runner: { systemProfilerFixture })
        let hid: @Sendable () -> [HIDBatteryEntry] = { [HIDBatteryEntry(product: "Magic Keyboard", address: "AA:BB:CC:00:00:02", percent: 33)] }
        let k = await BluetoothDeviceService.fetch(keyboard, profiler: profiler, hid: hid)
        #expect(k?.battery == DeviceBattery(main: 33))
        let p = await BluetoothDeviceService.fetch(pods, profiler: profiler, hid: hid)
        #expect(p?.battery == DeviceBattery(left: 100, right: 9, case: 85))
        #expect(p?.productID == 0x2014)
    }

    @Test("Effect runner: schedule fires later, remove cancels it")
    func runner() async throws {
        let sink = FakeSink()
        let r = EffectRunner(sink: sink)
        let a = Activity(id: "x", kind: .connection, category: .devices, content: .init(title: "x"), startedAt: t0)
        let now = Date()
        r.apply([.schedule(a, at: now + 0.05)], now: now)
        #expect(sink.activities["x"] == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(sink.activities["x"] != nil)
        r.apply([.schedule(Activity(id: "y", kind: .connection, category: .devices, content: .init(title: "y"), startedAt: t0),
                           at: Date() + 0.05), .remove(id: "y")])
        try await Task.sleep(for: .milliseconds(200))
        #expect(sink.activities["y"] == nil)
        #expect(r.pendingIDs.isEmpty)
    }
}

@MainActor
final class TestNow {
    var now: Date
    init(_ d: Date) { now = d }
}
