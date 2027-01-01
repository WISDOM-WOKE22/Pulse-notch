import AppKit
import CoreAudio
import Darwin

/// "Something is playing" from any app, with no permission (Figma Music › Any Media, rule 4):
/// CoreAudio's process objects (macOS 14.2+) say which processes are sending audio to an output.
/// That gives the app (Safari, Chrome, the Prime Video app, VLC, IINA…), not the title — titles come
/// from the helper, the app's scripting or the browser (opt-in) on top of this.
///
/// Polls about once a second while running; the work is a handful of property reads.
@MainActor
public final class AudioOutputReader {
    public struct App: Equatable, Sendable {
        public var bundleID: String
        public var name: String
    }

    /// Called with the apps whose sound has settled (see `AudioOutputTracker`).
    public var onChange: ((AudioOutputTracker.Snapshot) -> Void)?
    private var tracker = AudioOutputTracker()
    private var timer: Timer?
    private var names: [String: String] = [:]

    public init() {}

    public func start() {
        guard timer == nil else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func name(of bundleID: String) -> String { names[bundleID] ?? bundleID }

    private func poll() {
        let apps = Self.appsSendingAudio()
        for a in apps { names[a.bundleID] = a.name }
        if let snap = tracker.update(outputting: Set(apps.map(\.bundleID)), at: Date()) { onChange?(snap) }
    }

    // MARK: CoreAudio

    /// Apps (not their helper processes) currently sending audio to an output device.
    static func appsSendingAudio() -> [App] {
        var seen = Set<String>()
        var out: [App] = []
        for object in processObjects() where isRunningOutput(object) {
            guard let pid = pid(of: object), pid != getpid(),
                  let app = owningApp(pid: pid, bundleID: bundleID(of: object)),
                  !ignored.contains(app.bundleID), seen.insert(app.bundleID).inserted else { continue }
            out.append(app)
        }
        return out
    }

    /// Calls, system sounds and assistants aren't "media".
    static let ignored: Set<String> = [
        "com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap",
        "com.hnc.Discord", "com.apple.Siri", "com.apple.notificationcenterui", "com.apple.UserNotificationCenter",
        "com.apple.systemuiserver", "com.apple.controlcenter", "com.apple.loginwindow", "com.apple.dock",
        "com.apple.VoiceOver", "com.apple.ScreenSharing", "com.apple.TextInputMenuAgent",
    ]

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func processObjects() -> [AudioObjectID] {
        var addr = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func isRunningOutput(_ object: AudioObjectID) -> Bool {
        var addr = address(kAudioProcessPropertyIsRunningOutput)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func pid(of object: AudioObjectID) -> pid_t? {
        var addr = address(kAudioProcessPropertyPID)
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func bundleID(of object: AudioObjectID) -> String? {
        var addr = address(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr, let s = value?.takeRetainedValue() else { return nil }
        let id = s as String
        return id.isEmpty ? nil : id
    }

    // MARK: Which app

    /// The user-facing app behind a process: itself if it's a regular app, else the app responsible
    /// for it (Safari for its WebKit processes, Chrome for its helpers), else a bundle-id prefix match.
    static func owningApp(pid: pid_t, bundleID: String?) -> App? {
        func regular(_ p: pid_t) -> App? {
            guard let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular,
                  let id = app.bundleIdentifier else { return nil }
            return App(bundleID: id, name: app.localizedName ?? id)
        }
        if let app = regular(pid) { return app }
        if let responsible = responsiblePID(pid), responsible != pid, let app = regular(responsible) { return app }
        if let id = bundleID {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                if let appID = app.bundleIdentifier, id.hasPrefix(appID + ".") {
                    return App(bundleID: appID, name: app.localizedName ?? appID)
                }
            }
        }
        return nil
    }

    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    private static let responsibleFn: ResponsibleFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    /// Private libquarantine call (looked up at runtime; nil if it ever disappears).
    private static func responsiblePID(_ pid: pid_t) -> pid_t? {
        guard let fn = responsibleFn else { return nil }
        let r = fn(pid)
        return r > 0 ? r : nil
    }
}

/// Turns raw "who is sending audio" samples into steady playing / paused / gone states:
/// sound must last 2 s before an app counts as playing (UI sounds don't), 3 s of silence makes it
/// paused (buffering, a pause between videos), and 5 min of silence removes it.
public struct AudioOutputTracker: Sendable {
    public struct Snapshot: Equatable, Sendable {
        public var playing: Set<String>
        public var paused: Set<String>
    }

    static let settle: TimeInterval = 2
    static let pauseAfter: TimeInterval = 3
    static let removeAfter: TimeInterval = 5 * 60

    private var firstHeard: [String: Date] = [:]
    private var lastHeard: [String: Date] = [:]
    private var shown: Set<String> = []
    private var last = Snapshot(playing: [], paused: [])

    public init() {}

    /// Returns a snapshot when something changed.
    public mutating func update(outputting: Set<String>, at now: Date) -> Snapshot? {
        for id in outputting {
            if firstHeard[id] == nil || now.timeIntervalSince(lastHeard[id] ?? .distantPast) > Self.pauseAfter { firstHeard[id] = now }
            lastHeard[id] = now
        }
        var playing = Set<String>(), paused = Set<String>()
        for (id, heard) in lastHeard {
            let silent = now.timeIntervalSince(heard)
            if silent >= Self.removeAfter {
                lastHeard[id] = nil; firstHeard[id] = nil; shown.remove(id)
            } else if silent < Self.pauseAfter {
                // Settled = sound heard over at least 2 s (not merely 2 s since a blip).
                if shown.contains(id) || heard.timeIntervalSince(firstHeard[id] ?? heard) >= Self.settle { playing.insert(id); shown.insert(id) }
            } else if shown.contains(id) {
                paused.insert(id)
            }
        }
        let snap = Snapshot(playing: playing, paused: paused)
        guard snap != last else { return nil }
        last = snap
        return snap
    }
}
