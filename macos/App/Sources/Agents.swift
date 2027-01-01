import AppKit
import Carbon.HIToolbox
import PNAgents
import PNCommands
import PNCore
import PNProtocol
import PNShell
import SwiftUI

/// Agents wiring (M2): service, actions, hotkeys, hook installation.
extension AppDelegate {
    func setUpAgents() {
        refreshHookHelper()
        supervisor.register(commands)
        supervisor.setEnabled(true, serviceID: commands.id)
        agentHub.onCommandMessage = { [unowned self] msg in commands.ingest(msg) }
        agents.countsDailyUsage = settings[Settings.dailyUsage]
        agents.limitsConnected = installer().isStatuslineInstalled()
        agents.connectLimits = { [weak self] in self?.confirmClaudeLimits(install: true) }
        let counting = settings.changes(of: Settings.dailyUsage)
        settingsTasks.append(Task { @MainActor [weak self] in
            for await on in counting { self?.agents.countsDailyUsage = on }
        })
        supervisor.register(agents)
        supervisor.setEnabled(true, serviceID: agents.id)
        // Hovering or clicking an agent in the island opens Agents on that session's live progress.
        shared.onOpenActivity = { [unowned self] activity in
            guard activity.category == .agents else { return }
            if let key = activity.content.meta["session"] { agentsUI.focusedKey = key }
            agentsUI.showAll = false
            agentsUI.mode = .progress
        }
        store.registerActionHandler(prefix: "agents.") { [unowned self] _, action in
            if action.id.hasPrefix("agents.open.") {
                agentsUI.focusedKey = String(action.id.dropFirst("agents.open.".count))
                island.setExpanded(true)
                shared.select("agents")
            } else {
                agents.handle(action)
            }
        }
        island.keyHandler = { [unowned self] e in
            shared.selectedModuleID == "agents" ? AgentKeys.handle(e, service: agents, ui: agentsUI) : false
        }
        // Next waiting (⌃⌥Space) and Keyboard Mode (⌃⌥K) are global shortcuts from Settings (SettingsBridge).
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.agentHub.broker.dropExpired() }
        }
    }

    func jumpToNextWaiting() {
        guard AgentKeys.nextWaiting(service: agents, ui: agentsUI) != nil else { return }
        island.setExpanded(true)
        shared.select("agents")
    }

    // MARK: Hooks

    /// The hook binary inside the app bundle, copied to ~/.local/bin (AGENTS.md §2.1, HookHelperFile).
    var bundledHook: URL? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/pulsenotch-hook")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    var linkedHookPath: String { HookHelperFile.defaultURL.path }

    func installer() -> HookInstaller {
        HookInstaller(hookPath: linkedHookPath, decisionTimeout: agentHub.modes.decisionTimeout)
    }

    /// Install or remove one agent's hooks, after showing the exact change (AGENTS.md §16 step 3).
    func confirmHooks(_ target: HookInstaller.Target, install: Bool) {
        do {
            if install { try linkHookBinary() }
            let inst = installer()
            let plan = install ? try inst.planInstall(target) : try inst.planUninstall(target)
            guard plan.changes else { return info("Nothing to change", "\(target.displayName) is already \(install ? "set up" : "clean").") }
            let alert = NSAlert()
            alert.messageText = install ? "Install PulseNotch hooks for \(target.displayName)?" : "Remove PulseNotch hooks from \(target.displayName)?"
            alert.informativeText = "PulseNotch will \(plan.after == nil ? "delete" : "write") \(HomePath.shorten(plan.url.path)). A backup of the current file is kept. Lines marked + are added, − removed."
                + (target == .codex && install ? "\n\nCodex asks you to review new hooks once with /hooks." : "")
            alert.accessoryView = Self.diffView(plan.diff)
            alert.addButton(withTitle: install ? "Install" : "Remove")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try inst.apply(plan, isInstall: install)
            if install { runDoctor(target) } else { removeHookHelperIfUnused() }
        } catch {
            info("Couldn't change \(target.displayName) hooks", error.localizedDescription)
        }
    }

    /// Claude Code hands its usage limits only to its status line, so PulseNotch adds itself there and
    /// then runs whatever status line the user already had (AGENTS.md §12). Shows the exact change first.
    func confirmClaudeLimits(install: Bool) {
        do {
            if install { try linkHookBinary() }
            let inst = installer()
            let plan = install ? try inst.planStatuslineInstall() : try inst.planStatuslineUninstall()
            guard plan.changes else {
                agents.limitsConnected = inst.isStatuslineInstalled()
                return
            }
            let alert = NSAlert()
            alert.messageText = install ? "Show Claude Code's limits in the notch?" : "Stop reading Claude Code's limits?"
            alert.informativeText = "PulseNotch will change the status line in \(HomePath.shorten(plan.url.path)). "
                + (plan.chainedCommand != nil ? "Your own status line keeps working. " : "")
                + "A backup of the current file is kept. Lines marked + are added, − removed."
            alert.accessoryView = Self.diffView(plan.diff)
            alert.addButton(withTitle: install ? "Show limits" : "Remove")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try inst.applyStatusline(plan, isInstall: install)
            agents.limitsConnected = inst.isStatuslineInstalled()
            if !install { removeHookHelperIfUnused() }
        } catch {
            info("Couldn't change Claude Code's status line", error.localizedDescription)
        }
    }

    private static func diffView(_ diff: String) -> NSView {
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 560, height: 300))
        text.string = diff
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.isEditable = false
        let scroll = NSScrollView(frame: text.frame)
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        return scroll
    }

    #if DEBUG
    /// pulsenotch://demo/usage/one|two|three|low|none: invented numbers, for comparing with Figma 27–32.
    func demoUsage(_ which: String) {
        let hour = Calendar.current.component(.hour, from: Date())
        func day(_ shape: [Int], cost: Double) -> AgentDay {
            var d = AgentDay()
            for (i, n) in shape.enumerated() where hour - shape.count + 1 + i >= 0 { d.tokensByHour[hour - shape.count + 1 + i] = n * 1000 }
            d.cost = cost
            d.pricedTokens = d.tokens
            return d
        }
        let all: [(AgentKind, AgentDay, UsageSample?)] = [
            (.claudeCode, day([180, 430, 620, 355, 60, 530, 715, 310], cost: 8.42),
             UsageSample(fiveHourUsed: which == "low" ? 88 : 38, fiveHourResetsAt: Date().addingTimeInterval(8400), weekUsed: 29, weekResetsAt: Date().addingTimeInterval(260_000))),
            (.codex, day([0, 110, 230, 70, 0, 300, 300, 90], cost: 2.96),
             UsageSample(fiveHourUsed: 84, fiveHourResetsAt: Date().addingTimeInterval(5000))),
            (.gemini, day([0, 0, 80, 200, 0, 60, 160, 0], cost: 0.62), nil),
        ]
        let shown = all.prefix(["two": 2, "three": 3, "none": 0][which] ?? 1)
        agents.showUsage(DailyUsage(agents: Dictionary(uniqueKeysWithValues: shown.map { ($0.0, $0.1) })))
        for (kind, _, sample) in shown {
            guard let sample else { continue }
            var e = NormalizedEvent(sessionKey: "\(kind.wire):demo-usage", agent: kind, kind: .usageUpdated, at: Date(), env: HookEnv())
            e.usage = sample
            agentHub.store.apply(e)
        }
    }
    #endif

    /// ~/.local/bin/pulsenotch-hook → the bundled binary (a symlink, so app updates carry over).
    func linkHookBinary() throws {
        guard let hook = bundledHook else { throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The hook helper is missing from the app bundle."]) }
        try HookHelperFile.refresh(from: hook, create: true)
    }

    /// Every launch: keep ~/.local/bin/pulsenotch-hook an exact copy of this app's helper whenever any
    /// agent calls it, so hooks keep working after the app moves or updates. Writes only that one file;
    /// agent configs are changed only after the user confirms a diff.
    func refreshHookHelper() {
        guard let hook = bundledHook else { return }
        let inst = installer()
        let used = HookInstaller.Target.allCases.contains(where: inst.isInstalled) || inst.isStatuslineInstalled()
        do {
            let outcome = try HookHelperFile.refresh(from: hook, create: used)
            if case .written(let link) = outcome {
                Log.core.info("Hook helper refreshed\(link.map { " (was a link to \($0))" } ?? "", privacy: .public)")
            }
        } catch {
            Log.core.error("Hook helper refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func removeHookHelperIfUnused() {
        let inst = installer()
        guard !HookInstaller.Target.allCases.contains(where: inst.isInstalled), !inst.isStatuslineInstalled() else { return }
        HookHelperFile.remove()
    }

    func runDoctor(_ target: HookInstaller.Target) {
        guard let hook = bundledHook else { return }
        refreshHookHelper()
        let health = installer().health(target)
        let p = Process()
        p.executableURL = hook
        p.arguments = ["doctor", target.rawValue]
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let status = health.ok ? "hooks       installed, up to date, helper ok\n" : health.problems.map { "problem     \($0)\n" }.joined()
        info(health.ok ? "\(target.displayName) hooks are working" : "\(target.displayName) hooks need attention",
             status + out + "\nStart a new \(target.displayName) session to see it in the island.")
    }

    /// F3.4: the local HTTP API runs only while its setting is on.
    func applyHTTPAPI() {
        guard settings[Settings.localHTTPAPI] else { httpAPI?.stop(); httpAPI = nil; return }
        guard httpAPI == nil else { return }
        do {
            let api = LocalHTTPAPI(token: try LocalHTTPAPI.loadOrCreateToken()) { [weak self] msg in
                self?.agentHub.ingest(msg, connection: nil)
            }
            try api.start()
            httpAPI = api
        } catch {
            info("Couldn't start the local API", error.localizedDescription)
            settings[Settings.localHTTPAPI] = false
        }
    }

    func copyAPIToken() {
        guard let t = try? LocalHTTPAPI.loadOrCreateToken() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("curl -s -X POST http://127.0.0.1:\(LocalHTTPAPI.defaultPort)/v1/events -H 'Authorization: Bearer \(t)' -H 'Content-Type: application/json' -d '{\"event\":\"step\",\"agent\":\"my-script\",\"session\":\"demo\",\"step\":\"Working\"}'", forType: .string)
    }

    /// F15 / F14 setup: shows the exact commands; copies them; runs nothing.
    func showMCPSetup() {
        let helpers = Bundle.main.bundleURL.appending(path: "Contents/Helpers")
        let pn = HomePath.shorten(helpers.appending(path: "pn").path)
        let text = MCPInstall.sheet(serverPath: helpers.appending(path: "pulsenotch-mcp").path,
                                    shellInit: "eval \"$(\(helpers.appending(path: "pn").path.replacingOccurrences(of: " ", with: "\\ ")) shell-init zsh)\"")
        let alert = NSAlert()
        alert.messageText = "Connect other agents and your shell"
        alert.informativeText = "Run the line for your agent in a terminal. PulseNotch doesn't change any agent's settings for you. (\(pn))"
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 280))
        view.string = text
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.isEditable = false
        let scroll = NSScrollView(frame: view.frame)
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Copy All")
        alert.addButton(withTitle: "Close")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    func setMode(_ mode: AgentModes.Mode, for agent: String) {
        var m = agentHub.modes
        m.modes[agent] = mode
        agentHub.setModes(m)
    }

    private func info(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate()
        a.runModal()
    }
}
