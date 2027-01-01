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
        supervisor.register(commands)
        supervisor.setEnabled(true, serviceID: commands.id)
        agentHub.onCommandMessage = { [unowned self] msg in commands.ingest(msg) }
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

    /// The hook binary inside the app bundle, linked from ~/.local/bin (AGENTS.md §2.1).
    var bundledHook: URL? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/pulsenotch-hook")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    var linkedHookPath: String { FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/pulsenotch-hook").path }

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
            let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 560, height: 300))
            text.string = plan.diff
            text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            text.isEditable = false
            let scroll = NSScrollView(frame: text.frame)
            scroll.documentView = text
            scroll.hasVerticalScroller = true
            alert.accessoryView = scroll
            alert.addButton(withTitle: install ? "Install" : "Remove")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try inst.apply(plan, isInstall: install)
            if install { runDoctor(target) }
        } catch {
            info("Couldn't change \(target.displayName) hooks", error.localizedDescription)
        }
    }

    /// ~/.local/bin/pulsenotch-hook → the bundled binary (a symlink, so app updates carry over).
    func linkHookBinary() throws {
        guard let hook = bundledHook else { throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "The hook helper is missing from the app bundle."]) }
        let fm = FileManager.default
        let link = URL(fileURLWithPath: linkedHookPath)
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let dest = try? fm.destinationOfSymbolicLink(atPath: link.path), dest == hook.path { return }
        if fm.fileExists(atPath: link.path) || (try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil { try fm.removeItem(at: link) }
        try fm.createSymbolicLink(at: link, withDestinationURL: hook)
    }

    func runDoctor(_ target: HookInstaller.Target) {
        guard let hook = bundledHook else { return }
        let p = Process()
        p.executableURL = hook
        p.arguments = ["doctor", target.rawValue]
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        info("\(target.displayName) hooks installed", out + "\nStart a new \(target.displayName) session to see it in the island.")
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
