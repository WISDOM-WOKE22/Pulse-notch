import AppKit
import Foundation
import Intents
import PNCore

/// Pure L19 rules. Id `devices.focus` (renderer `focus.changed`, 2 s, meta `focused` = "1"/"0").
public struct FocusLogic: Sendable {
    public static let activityID = "devices.focus"
    public var mode: ActivityMode = .silent
    public var peekSeconds: TimeInterval = 2
    private(set) var isFocused: Bool?

    public init() {}

    /// `nil` = unknown (no change reported). The first known value is the baseline: no peek.
    public mutating func update(_ focused: Bool?, at now: Date) -> [ActivityEffect] {
        guard let focused else { return [] }
        defer { isFocused = focused }
        guard let old = isFocused, old != focused, mode.publishes else { return [] }
        return [.upsert(Activity(
            id: Self.activityID, kind: .connection, category: .devices,
            lifetime: .transient(seconds: peekSeconds), style: .banner,
            content: .init(title: focused ? "Focus on" : "Focus off", symbol: focused ? "moon.fill" : "moon",
                           status: .info, meta: ["focused": focused ? "1" : "0"]),
            renderer: "focus.changed", startedAt: now, showsInPeek: mode.peeks))]
    }
}

/// L19 via `INFocusStatusCenter` (public). It needs the user's authorization and, for a signed
/// build, the Communication Notifications capability; without those it reports `.unavailable`
/// and publishes nothing. There is no change notification on macOS, so it re-reads every
/// `pollInterval` and whenever an app activates (cheap property read).
@MainActor
public final class FocusService: NotchService {
    public enum Availability: Equatable, Sendable { case unknown, available, notDetermined, unavailable(String) }

    public let id = "devices.focus"
    public let category = ActivityCategory.devices

    /// `Settings.liveActivityModes["focus"]` (default silent).
    public var mode: ActivityMode {
        get { logic.mode }
        set { logic.mode = newValue }
    }
    public var pollInterval: TimeInterval = 5
    /// Whether a Focus is on; nil when unknown / unavailable. For other services (Smart Alerting).
    public var isFocused: Bool? { logic.isFocused }
    public private(set) var availability: Availability = .unknown
    public var onChange: (@MainActor (Bool) -> Void)?

    var logic = FocusLogic()
    let runner = EffectRunner()
    private var pollTask: Task<Void, Never>?
    private var activationObserver: (any NSObjectProtocol)?

    public init() {}

    public func start(sink: any ActivitySink) async throws {
        runner.sink = sink
        // INFocusStatusCenter needs a real app bundle with a usage description; outside one
        // (tests, CLI tools) it can abort, so don't touch it.
        guard Bundle.main.bundleIdentifier != nil,
              Bundle.main.object(forInfoDictionaryKey: "NSFocusStatusUsageDescription") != nil else {
            availability = .unavailable("Missing NSFocusStatusUsageDescription or app bundle")
            return
        }
        let center = INFocusStatusCenter.default
        switch center.authorizationStatus {
        case .authorized: availability = .available
        case .notDetermined: availability = .notDetermined
        case .denied: availability = .unavailable("Denied in System Settings › Privacy › Focus"); return
        case .restricted: availability = .unavailable("Restricted"); return
        @unknown default: availability = .unavailable("Unknown authorization status"); return
        }
        if availability == .notDetermined {
            let status = await withCheckedContinuation { (cont: CheckedContinuation<INFocusStatusAuthorizationStatus, Never>) in
                center.requestAuthorization { cont.resume(returning: $0) }
            }
            guard status == .authorized else {
                availability = .unavailable("Not authorized (\(status.rawValue))")
                return
            }
            availability = .available
        }
        _ = logic.update(center.focusStatus.isFocused, at: Date())
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.pollInterval ?? 5))
                self?.poll()
            }
        }
    }

    public func stop() async {
        pollTask?.cancel()
        pollTask = nil
        if let o = activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        activationObserver = nil
        runner.cancelAll()
    }

    private func poll() {
        guard availability == .available else { return }
        let before = logic.isFocused
        let value = INFocusStatusCenter.default.focusStatus.isFocused
        runner.apply(logic.update(value, at: Date()))
        if let value, before != nil, value != before { onChange?(value) }
    }
}
