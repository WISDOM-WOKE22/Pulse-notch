import AppKit
import PNCore
import PNDevices
import PNShell

/// Devices & system activities wiring (M3: S34, S35).
@MainActor
final class DevicesController {
    let bluetooth = BluetoothDeviceService()
    let audioRoute = AudioRouteService()
    let capture = CaptureIndicatorService()
    let airDrop = AirDropWatcher()
    let focus = FocusService()
    let lowPower = LowPowerModeService()
}

extension AppDelegate {
    func setUpDevices() {
        let d = devices
        DeviceRenderers.register(in: shared.renderers)
        d.audioRoute.onChange = { [weak self, weak d] out in
            d?.bluetooth.audioOutputChanged(name: out?.name, isBluetooth: out?.isBluetooth ?? false)
            if let out, out.isBluetooth { self?.offerDeviceAccess(for: out.name) }
        }
        d.bluetooth.onIgnore = { [unowned self] address in
            var hidden = settings[Settings.hiddenDevices]
            if !hidden.contains(address) { hidden.append(address); settings[Settings.hiddenDevices] = hidden }
        }
        // Focus also quiets agent peeks (AGENTS.md §7.3).
        agents.alerting.isFocusOn = { [weak d] in d?.focus.isFocused ?? false }
        // Activities › Devices: device peeks become dots during Focus and over full-screen apps.
        store.keepsQuiet = { [weak self, weak d] a in
            guard let self, a.category == .devices, a.id != Self.consentID, a.id != FocusLogic.activityID else { return false }
            if settings[Settings.liveRespectFocus], d?.focus.isFocused == true { return true }
            if !settings[Settings.liveOverFullScreen], let screen = NSScreen.main, FullScreenDetector.isFullScreen(on: screen) { return true }
            return false
        }
        agents.hapticsEnabled = settings[Settings.haptics]
        applyHTTPAPI()
        let http = settings.changes(of: Settings.localHTTPAPI)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in http { self?.applyHTTPAPI() } })
        agents.typeReplies = settings[Settings.typeRepliesInTerminal]
        let typing = settings.changes(of: Settings.typeRepliesInTerminal)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in typing { self?.agents.typeReplies = self?.settings[Settings.typeRepliesInTerminal] ?? false } })
        let remind: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            let m = settings[Settings.remindAfterMinutes]
            agents.remindAfter = m > 0 ? TimeInterval(m * 60) : nil
        }
        remind()
        let retention: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            agents.store.completedRetention = settings[Settings.keepFinishedHours] * 3600
        }
        retention()
        let keep = settings.changes(of: Settings.keepFinishedHours)
        settingsTasks.append(Task { @MainActor in for await _ in keep { retention() } })
        let reminders = settings.changes(of: Settings.remindAfterMinutes)
        settingsTasks.append(Task { @MainActor in for await _ in reminders { remind() } })
        let haptics = settings.changes(of: Settings.haptics)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in haptics { self?.agents.hapticsEnabled = self?.settings[Settings.haptics] ?? false } })
        for s in [d.bluetooth, d.audioRoute, d.capture, d.airDrop, d.focus, d.lowPower] as [any NotchService] { supervisor.register(s) }
        store.registerActionHandler(prefix: Self.consentID) { [unowned self] a, action in
            settings[Settings.deviceAccessAsked] = true
            store.remove(id: Self.consentID)
            guard action.id == "turnOn" else { return }
            settings[Settings.deviceAccessGranted] = true
            // The service sees already-connected devices only during its launch grace (no peek), so
            // greet this one through it once it's tracked: same peek, battery and wing as any connect.
            let name = a.content.meta["name"] ?? ""
            Task { @MainActor in
                for _ in 0..<10 {
                    try? await Task.sleep(for: .milliseconds(600))
                    if d.bluetooth.announce(name: name) { return }
                }
            }
        }
        store.registerActionHandler(prefix: "devices.airdrop") { [weak d] _, action in _ = d?.airDrop.handleAction(action.id) }
        applyDeviceSettings()
        let modes = settings.changes(of: Settings.liveActivityModes)
        let hidden = settings.changes(of: Settings.hiddenDevices)
        let access = settings.changes(of: Settings.deviceAccessGranted)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in access { self?.applyDeviceSettings() } })
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in modes { self?.applyDeviceSettings() } })
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in hidden { self?.applyDeviceSettings() } })
    }

    static let consentID = "devices.consent"

    /// L27: Bluetooth audio connected before device peeks were allowed — ask once, in the island.
    func offerDeviceAccess(for name: String) {
        guard !settings[Settings.deviceAccessGranted], !settings[Settings.deviceAccessAsked] else { return }
        let kind = DeviceClassifier.classify(name: name)
        let what = kind.isAudio ? (kind.art == .genericHeadphones || kind.art == .headphones ? "Headphones" : (kind == .speaker ? "Speaker" : "Earbuds")) : "Bluetooth device"
        store.upsert(Activity(id: Self.consentID, kind: .connection, category: .devices, lifetime: .transient(seconds: 15), style: .banner,
                              content: .init(title: "Show your devices here?", subtitle: "\(what) connected",
                                             meta: ["kind": kind.metaValue, "art": kind.art(name: name).rawValue, "name": name, "count": "1"]),
                              actions: [ActivityAction(id: "notNow", title: "Not now", symbol: "xmark", role: .secondary),
                                        ActivityAction(id: "turnOn", title: "Turn on", symbol: "checkmark", role: .primary)],
                              renderer: "device.consent", startedAt: Date()))
    }

    func applyDeviceSettings() {
        let d = devices
        let modes = settings[Settings.liveActivityModes]
        func mode(_ k: String) -> ActivityMode { modes[k] ?? .peek }
        d.bluetooth.modes = ["airpods": mode("airpods"), "bluetooth": mode("bluetooth")]
        d.bluetooth.hiddenDevices = Set(settings[Settings.hiddenDevices])
        d.audioRoute.mode = mode("airplay")
        d.airDrop.mode = mode("airdrop")
        d.focus.mode = modes["focus"] ?? .silent
        let access = settings[Settings.deviceAccessGranted]
        let on: (ActivityMode) -> Bool = { access && $0 != .off }
        supervisor.setEnabled(on(mode("airpods")) || on(mode("bluetooth")), serviceID: d.bluetooth.id)
        // Audio route stays on when AirPods are on: it feeds "Playing through …".
        supervisor.setEnabled(true, serviceID: d.audioRoute.id)
        supervisor.setEnabled(true, serviceID: d.capture.id)
        supervisor.setEnabled(on(mode("airdrop")), serviceID: d.airDrop.id)
        supervisor.setEnabled(access, serviceID: d.focus.id) // also needed for agent Focus quieting
        supervisor.setEnabled(true, serviceID: d.lowPower.id)
    }
}
