import AppKit
import ApplicationServices
import SwiftUI
import PNCore
import PNDesign
import PNShell
import PNSystem
import PNTestSupport
import PNAgents
import PNCommands
import PNMedia
import PNDevices
import PNSettings
import PNCalendar
import Carbon.HIToolbox

/// Entry point. PulseNotch is a menu-bar agent (LSUIElement): no Dock icon, no main window.
@main
struct PulseNotchMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = SettingsStore()
    lazy var store = NotchStateStore(config: settings.arbiterConfig)
    lazy var supervisor = ServiceSupervisor(sink: store)
    let shared = IslandShared()
    lazy var island = IslandController(store: store, shared: shared, options: islandOptions())

    let battery = BatteryService()
    let volume = VolumeService()
    let brightness = BrightnessService()
    let mediaKeys = MediaKeyTap()
    lazy var agentHub = AgentHub()
    lazy var agents = AgentsService(hub: agentHub)
    var httpAPI: LocalHTTPAPI?
    let agentsUI = AgentsUIState()
    let commands = CommandWatcher()
    let media = MediaController()
    let devices = DevicesController()
    let calendar = CalendarService()
    var hotKeys: [HotKey] = []
    /// Shortcuts recorded in Settings › Keyboard & Shortcuts.
    var globalShortcuts: [HotKey] = []
    lazy var settingsWindow: SettingsWindowController = makeSettingsWindow()
    lazy var setupWindow: SetupWindowController = makeSetupWindow()

    private(set) var menuBar: MenuBarController?
    var settingsTasks: [Task<Void, Never>] = []
    private var trustPoll: Task<Void, Never>?
    /// Last seen value of "hide the macOS HUD", to prompt only when the user switches it on.
    private var hudSuppressionWasOn: Bool?
    private var galleryWindow: NSWindow?
    private var sounds: AlertSoundPlayer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.core.info("PulseNotch \(Bundle.main.shortVersion, privacy: .public) launching")
        SystemRenderers.register(in: shared.renderers)
        AgentRenderers.register(in: shared.renderers)
        CommandWatcher.register(in: shared.renderers)
        shared.modules = Modules.make(store: store, shared: shared, agents: agents, agentsUI: agentsUI, commands: commands,
                                       media: media, settings: settings, volume: volumeControl, calendar: calendar)
        shared.strip = Modules.strip(store: store, island: island, agents: agents, agentsUI: agentsUI, media: media)
        registerActions()
        island.quickMenu = { [unowned self] in QuickMenu.island(app: self) }
        island.onVolumeScroll = { [unowned self] step in volume.handleKey(step > 0 ? .soundUp : .soundDown, fine: false) }
        island.start()
        sounds = AlertSoundPlayer(store: store, settings: settings)

        supervisor.register(battery)
        supervisor.register(volume)
        supervisor.register(brightness)
        setUpAgents()
        setUpMedia()
        setUpDevices()
        setUpCalendar()
        mediaKeys.onKey = { [weak self] key, fine in self?.handleMediaKey(key, fine: fine) }
        mediaKeys.onGiveUp = { [weak self] in
            Log.system.error("Media-key tap kept being disabled by macOS; HUD suppression turned off")
            self?.settings[Settings.suppressSystemHUD] = false
        }

        menuBar = MenuBarController(app: self)
        settings[Settings.decisionTimeoutSeconds] = Int(agentHub.modes.decisionTimeout)
        applyShortcuts()
        observeSettings()
        observeMediaSettings()
        applyAccessibilityOptions()

        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyAccessibilityOptions() } }
        showPermissionSetupIfNeeded()
    }

    /// Opening the app again (Finder, Spotlight) shows Settings: the way back in when the menu bar
    /// icon is hidden (SETTINGS §8 Q2).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        agentHub.stop()
        mediaKeys.stop()
        supervisor.stopAll()
        island.stop()
    }

    // MARK: Settings → island and services

    func islandOptions() -> IslandController.Options {
        var o = IslandController.Options()
        o.display = settings[Settings.display]
        o.noNotch = settings[Settings.noNotchBehavior]
        o.hideInFullScreen = settings[Settings.hideInFullScreen]
        o.openTrigger = settings[Settings.openTrigger]
        o.hoverShows = settings[Settings.hoverShows]
        o.hoverDelay = .milliseconds(settings[Settings.hoverDelayMs])
        o.closeDelay = .milliseconds(settings[Settings.closeDelayMs])
        o.prePulse = settings[Settings.hoverPrePulse]
        o.openPeekOnHover = settings[Settings.openPeekOnHover]
        o.swipeToOpenClose = settings[Settings.swipeToOpenClose]
        o.swipeSideways = settings[Settings.swipeToSkipTracks]
        o.twoFingerQuickMenu = settings[Settings.twoFingerQuickMenu]
        o.scrollForVolume = settings[Settings.scrollForVolume]
        o.escCloses = settings[Settings.escClosesIsland]
        o.hideFromCaptures = settings[Settings.hideWhileSharing]
        return o
    }

    private func applyAppearance() {
        shared.textScale = settings[Settings.textScale]
        shared.dimensions = settings.islandDimensions
        shared.style = settings[Settings.islandStyle]
        shared.accent = settings[Settings.accent] == .multicolor ? nil : PN.accent(settings[Settings.accent])
        shared.roundness = settings[Settings.cornerRoundness]
        shared.shadow = settings[Settings.islandShadow]
        shared.attentionGlow = settings[Settings.attentionEdgeGlow]
        shared.showIdlePill = settings[Settings.alwaysShowPill]
        shared.motion = PNMotion.resolve(style: settings[Settings.motionStyle], speed: settings[Settings.animationSpeed],
                                         followReduceMotion: settings[Settings.followReduceMotion],
                                         systemReduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func applyAccessibilityOptions() {
        shared.reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        shared.increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        applyAppearance()
    }

    private func applyServices() {
        let hudStyle = settings[Settings.hudStyle]
        volume.hudStyle = hudStyle
        brightness.hudStyle = hudStyle
        battery.visibility = settings[Settings.batteryVisibility]
        battery.keepsCharging = settings[Settings.keepCharging]
        battery.logic.lowPercent = settings[Settings.batteryLowPercent]
        battery.logic.criticalPercent = settings[Settings.batteryCriticalPercent]
        battery.logic.fullNotice = settings[Settings.fullyChargedNotice]
        supervisor.setEnabled(true, serviceID: battery.id)
        supervisor.setEnabled(settings[Settings.volumeHUD], serviceID: volume.id)
        supervisor.setEnabled(settings[Settings.brightnessHUD] && BrightnessService.isAvailable, serviceID: brightness.id)
        applyHUDSuppression()
    }

    /// F4: suppression needs Accessibility. Ask only when the user turns it on, then start the tap
    /// as soon as permission is granted.
    ///
    /// A launch or an unrelated settings change never prompts: only switching the setting on does
    /// (the one-time set-up asks for Accessibility otherwise).
    func applyHUDSuppression() {
        let on = settings[Settings.suppressSystemHUD]
        let justTurnedOn = hudSuppressionWasOn == false && on
        hudSuppressionWasOn = on
        trustPoll?.cancel()
        guard on else { mediaKeys.stop(); return }
        // Illumination keys only when the backlight API works, so they're never swallowed for nothing.
        if KeyboardBacklight.isAvailable { mediaKeys.handled.formUnion([.illuminationUp, .illuminationDown]) }
        if mediaKeys.start() { return }
        guard justTurnedOn else { return }
        MediaKeyTapProbe.requestTrust()
        trustPoll = Task { [weak self] in
            for _ in 0..<120 { // wait up to 2 minutes for the user to grant it
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if AXIsProcessTrusted(), self.mediaKeys.start() { return }
            }
        }
    }

    private func handleMediaKey(_ key: MediaKey, fine: Bool) {
        switch key {
        case .soundUp, .soundDown, .mute: volume.handleKey(key, fine: fine)
        case .brightnessUp, .brightnessDown: brightness.handleKey(key, fine: fine)
        case .illuminationUp, .illuminationDown:
            if settings[Settings.keyboardBacklightHUD] { brightness.handleKeyboardKey(key, fine: fine) }
        case .play, .next, .previous: break
        }
    }

    /// Settings apply at once, no Save (SETTINGS.md §1).
    private func observeSettings() {
        func watch<V: SettingValue>(_ key: SettingKey<V>, _ apply: @escaping @MainActor () -> Void) {
            let stream = settings.changes(of: key)
            settingsTasks.append(Task { @MainActor in for await _ in stream { apply() } })
        }
        let islandOpts: @MainActor () -> Void = { [weak self] in self.map { $0.island.update($0.islandOptions()) } }
        for key in [Settings.hideInFullScreen, Settings.hoverPrePulse, Settings.openPeekOnHover, Settings.swipeToOpenClose,
                    Settings.swipeToSkipTracks, Settings.twoFingerQuickMenu, Settings.scrollForVolume, Settings.escClosesIsland, Settings.hideWhileSharing] { watch(key, islandOpts) }
        watch(Settings.display, islandOpts); watch(Settings.noNotchBehavior, islandOpts)
        watch(Settings.hoverShows, islandOpts)
        watch(Settings.openTrigger, islandOpts); watch(Settings.hoverDelayMs, islandOpts)
        watch(Settings.closeDelayMs, islandOpts)
        let size: @MainActor () -> Void = { [weak self] in
            guard let self, self.shared.dimensions != self.settings.islandDimensions else { return }
            self.shared.dimensions = self.settings.islandDimensions
            self.island.previewSize()
        }
        watch(Settings.islandSize, size); watch(Settings.islandWidth, size); watch(Settings.islandHeight, size)

        let appearance: @MainActor () -> Void = { [weak self] in self?.applyAppearance() }
        watch(Settings.textScale, appearance); watch(Settings.islandStyle, appearance)
        watch(Settings.accent, appearance); watch(Settings.cornerRoundness, appearance)
        watch(Settings.motionStyle, appearance); watch(Settings.animationSpeed, appearance)
        for key in [Settings.followReduceMotion, Settings.islandShadow, Settings.attentionEdgeGlow, Settings.alwaysShowPill] {
            watch(key, appearance)
        }

        let arbiter: @MainActor () -> Void = { [weak self] in self.map { $0.store.config = $0.settings.arbiterConfig } }
        watch(Settings.priorityOrder, arbiter); watch(Settings.disabledCategories, arbiter); watch(Settings.pausedUntil, arbiter)
        watch(Settings.companionBubble, arbiter); watch(Settings.preferMusicInBubble, arbiter)
        store.peekScale = settings[Settings.peekDuration].scale
        watch(Settings.peekDuration) { [weak self] in self.map { $0.store.peekScale = $0.settings[Settings.peekDuration].scale } }
        watch(Settings.presenting) { [weak self] in self.map { $0.store.isPresenting = $0.settings[Settings.presenting] } }

        let services: @MainActor () -> Void = { [weak self] in self?.applyServices() }
        for key in [Settings.volumeHUD, Settings.brightnessHUD, Settings.suppressSystemHUD, Settings.fullyChargedNotice] {
            watch(key, services)
        }
        watch(Settings.hudStyle, services); watch(Settings.batteryVisibility, services); watch(Settings.keepCharging, services)
        watch(Settings.batteryLowPercent, services); watch(Settings.batteryCriticalPercent, services)
        watch(Settings.shortcuts) { [weak self] in self?.applyShortcuts() }
        let alerting: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.agents.alerting.quietWhenFrontmost = self.settings[Settings.quietWhenFrontmost]
            self.agents.alerting.respectFocus = self.settings[Settings.respectFocus]
        }
        watch(Settings.quietWhenFrontmost, alerting); watch(Settings.respectFocus, alerting)
        watch(Settings.showMenuBarIcon) { [weak self] in self.map { $0.menuBar?.setVisible($0.settings[Settings.showMenuBarIcon]) } }
    }

    private func registerActions() {
        store.registerActionHandler(prefix: "system.battery") { _, action in
            if action.id == BatteryService.settingsAction.id { BatteryService.openBatterySettings() }
        }
    }

    // MARK: Pause & presenting (F29)

    func pause(for duration: TimeInterval?) {
        settings[Settings.pausedUntil] = duration.map { Date().addingTimeInterval($0) }
    }

    func pauseUntilTomorrow() {
        let cal = Calendar.current
        settings[Settings.pausedUntil] = cal.nextDate(after: Date(), matching: DateComponents(hour: 8), matchingPolicy: .nextTime)
    }

    var isPaused: Bool { settings[Settings.pausedUntil].map { $0 > Date() } ?? false }

    // MARK: URLs

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: s) else { return }
        #if DEBUG
        if url.host == "demo" || url.host == "island" || url.host == "set" || url.host == "agents" { return handleDebugURL(url) }
        #endif
        if url.host == "setup" { return showPermissionSetup() }
        if let link = SettingsDeepLink(url: url) { showSettings(link) }
    }

    #if DEBUG
    /// Debug builds only, so states can be triggered from the shell for design checks:
    /// `pulsenotch://demo/<scenario>`, `pulsenotch://island/open|close|module/<id>`,
    /// `pulsenotch://set/<setting>/<value>` (string settings only), `pulsenotch://demo/swipe/<down|up|left|right>`.
    private func handleDebugURL(_ url: URL) {
        let parts = Array(url.pathComponents.dropFirst())
        let name = parts.first ?? ""
        let now = Date()
        if url.host == "demo", handleMediaDemo(name, parts.count > 1 ? parts[1] : nil) { return }
        switch (url.host ?? "", name) {
        case ("island", "open"): island.setExpanded(true)
        case ("island", "close"): island.setExpanded(false)
        case ("island", "module"): if parts.count > 1 { shared.select(parts[1]) }
        case ("demo", "volume"): store.upsert(Demo.volume(0.62, at: now))
        case ("demo", "permission"): store.upsert(Demo.permission(at: now))
        case ("demo", "done"): store.upsert(Demo.agentDone(Int.random(in: 1...999), at: now))
        case ("demo", "critical"): battery.debugPublish(.critical(.init(percent: 9, isCharging: false, isPluggedIn: false, isCharged: false)))
        case ("demo", "low"): battery.debugPublish(.low(.init(percent: 19, isCharging: false, isPluggedIn: false, isCharged: false)))
        case ("demo", "charging"): battery.debugPublish(.pluggedIn(.init(percent: 64, isCharging: true, isPluggedIn: true, isCharged: false, minutesToFull: 72)))
        case ("demo", "unplugged"): battery.debugPublish(.unplugged(.init(percent: 64, isCharging: false, isPluggedIn: false, isCharged: false)))
        case ("demo", "full"): battery.debugPublish(.fullyCharged(.init(percent: 100, isCharging: false, isPluggedIn: true, isCharged: true)))
                case ("demo", "meeting"): store.upsert(Demo.meeting(at: now))
        case ("demo", "all"): Demo.oneOfEach(at: now).forEach(store.upsert)
        // Split Island: demo song + a Claude Code session running (S01); `split/two` adds Codex (S06).
        case ("demo", "split"):
            _ = handleMediaDemo("song", nil)
            func run(_ id: String, _ wire: String, _ name: String, _ session: String, _ at: Date, extra: [String: String] = [:]) -> Activity {
                Activity(id: id, kind: .agentRunning, category: .agents,
                         content: .init(title: "api", subtitle: "Edit Header.tsx", symbol: "sparkles", status: .running,
                                        meta: ["agent": wire, "agentName": name, "session": session, "count": "1"].merging(extra) { a, _ in a }),
                         renderer: "agent", startedAt: at, updatedAt: at)
            }
            store.upsert(run("agents.run.demo", "claude-code", "Claude Code", "demo-a", now.addingTimeInterval(-42)))
            if parts.last == "two" {
                store.upsert(run("agents.run.demo2", "codex", "Codex", "demo-b", now.addingTimeInterval(-41.999), extra: ["secondary": "1"]))
            }
        case ("demo", "usage"): demoUsage(parts.last ?? "one")
        case ("island", "strip"): island.setStrip(true)
        case ("demo", "gallery"): showDesignGallery()
        case ("demo", "dismiss"): store.dismissPeek()
        case ("demo", "clear"): store.activities.keys.forEach { store.remove(id: $0) }
        case ("set", "style"): if parts.count > 1, let v = IslandStyle(rawValue: parts[1]) { settings[Settings.islandStyle] = v }
        case ("set", "size"): if parts.count > 1, let v = IslandSize(rawValue: parts[1]) { settings[Settings.islandSize] = v }
        case ("set", "hud"): if parts.count > 1, let v = HUDStyle(rawValue: parts[1]) { settings[Settings.hudStyle] = v }
        case ("set", "motion"): if parts.count > 1, let v = MotionStyle(rawValue: parts[1]) { settings[Settings.motionStyle] = v }
        case ("set", "presenting"): settings[Settings.presenting] = parts.last == "on"
        case ("set", "pause"): pause(for: parts.last == "on" ? 3600 : nil)
        // No URL can answer a permission request (AGENTS.md §15); this only focuses the next one.
        case ("agents", "next"): jumpToNextWaiting()
        case ("agents", "view"): // switches the Agents tab's view only (progress / usage / all)
            agentsUI.mode = parts.last == "usage" ? .usage : .progress
            agentsUI.showAll = parts.last == "all"
        case ("agents", "dump"): // read-only state dump for debugging
            for s in agentHub.store.sessions.values {
                Log.core.info("session \(s.key, privacy: .public) \(s.state.rawValue, privacy: .public) pending=\(s.pending.count) title=\(s.displayTitle, privacy: .public)")
            }
            for a in store.activities.values { Log.core.info("activity \(a.id, privacy: .public) \(a.kind.rawValue, privacy: .public) peek=\(a.showsInPeek)") }
            Log.core.info("owner \(self.store.resolution.peekOwner?.id ?? "none", privacy: .public) presentation \(String(describing: self.store.presentation), privacy: .public)")
        default: Log.core.error("Unknown debug URL \(url.absoluteString, privacy: .public)")
        }
    }
    #endif

    // MARK: Windows

    func showDesignGallery() {
        if galleryWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 660),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "PulseNotch Design Gallery"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: DesignGallery().preferredColorScheme(.dark))
            w.center()
            galleryWindow = w
        }
        NSApp.activate()
        galleryWindow?.makeKeyAndOrderFront(nil)
    }
}

extension Bundle {
    var shortVersion: String { (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev" }
}
