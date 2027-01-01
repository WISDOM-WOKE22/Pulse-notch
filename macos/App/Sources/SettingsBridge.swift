import AppKit
import Carbon.HIToolbox
import PNCore
import PNShell
import PNAgents
import PNProtocol
import PNMedia
import PNSettings
import PNCalendar

/// Connects the Settings window (PNSettings) to the app's services: agents and hooks, the
/// local API token, music apps, devices, and the global shortcuts recorded in Settings.
extension AppDelegate {
    func makeSettingsWindow() -> SettingsWindowController {
        let c = SettingsContext()
        c.version = Bundle.main.shortVersion
        c.build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""

        // Agents (AGENTS.md §3, §8)
        c.refreshAgents = { [weak self, weak c] in
            guard let self, let c else { return }
            let inst = self.installer()
            var rows = HookInstaller.Target.allCases.map { t -> SettingsContext.AgentRow in
                let kind = AgentKind(wire: t.rawValue)
                let mode: AgentMode = switch self.agentHub.modes.mode(for: t.rawValue) {
                case .off: .off
                case .observe: .observe
                case .decide: .decide
                }
                return .init(id: t.rawValue, name: kind.displayName, logoAsset: kind.logoAsset,
                             canDecide: AgentModes.decideCapable.contains(t.rawValue), mode: mode,
                             installed: inst.isInstalled(t), detected: Self.cliFound(Self.cliName(t)), needsUpdate: inst.needsUpdate(t))
            }
            let cursor = AgentKind.cursor
            rows.append(.init(id: "cursor", name: cursor.displayName, logoAsset: cursor.logoAsset, canDecide: false, mode: .off,
                              installed: false, detected: false, unavailableReason: "Waiting for confirmed hook docs"))
            c.agents = rows
            c.claudeLimitsConnected = inst.isStatuslineInstalled()
            self.agents.limitsConnected = c.claudeLimitsConnected
        }
        c.setUpClaudeLimits = { [weak self, weak c] install in
            self?.confirmClaudeLimits(install: install)
            c?.refreshAgents()
        }
        c.setAgentMode = { [weak self, weak c] id, mode in
            let m: AgentModes.Mode = switch mode { case .off: .off; case .observe: .observe; case .decide: .decide }
            self?.setMode(m, for: id)
            c?.refreshAgents()
        }
        c.setUpAgent = { [weak self, weak c] id, install in
            guard let t = HookInstaller.Target(rawValue: id) else { return }
            self?.confirmHooks(t, install: install)
            c?.refreshAgents()
        }
        c.runChecks = { [weak self] id in HookInstaller.Target(rawValue: id).map { self?.runDoctor($0) } }
        c.showOtherAgentsSetup = { [weak self] in self?.showMCPSetup() }
        c.apiPort = Int(LocalHTTPAPI.defaultPort)
        c.copyAPIExample = { [weak self] in self?.copyAPIToken() }
        c.apiTokenPreview = { [weak self] in
            guard self?.settings[Settings.localHTTPAPI] == true else { return nil }
            return try? LocalHTTPAPI.loadOrCreateToken()
        }
        c.rotateAPIToken = { [weak self] in
            try? FileManager.default.removeItem(at: LocalHTTPAPI.tokenURL)
            _ = try? LocalHTTPAPI.loadOrCreateToken()
            self?.httpAPI?.stop()
            self?.httpAPI = nil
            self?.applyHTTPAPI() // restarts with the new token if the API is on
        }
        c.clearAgentHistory = { [weak self] in self?.agentHub.store.clearHistory() }
        c.onDecisionTimeoutChange = { [weak self] seconds in
            guard let self else { return }
            var m = self.agentHub.modes
            m.decisionTimeout = Double(seconds)
            self.agentHub.setModes(m)
        }

        // Music apps with their own reader; everything else is automatic.
        c.refreshMusicSources = { [weak self, weak c] in
            guard let self, let c else { return }
            let apps: [(String, String, String)] = [("com.apple.Music", "Apple Music", "music-applemusic"), ("com.spotify.client", "Spotify", "music-spotify")]
            c.musicSources = apps.compactMap { id, name, logo in
                guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil else { return nil }
                let status: String = switch AppleScriptBridge.permission(for: id) {
                case .granted: "Allowed"
                case .denied: "Not allowed · change it in System Settings › Privacy & Security › Automation"
                case .appNotRunning: self.media.hub.automation[id] == .granted ? "Allowed" : "Title and artist now; open \(name) to connect for artwork and controls"
                default: "Title and artist; connect for artwork and controls"
                }
                return .init(id: id, name: name, logoAsset: logo, status: status)
            }
        }
        c.connectMusicSource = { [weak self, weak c] id in
            self?.media.hub.requestAutomation(id)
            Task { @MainActor in try? await Task.sleep(for: .seconds(1)); c?.refreshMusicSources() }
        }

        c.grantDeviceAccess = { [weak self] in self?.settings[Settings.deviceAccessGranted] = true }
        c.openPermissionSetup = { [weak self] in self?.showPermissionSetup() }
        c.requestCalendarAccess = { [weak self] in self?.calendar.requestAccess() }
        syncCalendarContext(c)
        c.showLogs = {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Console") {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
        }
        c.cliPath = Bundle.main.bundleURL.appending(path: "Contents/Helpers/pn").path
        c.setShortcutsSuspended = { [weak self] on in
            guard let self else { return }
            if on { self.globalShortcuts.removeAll() } else { self.applyShortcuts() }
        }
        c.pulseIsland = { [weak self] in
            guard let self, !self.island.isExpanded else { return }
            self.island.setExpanded(true)
            let close = self.settings[Settings.closeDelayMs]
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700 + close))
                self?.island.setExpanded(false)
            }
        }
        return SettingsWindowController(store: settings, context: c)
    }

    func showSettings(_ link: SettingsDeepLink? = nil) {
        settingsWindow.show(link)
    }

    // MARK: Global shortcuts (SETTINGS S11)

    /// Registers the shortcuts recorded in Settings; ones macOS refuses are flagged in Settings.
    func applyShortcuts() {
        globalShortcuts.removeAll()
        var conflicts = Set<ShortcutAction>()
        for (raw, s) in settings[Settings.shortcuts] {
            guard let action = ShortcutAction(rawValue: raw) else { continue }
            if let hk = HotKey(keyCode: s.keyCode, modifiers: s.modifiers, handler: { [weak self] in self?.perform(action) }) {
                globalShortcuts.append(hk)
            } else {
                conflicts.insert(action)
            }
        }
        settingsWindow.context.shortcutConflicts = conflicts
    }

    private func perform(_ action: ShortcutAction) {
        switch action {
        case .toggleIsland: island.setExpanded(!island.isExpanded)
        case .nextWaiting: jumpToNextWaiting()
        case .keyboardMode: island.setKeyboardMode(!island.keyboardMode)
        case .presenting: settings[Settings.presenting].toggle()
        case .pauseHour: isPaused ? pause(for: nil) : pause(for: 3600)
        case .identifySong: media.recognizer.toggle()
        }
    }

    // MARK: Agent CLIs on this Mac

    private static func cliName(_ t: HookInstaller.Target) -> String {
        switch t {
        case .claudeCode: "claude"
        case .codex: "codex"
        case .copilot: "copilot"
        }
    }

    /// Whether the agent's command is installed (PATH plus the usual install folders).
    static func cliFound(_ name: String) -> Bool {
        let home = NSHomeDirectory()
        var dirs = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        dirs += ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin",
                 "\(home)/.claude/local", "\(home)/.volta/bin"]
        return dirs.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(name)") }
    }
}

extension AppDelegate {
    /// Keeps Settings › Calendar in step with the service (access and the list of calendars).
    func syncCalendarContext(_ c: SettingsContext) {
        withObservationTracking {
            c.calendarAccess = switch calendar.access {
            case .granted: .granted
            case .denied: .denied
            case .notDetermined: .notDetermined
            }
            c.calendars = calendar.calendars.map { .init(id: $0.id, title: $0.title, colorHex: $0.colorHex) }
        } onChange: { [weak self, weak c] in
            Task { @MainActor in if let self, let c { self.syncCalendarContext(c) } }
        }
    }
}
