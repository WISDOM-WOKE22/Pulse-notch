import Foundation
import IOBluetooth

/// S06 probe: paired Bluetooth devices and which battery fields they expose (F25, LIVE_ACTIVITIES.md).
/// The real connect/disconnect service lands in S34.
public struct BluetoothDeviceInfo: Sendable, Equatable {
    public var name: String
    public var address: String
    public var isConnected: Bool
    public var majorClass: UInt32
    public var minorClass: UInt32
}

public enum BluetoothProbe {
    /// Paired devices. Needs the Bluetooth permission (`NSBluetoothAlwaysUsageDescription`).
    ///
    /// Found in S06: IOBluetooth's first call waits for a CoreBluetooth setup that is delivered on
    /// the main queue, so calling it *on* the main thread deadlocks. Always call it from a
    /// background thread while the main run loop keeps running.
    public static func pairedDevices(timeout: TimeInterval = 10) async -> [BluetoothDeviceInfo]? {
        await withCheckedContinuation { cont in
            let once = OnceFlag()
            Thread.detachNewThread {
                let result = Self.pairedDevicesBlocking()
                if once.claim() { cont.resume(returning: result) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if once.claim() { cont.resume(returning: nil) }
            }
        }
    }

    private static func pairedDevicesBlocking() -> [BluetoothDeviceInfo] {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return devices.map {
            BluetoothDeviceInfo(name: $0.name ?? "Unknown", address: $0.addressString ?? "",
                                isConnected: $0.isConnected(),
                                majorClass: $0.deviceClassMajor, minorClass: $0.deviceClassMinor)
        }
    }

    /// AirPods-style battery levels as reported by `system_profiler` (public, no private API).
    /// Returns raw "Battery Level" lines per device, so we can see what is available.
    public static func systemProfilerBatteryLines() -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains("Battery Level") }
    }
}

/// Lets exactly one of several racing callers win.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.withLock { if done { return false }; done = true; return true } }
}
