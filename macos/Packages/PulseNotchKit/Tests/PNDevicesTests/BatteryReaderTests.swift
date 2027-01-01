import Foundation
import Testing
@testable import PNDevices

/// Layout checked against the real `system_profiler SPBluetoothDataType` on macOS 26 (Darwin 27.4,
/// 31 Dec 2026). Names and addresses are made up; the battery lines follow the documented macOS
/// 13+ wording (no battery-reporting device was connected to the test Mac).
let systemProfilerFixture = """
Bluetooth:

      Bluetooth Controller:
          Address: 00:11:22:33:44:55
          State: On
          Chipset: Apple N1
          Discoverable: Off
          Firmware Version: MAC FW Version: 26.422.0.0, PHY FW Version: 3.1.400.0
          Product ID: 0x4A46
          Supported services: 0x1390039 < HFP AVRCP A2DP HID LEA AACP GATT SerialPort SCO >
          Transport: PCIe
          Vendor ID: 0x004C (Apple)
      Connected:
          Test AirPods Pro:
              Address: AA:BB:CC:00:00:01
              Vendor ID: 0x004C
              Product ID: 0x2014
              Case Battery Level: 85%
              Left Battery Level: 100%
              Right Battery Level: 9%
              Firmware Version: 7A305
              Minor Type: Headphones
              Services: 0x980019 < HFP AVRCP A2DP AACP GATT >
          Magic Keyboard:
              Address: AA:BB:CC:00:00:02
              Vendor ID: 0x004C
              Product ID: 0x029C
              Battery Level: 64%
              Firmware Version: 2.0.6
              Minor Type: Keyboard
          Phone:
              Address: AA:BB:CC:00:00:03
              RSSI: -40
              Services: 0x400000 < BLE >
      Not Connected:
          Buds 2:
              Address: AA:BB:CC:00:00:04
              Vendor ID: 0x05AC
              Product ID: 0x022C
              Firmware Version: 1.1.11
              Minor Type: Headset
          Old AirPods:
              Address: AA:BB:CC:00:00:05
              Vendor ID: 0x004C
              Product ID: 0x2002
              Firmware Version: 0.0.1
              Minor Type: Headphones
"""

@Suite("Battery readers")
struct BatteryReaderTests {
    @Test("system_profiler: groups, ids and L/R/Case/main levels")
    func parse() {
        let devices = SystemProfilerBatteryParser.parse(systemProfilerFixture)
        #expect(devices.map(\.name) == ["Test AirPods Pro", "Magic Keyboard", "Phone", "Buds 2", "Old AirPods"])
        #expect(devices.map(\.isConnected) == [true, true, true, false, false])
        let pods = devices[0]
        #expect(pods.address == "AA:BB:CC:00:00:01")
        #expect(pods.vendorID == 0x4C)
        #expect(pods.productID == 0x2014)
        #expect(pods.minorType == "Headphones")
        #expect(pods.battery == DeviceBattery(left: 100, right: 9, case: 85))
        #expect(devices[1].battery == DeviceBattery(main: 64))
        #expect(devices[2].battery.isEmpty, "no battery line → unknown, not 0")
        #expect(devices[3].vendorID == 0x05AC)
        #expect(devices[4].battery.isEmpty)
    }

    @Test("Garbage percentages are unknown, not invented")
    func percent() {
        #expect(SystemProfilerBatteryParser.percent("85%") == 85)
        #expect(SystemProfilerBatteryParser.percent("150%") == nil)
        #expect(SystemProfilerBatteryParser.percent("Unknown") == nil)
        #expect(SystemProfilerBatteryParser.parse("").isEmpty)
    }

    @Test("Battery meta and lowest bud")
    func meta() {
        let b = DeviceBattery(left: 100, right: 9, case: 85, charging: [.case])
        #expect(b.meta == ["left": "100", "right": "9", "case": "85", "charging": "case"])
        #expect(b.lowestWorn == 9)
        #expect(DeviceBattery(main: 40).lowestWorn == 40)
        #expect(DeviceBattery().meta.isEmpty)
        #expect(DeviceBattery(left: 50).merged(with: DeviceBattery(right: 40)) == DeviceBattery(left: 50, right: 40))
    }

    @Test("system_profiler runs at most once per window and matches by address, then name")
    func throttle() async {
        final class Counter: @unchecked Sendable { var n = 0 }
        let counter = Counter()
        let reader = SystemProfilerBattery(minimumInterval: 60, runner: { counter.n += 1; return systemProfilerFixture })
        let a = await reader.device(address: "aa-bb-cc-00-00-01", name: nil)
        #expect(a?.battery.right == 9)
        let b = await reader.device(address: nil, name: "Magic Keyboard")
        #expect(b?.battery.main == 64)
        #expect(counter.n == 1)
        #expect(await reader.isThrottled)
        _ = await reader.devices(force: true)
        #expect(counter.n == 2)
    }

    @Test("HID registry entries")
    func hid() {
        let e = HIDBatteryReader.entry(from: ["BatteryPercent": 57, "Product": "Magic Mouse", "DeviceAddress": "aa-bb-cc-00-00-09"])
        #expect(e == HIDBatteryEntry(product: "Magic Mouse", address: "AA:BB:CC:00:00:09", percent: 57))
        #expect(HIDBatteryReader.entry(from: ["Product": "Internal Keyboard"]) == nil)
        #expect(HIDBatteryReader.entry(from: ["BatteryPercent": 255]) == nil)
        let entries = [e!]
        #expect(HIDBatteryReader.battery(address: "AA:BB:CC:00:00:09", name: nil, entries: entries) == DeviceBattery(main: 57))
        #expect(HIDBatteryReader.battery(address: nil, name: "Magic Mouse", entries: entries) == DeviceBattery(main: 57))
        #expect(HIDBatteryReader.battery(address: "11:11:11:11:11:11", name: "Other", entries: entries) == nil)
    }

    @Test("Real hardware probe (PN_HW=1): prints what this Mac reports", .enabled(if: ProcessInfo.processInfo.environment["PN_HW"] == "1"))
    func hardware() async {
        let devices = await SystemProfilerBattery().devices()
        for d in devices { print("system_profiler:", d.isConnected ? "connected" : "paired", d.minorType ?? "-", d.battery) }
        for e in HIDBatteryReader.read() { print("HID:", e.product ?? "-", e.percent) }
        print("output:", AudioRouteService.readDefaultOutput().map { "\($0.transport)" } ?? "none")
        print("capture:", CaptureIndicatorService.read())
        print("low power:", ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}

@Suite("Hardware (PN_HW=1 only)", .enabled(if: ProcessInfo.processInfo.environment["PN_HW"] == "1"))
struct HardwareBridgeTests {
    @Test("IOBluetooth connect notifications arrive on the private thread without deadlocking main")
    @MainActor
    func bridge() async throws {
        final class Box: @unchecked Sendable { var devices: [BluetoothDevice] = []; let lock = NSLock() }
        let box = Box()
        let bridge = BluetoothBridge(onConnect: { d in box.lock.withLock { box.devices.append(d) } }, onDisconnect: { _ in })
        bridge.start()
        try await Task.sleep(for: .seconds(4))
        bridge.stop()
        for d in box.lock.withLock({ box.devices }) { print("connected at launch:", d.kind.metaValue, d.majorClass ?? 0, d.minorClass ?? 0) }
    }
}
