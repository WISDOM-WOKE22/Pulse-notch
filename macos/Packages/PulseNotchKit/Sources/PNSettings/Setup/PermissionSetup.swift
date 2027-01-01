import AppKit
import ApplicationServices
import CoreBluetooth
import EventKit
import Intents
import PNCore

// One-time permission set-up (F8 onboarding step 3, Figma › Settings v2 · 10/10b/10c).
//
// Rules:
// - Reading a status never prompts. Only `PermissionSetup.run()` (the user pressed "Allow all")
//   and a single row's "Allow" raise system prompts, one at a time.
// - Only permissions for features that are on are listed.
// - A launch never asks: macOS remembers each answer for as long as the app keeps the same
//   signature (see macos/README: stable signing).

public enum PermissionKind: String, CaseIterable, Sendable, Identifiable {
    case accessibility, bluetooth, downloads, calendars, focus, automation
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .bluetooth: "Bluetooth"
        case .downloads: "Downloads folder"
        case .calendars: "Calendars"
        case .focus: "Focus"
        case .automation: "Automation"
        }
    }

    var reason: String {
        switch self {
        case .accessibility: "Volume and brightness HUD, media keys, Esc to close"
        case .bluetooth: "AirPods and device batteries"
        case .downloads: "Show files you receive by AirDrop"
        case .calendars: "Your next meeting and its Join button"
        case .focus: "Stay quiet while a Focus is on"
        case .automation: "Music controls and Jump to terminal. macOS asks the first time each app is used."
        }
    }

    /// Order the prompts come in: in-app dialogs first, then the one that needs System Settings,
    /// so the user leaves PulseNotch only once.
    static let requestOrder: [PermissionKind] = [.bluetooth, .downloads, .calendars, .focus, .accessibility]

    /// Automation is asked by macOS per app, the first time PulseNotch talks to it, so it can't
    /// be requested ahead of time: the row only explains it.
    var canRequest: Bool { self != .automation }
}

public enum PermissionState: Sendable, Equatable {
    case notAsked, waiting, allowed, denied, whenUsed
}

/// Which permissions the features that are on need. Pure, so it's unit-tested.
@MainActor
public enum PermissionNeeds {
    public static func needed(in store: SettingsStore) -> [PermissionKind] {
        let modes = store[Settings.liveActivityModes]
        func on(_ k: String, _ fallback: ActivityMode = .peek) -> Bool { (modes[k] ?? fallback) != .off }
        let disabled = Set(store[Settings.disabledCategories])
        var out: [PermissionKind] = []
        if store[Settings.suppressSystemHUD] || store[Settings.escClosesIsland] { out.append(.accessibility) }
        if !disabled.contains(.devices) {
            if on("airpods") || on("bluetooth") { out.append(.bluetooth) }
            if on("airdrop") { out.append(.downloads) }
        }
        if !disabled.contains(.calendar) { out.append(.calendars) }
        if store[Settings.liveRespectFocus] || store[Settings.respectFocus] || on("focus", .silent) { out.append(.focus) }
        out.append(.automation)
        return out
    }
}

/// Reads and requests each permission.
@MainActor
enum PermissionProbe {
    static let eventStore = EKEventStore()
    static func state(_ kind: PermissionKind, downloadsAsked: Bool) -> PermissionState {
        switch kind {
        case .accessibility:
            return AXIsProcessTrusted() ? .allowed : .notAsked
        case .bluetooth:
            switch CBManager.authorization {
            case .allowedAlways: return .allowed
            case .denied, .restricted: return .denied
            default: return .notAsked
            }
        case .calendars:
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: return .allowed
            case .denied, .restricted, .writeOnly: return .denied
            default: return .notAsked
            }
        case .focus:
            guard focusAvailable else { return .denied }
            switch INFocusStatusCenter.default.authorizationStatus {
            case .authorized: return .allowed
            case .denied, .restricted: return .denied
            default: return .notAsked
            }
        case .downloads:
            // There's no way to read this status without asking, so only look once we've asked.
            guard downloadsAsked else { return .notAsked }
            return canReadDownloads() ? .allowed : .denied
        case .automation:
            return .whenUsed
        }
    }

    /// Focus needs a real app bundle with a usage description (tests and CLI tools have neither).
    static var focusAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.object(forInfoDictionaryKey: "NSFocusStatusUsageDescription") != nil
    }

    nonisolated static func canReadDownloads() -> Bool {
        guard let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return false }
        return (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil
    }

    /// Asks for one permission and waits for the answer.
    static func request(_ kind: PermissionKind, stop: @escaping @MainActor () -> Bool = { false }) async -> PermissionState {
        switch kind {
        case .bluetooth:
            guard CBManager.authorization == .notDetermined else { return state(.bluetooth, downloadsAsked: true) }
            await BluetoothAsker().ask()
            return state(.bluetooth, downloadsAsked: true)
        case .calendars:
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                // The store must outlive the request: a temporary one can be freed before macOS answers.
                do { _ = try await eventStore.requestFullAccessToEvents() } catch {
                    Log.core.error("Calendar access request failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            return state(.calendars, downloadsAsked: true)
        case .focus:
            guard focusAvailable else { return .denied }
            if INFocusStatusCenter.default.authorizationStatus == .notDetermined {
                _ = await withCheckedContinuation { (c: CheckedContinuation<INFocusStatusAuthorizationStatus, Never>) in
                    INFocusStatusCenter.default.requestAuthorization { c.resume(returning: $0) }
                }
            }
            return state(.focus, downloadsAsked: true)
        case .downloads:
            // Reading the folder is what makes macOS ask; it waits for the answer off the main thread.
            let ok = await Task.detached { canReadDownloads() }.value
            return ok ? .allowed : .denied
        case .accessibility:
            if AXIsProcessTrusted() { return .allowed }
            // Adds PulseNotch to the Accessibility list and shows the system dialog with
            // "Open System Settings". Then wait for the switch (up to 3 minutes).
            let key = "AXTrustedCheckOptionPrompt" as CFString
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            for _ in 0..<360 {
                if AXIsProcessTrusted() { return .allowed }
                try? await Task.sleep(for: .milliseconds(500))
                if stop() || Task.isCancelled { break }
            }
            return AXIsProcessTrusted() ? .allowed : .notAsked
        case .automation:
            return .whenUsed
        }
    }
}

/// Creating a central manager is what makes macOS show the Bluetooth prompt; the delegate hears
/// back once the user answered.
@MainActor
private final class BluetoothAsker: NSObject, @preconcurrency CBCentralManagerDelegate {
    private var manager: CBCentralManager?
    private var done: CheckedContinuation<Void, Never>?

    func ask() async {
        await withCheckedContinuation { c in
            done = c
            manager = CBCentralManager(delegate: self, queue: .main)
        }
        manager = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard CBManager.authorization != .notDetermined else { return }
        done?.resume(); done = nil
    }
}

/// The state behind the set-up window.
@MainActor
@Observable
public final class PermissionSetup {
    public enum Phase: Equatable { case ready, running(PermissionKind), done }

    public private(set) var kinds: [PermissionKind] = []
    public private(set) var states: [PermissionKind: PermissionState] = [:]
    public private(set) var phase: Phase = .ready
    private let store: SettingsStore
    private var task: Task<Void, Never>?
    private var skipCurrent = false
    /// Called after the user finished, so the app can start what was just allowed.
    public var onChange: () -> Void = {}
    /// Reads a status without prompting, and asks for one. Replaced in tests so they never raise
    /// real macOS prompts.
    typealias StateReader = @MainActor (PermissionKind, _ downloadsAsked: Bool) -> PermissionState
    typealias Requester = @MainActor (PermissionKind, _ stop: @escaping @MainActor () -> Bool) async -> PermissionState
    private let readState: StateReader
    private let request: Requester

    public convenience init(store: SettingsStore) {
        self.init(store: store, readState: { PermissionProbe.state($0, downloadsAsked: $1) },
                  request: { await PermissionProbe.request($0, stop: $1) })
    }

    init(store: SettingsStore, readState: @escaping StateReader, request: @escaping Requester) {
        self.store = store
        self.readState = readState
        self.request = request
        refresh()
    }

    public func refresh() {
        kinds = PermissionNeeds.needed(in: store)
        let asked = store[Settings.downloadsAsked]
        for k in kinds where phase != .running(k) { states[k] = readState(k, asked) }
    }

    /// Permissions still to ask for.
    public var pending: [PermissionKind] {
        PermissionKind.requestOrder.filter { kinds.contains($0) && states[$0] == .notAsked }
    }

    /// Everything that can be asked for is answered (allowed or turned down in System Settings).
    public var nothingToAsk: Bool { pending.isEmpty }

    public var progress: (done: Int, total: Int) {
        let askable = kinds.filter(\.canRequest)
        return (askable.filter { states[$0] == .allowed }.count, askable.count)
    }

    /// "Allow all": asks for each missing permission in turn.
    public func run() {
        guard task == nil else { return }
        // Pressing "Allow all" is the user agreeing to device activities (Bluetooth, AirDrop, Focus).
        store[Settings.deviceAccessGranted] = true
        task = Task { [weak self] in
            guard let self else { return }
            for kind in pending {
                phase = .running(kind)
                states[kind] = .waiting
                skipCurrent = false
                if kind == .downloads { store[Settings.downloadsAsked] = true }
                let result = await request(kind) { [weak self] in self?.skipCurrent ?? true }
                states[kind] = skipCurrent ? .notAsked : result
                if Task.isCancelled { break }
            }
            task = nil
            if !Task.isCancelled { finish() }
        }
    }

    /// Stops waiting for Accessibility ("Skip this one"); the rest carries on.
    public func skip() {
        guard case .running(.accessibility) = phase else { return }
        skipCurrent = true
    }

    /// "Later" or closing the window: never shown by itself again.
    public func finish() {
        task?.cancel()
        task = nil
        skipCurrent = true
        store[Settings.permissionsSetupShown] = true
        phase = .done
        refresh()
        onChange()
    }
}
