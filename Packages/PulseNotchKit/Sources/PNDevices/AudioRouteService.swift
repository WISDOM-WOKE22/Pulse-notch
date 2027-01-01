import Foundation
import CoreAudio
import PNCore

/// The current default output device.
public struct AudioOutputInfo: Sendable, Equatable {
    public enum Transport: String, Sendable { case builtIn, bluetooth, airPlay, usb, hdmi, virtual, other }
    public var deviceID: UInt32
    public var name: String
    public var transport: Transport

    public init(deviceID: UInt32, name: String, transport: Transport) {
        self.deviceID = deviceID
        self.name = name
        self.transport = transport
    }

    public var isBluetooth: Bool { transport == .bluetooth }
    public var isAirPlay: Bool { transport == .airPlay }

    public static func transport(fromCoreAudio t: UInt32) -> Transport {
        switch t {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeAirPlay: .airPlay
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .hdmi
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: .virtual
        default: .other
        }
    }
}

/// Pure L15 rules. Ids: `devices.airplay.peek` (3 s banner "Playing on <name>") and
/// `devices.airplay.active` (persistent wings while AirPlay stays the output).
public struct AudioRouteLogic: Sendable {
    public static let peekID = "devices.airplay.peek"
    public static let activeID = "devices.airplay.active"
    public var mode: ActivityMode = .peek
    public var peekSeconds: TimeInterval = 3
    private(set) var current: AudioOutputInfo?
    private var started = false

    public init() {}

    /// First reading at start: no peek, but an AirPlay output already in use gets its wings.
    public mutating func start(_ output: AudioOutputInfo?, at now: Date) -> [ActivityEffect] {
        started = true
        current = output
        guard let o = output, o.isAirPlay, mode.publishes else { return [] }
        return [.upsert(activeActivity(o, at: now))]
    }

    public mutating func outputChanged(_ output: AudioOutputInfo?, at now: Date) -> [ActivityEffect] {
        let previous = current
        current = output
        guard started, previous != output else { return [] }
        var effects: [ActivityEffect] = []
        if previous?.isAirPlay == true && output?.isAirPlay != true {
            effects += [.remove(id: Self.activeID), .remove(id: Self.peekID)]
        }
        guard let o = output, o.isAirPlay, mode.publishes else { return effects }
        if mode.peeks {
            effects.append(.upsert(Activity(
                id: Self.peekID, kind: .connection, category: .devices,
                lifetime: .transient(seconds: peekSeconds), style: .banner,
                content: .init(title: "Playing on \(o.name)", subtitle: "AirPlay", symbol: "airplayaudio",
                               status: .running, meta: ["device": o.name, "transport": o.transport.rawValue]),
                renderer: "airplay.out", startedAt: now)))
        }
        effects.append(.upsert(activeActivity(o, at: now)))
        return effects
    }

    func activeActivity(_ o: AudioOutputInfo, at now: Date) -> Activity {
        Activity(id: Self.activeID, kind: .connection, category: .devices, lifetime: .persistent, style: .wings,
                 content: .init(title: o.name, subtitle: "AirPlay", symbol: "airplayaudio", status: .running,
                                meta: ["device": o.name, "transport": o.transport.rawValue]),
                 renderer: "airplay.compact", startedAt: now)
    }
}

/// Watches the default output device with CoreAudio listeners (public API, no polling).
/// L15 AirPlay out, plus `currentOutput` / `onChange` so the AirPods peek can say
/// "Playing through AirPods Pro" (wire `onChange` to `BluetoothDeviceService.audioOutputChanged`).
@MainActor
public final class AudioRouteService: NotchService {
    public let id = "devices.audioRoute"
    public let category = ActivityCategory.devices

    /// `Settings.liveActivityModes["airplay"]`.
    public var mode: ActivityMode {
        get { logic.mode }
        set { logic.mode = newValue }
    }
    public var onChange: (@MainActor (AudioOutputInfo?) -> Void)?
    public var currentOutput: AudioOutputInfo? { logic.current }
    public var isBluetoothOutput: Bool { logic.current?.isBluetooth ?? false }

    var logic = AudioRouteLogic()
    let runner = EffectRunner()
    private var listener: AudioObjectPropertyListenerBlock?

    public init() {}

    public func start(sink: any ActivitySink) async throws {
        runner.sink = sink
        var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.changed() }
        }
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        guard status == noErr else { throw DeviceServiceError.unavailable("CoreAudio default-output listener failed (\(status))") }
        listener = block
        let output = Self.readDefaultOutput()
        runner.apply(logic.start(output, at: Date()))
        onChange?(output)
    }

    public func stop() async {
        if let block = listener {
            var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        }
        listener = nil
        runner.cancelAll()
    }

    private func changed() {
        let output = Self.readDefaultOutput()
        runner.apply(logic.outputChanged(output, at: Date()))
        onChange?(output)
    }

    // MARK: CoreAudio

    nonisolated static func address(_ selector: AudioObjectPropertySelector,
                                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    nonisolated public static func readDefaultOutput() -> AudioOutputInfo? {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr,
              id != 0 else { return nil }
        return AudioOutputInfo(deviceID: id, name: CoreAudioHelpers.name(of: id) ?? "Output",
                               transport: AudioOutputInfo.transport(fromCoreAudio: CoreAudioHelpers.uint32(id, kAudioDevicePropertyTransportType) ?? 0))
    }
}

enum CoreAudioHelpers {
    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(selector, scope: scope)
        guard AudioObjectHasProperty(object, &addr) else { return nil }
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func int32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Int32? {
        var v: Int32 = 0
        var size = UInt32(MemoryLayout<Int32>.size)
        var addr = address(selector)
        guard AudioObjectHasProperty(object, &addr) else { return nil }
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = address(selector)
        guard AudioObjectHasProperty(object, &addr),
              AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func name(of object: AudioObjectID) -> String? { string(object, kAudioObjectPropertyName) }

    static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                           scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var addr = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
}
