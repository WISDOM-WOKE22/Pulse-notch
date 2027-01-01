import AppKit
import CoreAudio
import AudioToolbox
import PNCore

/// Default output device volume and mute through CoreAudio listeners (FEATURES F4).
/// Catches keys, AirPods, Control Center and apps alike.
@MainActor
public final class VolumeService: NotchService {
    public let id = "system.volume"
    public let category = ActivityCategory.batteryAndHUDs
    /// Volume and brightness share one id: the newest change replaces the HUD instead of queueing.
    public static let activityID = "system.feedback"

    public var hudStyle: HUDStyle = .bar
    private weak var sink: (any ActivitySink)?
    private var device: AudioObjectID = 0
    private var lastLevel: Float?
    private var lastMuted: Bool?
    private var nudge = 0
    private let queue = DispatchQueue.main
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?

    public init() {}

    // MARK: Lifecycle

    public func start(sink: any ActivitySink) async throws {
        self.sink = sink
        var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.defaultDeviceChanged() }
        }
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block)
        guard status == noErr else { throw ServiceError.unavailable("CoreAudio listener failed (\(status))") }
        defaultDeviceListener = block
        attach(to: Self.defaultOutputDevice(), announce: false)
    }

    public func stop() async {
        detach()
        if let block = defaultDeviceListener {
            var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block)
        }
        defaultDeviceListener = nil
    }

    private func attach(to newDevice: AudioObjectID, announce: Bool) {
        detach()
        device = newDevice
        guard device != 0 else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.levelChanged() }
        }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = Self.address(selector, scope: kAudioDevicePropertyScopeOutput)
            AudioObjectAddPropertyListenerBlock(device, &addr, queue, block)
        }
        deviceListener = block
        lastLevel = volume
        lastMuted = isMuted
        if announce, let name = Self.name(of: device) { show(device: name) }
    }

    private func detach() {
        guard device != 0, let block = deviceListener else { return }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = Self.address(selector, scope: kAudioDevicePropertyScopeOutput)
            AudioObjectRemovePropertyListenerBlock(device, &addr, queue, block)
        }
        deviceListener = nil
    }

    private func defaultDeviceChanged() { attach(to: Self.defaultOutputDevice(), announce: true) }

    private func levelChanged() {
        let level = volume, muted = isMuted
        guard level != lastLevel || muted != lastMuted else { return }
        lastLevel = level
        lastMuted = muted
        show()
    }

    // MARK: Reading & writing

    public var volume: Float? { Self.getFloat(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) }
    public var isMuted: Bool { (Self.getUInt32(device, kAudioDevicePropertyMute) ?? 0) != 0 }
    public var canSetVolume: Bool { Self.isSettable(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) }

    public func setVolume(_ value: Float) {
        var v = max(0, min(1, value))
        var addr = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float>.size), &v)
        if isMuted && v > 0 { setMuted(false) }
    }

    public func setMuted(_ muted: Bool) {
        var m: UInt32 = muted ? 1 : 0
        var addr = Self.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    /// Applies a volume key (used when the system HUD is suppressed). Steps match macOS: 1/16,
    /// or 1/64 with Option+Shift (F4). At 0 % or 100 % the HUD does an edge bounce.
    public func handleKey(_ key: MediaKey, fine: Bool) {
        let step: Float = fine ? 1 / 64 : 1 / 16
        let current = volume ?? 0
        switch key {
        case .mute:
            setMuted(!isMuted)
        case .soundUp:
            if current >= 1 && !isMuted { bounce(); return }
            setVolume(Self.snap(current + step, step: step))
        case .soundDown:
            if current <= 0 { bounce(); return }
            setVolume(Self.snap(current - step, step: step))
        default: return
        }
    }

    /// Rounds to the step grid so repeated presses land exactly on macOS's 16 (or 64) levels.
    nonisolated public static func snap(_ value: Float, step: Float) -> Float {
        max(0, min(1, (value / step).rounded() * step))
    }

    private func bounce() {
        nudge += 1
        show()
    }

    // MARK: HUD

    nonisolated public static func symbol(level: Float, muted: Bool) -> String {
        if muted || level <= 0 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func show(device name: String? = nil) {
        let level = isMuted ? 0 : (volume ?? 0)
        var meta = ["hud": "volume", "nudge": String(nudge), "style": hudStyle.rawValue]
        if let name { meta["device"] = name }
        sink?.upsert(Activity(
            id: Self.activityID, kind: .systemFeedback, category: category,
            lifetime: .transient(seconds: name == nil ? 1.5 : 1.0),
            content: .init(title: name ?? "Volume", symbol: Self.symbol(level: level, muted: isMuted), status: .info,
                           progress: Double(level), trailing: "\(Int((level * 100).rounded()))%", meta: meta),
            renderer: "hud", startedAt: Date()))
    }

    // MARK: CoreAudio helpers

    nonisolated static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    nonisolated static func defaultOutputDevice() -> AudioObjectID {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    nonisolated static func getFloat(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Float? {
        guard device != 0 else { return nil }
        var v: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        var addr = address(selector, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    nonisolated static func getUInt32(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        guard device != 0 else { return nil }
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(selector, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    nonisolated static func isSettable(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var settable: DarwinBoolean = false
        var addr = address(selector, scope: kAudioDevicePropertyScopeOutput)
        return AudioObjectIsPropertySettable(device, &addr, &settable) == noErr && settable.boolValue
    }

    nonisolated static func name(of device: AudioObjectID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = address(kAudioObjectPropertyName, scope: kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}
