import Foundation
import CoreAudio
import CoreMediaIO
import PNCore

/// What is capturing right now.
public struct CaptureState: Sendable, Equatable {
    public var camera: Bool
    public var mic: Bool
    /// Bundle ids of other apps using the mic, when CoreAudio reports them (macOS 14.2+).
    public var micApps: [String]

    public init(camera: Bool = false, mic: Bool = false, micApps: [String] = []) {
        self.camera = camera
        self.mic = mic
        self.micApps = micApps
    }

    public var isActive: Bool { camera || mic }
}

/// Pure L21 rules. Ids:
/// - `devices.capture.active`  persistent wings dot while anything captures (renderer `capture.dot`)
/// - `devices.capture.started` 2 s banner when capture starts, or when the camera / mic joins in
///   (renderer `capture.started`)
/// Meta on both: `camera` = "1" and/or `mic` = "1" (absent when off), `apps` = newline-joined
/// bundle ids using the mic (absent when unknown).
public struct CaptureLogic: Sendable {
    public static let activeID = "devices.capture.active"
    public static let startedID = "devices.capture.started"
    public var peekSeconds: TimeInterval = 2
    private(set) var state = CaptureState()
    private var activeSince: Date?

    public init() {}

    public mutating func update(_ new: CaptureState, at now: Date) -> [ActivityEffect] {
        let old = state
        state = new
        guard new != old else { return [] }
        guard new.isActive else {
            activeSince = nil
            return [.remove(id: Self.activeID), .remove(id: Self.startedID)]
        }
        if activeSince == nil { activeSince = now }
        var meta: [String: String] = [:]
        if new.camera { meta["camera"] = "1" }
        if new.mic { meta["mic"] = "1" }
        if !new.micApps.isEmpty { meta["apps"] = new.micApps.joined(separator: "\n") }
        let title = new.camera && new.mic ? "Camera and microphone in use" : new.camera ? "Camera in use" : "Microphone in use"
        let symbol = new.camera ? "video.fill" : "mic.fill"
        var effects: [ActivityEffect] = [.upsert(Activity(
            id: Self.activeID, kind: .connection, category: .devices, lifetime: .persistent, style: .wings,
            // Indicator dot only (L21): green = camera, orange = microphone, like macOS. Never owns the island.
            content: .init(title: title, symbol: symbol, status: new.camera ? .done : .needsInput, meta: meta),
            renderer: "capture.dot", startedAt: activeSince ?? now, updatedAt: now, showsInPeek: false))]
        if (new.camera && !old.camera) || (new.mic && !old.mic) {
            effects.append(.upsert(Activity(
                id: Self.startedID, kind: .connection, category: .devices,
                lifetime: .transient(seconds: peekSeconds), style: .banner,
                content: .init(title: title, symbol: symbol, status: .running, meta: meta),
                renderer: "capture.started", startedAt: now)))
        }
        return effects
    }
}

/// L21: camera via CoreMediaIO `kCMIODevicePropertyDeviceIsRunningSomewhere`, microphone via
/// CoreAudio's per-process `kAudioProcessPropertyIsRunningInput` (excludes PulseNotch itself, e.g.
/// during Shazam), falling back to `kAudioDevicePropertyDeviceIsRunningSomewhere` on input-only
/// devices when the process list isn't available. Listener-driven, no polling. Public API only.
@MainActor
public final class CaptureIndicatorService: NotchService {
    public let id = "devices.capture"
    public let category = ActivityCategory.devices

    public var state: CaptureState { logic.state }

    var logic = CaptureLogic()
    let runner = EffectRunner()
    private var audioBlock: AudioObjectPropertyListenerBlock?
    private var cameraBlock: CMIOObjectPropertyListenerBlock?
    private var audioWatched: [WatchKey: AudioObjectPropertyAddress] = [:]
    private var cameraWatched: [WatchKey: CMIOObjectPropertyAddress] = [:]
    private var running = false
    /// Coalescing: CoreAudio fires bursts (a browser tab opening touches dozens of process objects).
    /// One read per burst, off the main thread; the main thread only registers listeners and applies results.
    private var pending: Task<Void, Never>?
    private var pendingRewatch = false
    static let coalesce: Duration = .milliseconds(200)

    struct WatchKey: Hashable { let object: UInt32; let selector: UInt32 }

    public init() {}

    public func start(sink: any ActivitySink) async throws {
        runner.sink = sink
        running = true
        let listSelectors: Set<UInt32> = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyProcessObjectList]
        audioBlock = { [weak self] count, addresses in
            var structural = false
            for i in 0..<Int(count) where listSelectors.contains(addresses[i].mSelector) { structural = true }
            let rewatch = structural
            MainActor.assumeIsolated { self?.schedule(rewatch: rewatch) }
        }
        cameraBlock = { [weak self] count, addresses in
            var structural = false
            for i in 0..<Int(count) where addresses?[i].mSelector == CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices) { structural = true }
            let rewatch = structural
            MainActor.assumeIsolated { self?.schedule(rewatch: rewatch) }
        }
        await rewatch()
        // The first reading counts as a change, so capture already running at launch shows its dot.
        let state = await Task.detached(priority: .utility) { Self.read() }.value
        runner.apply(logic.update(state, at: Date()))
    }

    public func stop() async {
        running = false
        pending?.cancel()
        pending = nil
        unwatchAll()
        audioBlock = nil
        cameraBlock = nil
        runner.cancelAll()
    }

    private func schedule(rewatch: Bool) {
        guard running else { return }
        pendingRewatch = pendingRewatch || rewatch
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.coalesce)
            guard let self, !Task.isCancelled, self.running else { return }
            let doRewatch = self.pendingRewatch
            self.pendingRewatch = false
            self.pending = nil
            if doRewatch { await self.rewatch() }
            let state = await Task.detached(priority: .utility) { Self.read() }.value
            guard self.running else { return }
            self.runner.apply(self.logic.update(state, at: Date()))
        }
    }

    // MARK: Listeners

    /// Diffs the watched set: only listeners for objects that appeared or vanished are touched,
    /// so re-registering can't feed back into new callbacks.
    private func rewatch() async {
        guard audioBlock != nil, cameraBlock != nil else { return }
        let targets = await Task.detached(priority: .utility) { Self.targets() }.value
        guard running, let audioBlock, let cameraBlock else { return }

        for (key, address) in audioWatched where targets.audio[key] == nil {
            var a = address
            AudioObjectRemovePropertyListenerBlock(key.object, &a, .main, audioBlock)
            audioWatched[key] = nil
        }
        for (key, address) in targets.audio where audioWatched[key] == nil {
            var a = address
            if AudioObjectAddPropertyListenerBlock(key.object, &a, .main, audioBlock) == noErr { audioWatched[key] = address }
        }
        for (key, address) in cameraWatched where targets.camera[key] == nil {
            var a = address
            CMIOObjectRemovePropertyListenerBlock(key.object, &a, .main, cameraBlock)
            cameraWatched[key] = nil
        }
        for (key, address) in targets.camera where cameraWatched[key] == nil {
            var a = address
            if CMIOObjectAddPropertyListenerBlock(key.object, &a, .main, cameraBlock) == noErr { cameraWatched[key] = address }
        }
    }

    nonisolated static func targets() -> (audio: [WatchKey: AudioObjectPropertyAddress], camera: [WatchKey: CMIOObjectPropertyAddress]) {
        var audio: [WatchKey: AudioObjectPropertyAddress] = [:]
        func add(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) {
            audio[WatchKey(object: object, selector: selector)] = CoreAudioHelpers.address(selector)
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        add(system, kAudioHardwarePropertyDevices)
        add(system, kAudioHardwarePropertyProcessObjectList)
        for device in inputDevices() { add(device, kAudioDevicePropertyDeviceIsRunningSomewhere) }
        for process in CoreAudioHelpers.objectList(system, kAudioHardwarePropertyProcessObjectList) {
            add(process, kAudioProcessPropertyIsRunningInput)
        }
        var camera: [WatchKey: CMIOObjectPropertyAddress] = [:]
        let devSel = CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices)
        camera[WatchKey(object: CMIOObjectID(kCMIOObjectSystemObject), selector: devSel)] = cmioAddress(devSel)
        let runSel = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        for device in cameraDevices() { camera[WatchKey(object: device, selector: runSel)] = cmioAddress(runSel) }
        return (audio, camera)
    }

    private func unwatchAll() {
        if let audioBlock {
            for (key, address) in audioWatched {
                var a = address
                AudioObjectRemovePropertyListenerBlock(key.object, &a, .main, audioBlock)
            }
        }
        if let cameraBlock {
            for (key, address) in cameraWatched {
                var a = address
                CMIOObjectRemovePropertyListenerBlock(key.object, &a, .main, cameraBlock)
            }
        }
        audioWatched = [:]
        cameraWatched = [:]
    }

    // MARK: Reading

    nonisolated public static func read() -> CaptureState {
        let mic = readMic()
        return CaptureState(camera: cameraRunning(), mic: mic.active, micApps: mic.apps)
    }

    nonisolated static func readMic() -> (active: Bool, apps: [String]) {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let processes = CoreAudioHelpers.objectList(system, kAudioHardwarePropertyProcessObjectList)
        if !processes.isEmpty {
            let me = ProcessInfo.processInfo.processIdentifier
            var apps: [String] = []
            var active = false
            for p in processes where (CoreAudioHelpers.uint32(p, kAudioProcessPropertyIsRunningInput) ?? 0) != 0 {
                if CoreAudioHelpers.int32(p, kAudioProcessPropertyPID) == me { continue }
                active = true
                if let bundle = CoreAudioHelpers.string(p, kAudioProcessPropertyBundleID), !bundle.isEmpty,
                   !apps.contains(bundle) { apps.append(bundle) }
            }
            return (active, apps)
        }
        // Fallback: input-only devices (a headset's "running" may just be playback).
        let active = inputDevices().contains { device in
            hasStreams(device, scope: kAudioObjectPropertyScopeOutput) == false
                && (CoreAudioHelpers.uint32(device, kAudioDevicePropertyDeviceIsRunningSomewhere) ?? 0) != 0
        }
        return (active, [])
    }

    nonisolated static func inputDevices() -> [AudioObjectID] {
        CoreAudioHelpers.objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
            .filter { hasStreams($0, scope: kAudioObjectPropertyScopeInput) }
    }

    nonisolated static func hasStreams(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var addr = CoreAudioHelpers.address(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr && size > 0
    }

    nonisolated static func cmioAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector,
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    nonisolated static func cameraDevices() -> [CMIOObjectID] {
        var addr = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        var ids = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    nonisolated static func cameraRunning() -> Bool {
        cameraDevices().contains { device in
            var addr = cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
            guard CMIOObjectHasProperty(device, &addr) else { return false }
            var value: UInt32 = 0
            var used: UInt32 = 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            return CMIOObjectGetPropertyData(device, &addr, 0, nil, size, &used, &value) == noErr && value != 0
        }
    }
}
