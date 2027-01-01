import AppKit
import PNAgents
import PNCore
import PNProtocol

/// The island quick menu (F29, SETTINGS S17) and the menu bar menu (F8) share these items, so a
/// toggle in one is the same setting as in the other and in Settings › Activities.
@MainActor
enum QuickMenu {
    enum Style { case island, menuBar }

    static func build(app: AppDelegate, style: Style) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let s = app.settings

        if style == .menuBar {
            let open = app.store.isExpandedByUser
            menu.addItem(item(open ? "Close Island" : "Open Island") { app.island.setExpanded(!app.store.isExpandedByUser) })
            menu.addItem(.separator())
        }

        // Pause
        if app.isPaused, let until = s[Settings.pausedUntil] {
            let i = item("Resume (paused until \(until.formatted(date: .omitted, time: .shortened)))") { app.pause(for: nil) }
            menu.addItem(i)
        } else {
            let pause = NSMenu()
            pause.addItem(item("15 Minutes") { app.pause(for: 15 * 60) })
            pause.addItem(item("1 Hour") { app.pause(for: 3600) })
            pause.addItem(item("Until Tomorrow") { app.pauseUntilTomorrow() })
            let p = NSMenuItem(title: "Pause Alerts", action: nil, keyEquivalent: "")
            p.submenu = pause
            p.toolTip = "Permission requests still show"
            menu.addItem(p)
        }
        menu.addItem(toggle("Presenting Mode", s[Settings.presenting]) { s[Settings.presenting].toggle() })
        menu.addItem(item("Keyboard Mode") { app.island.setKeyboardMode(true) })
        menu.addItem(.separator())

        // Category toggles (mirror Settings › Activities)
        let header = NSMenuItem(title: "Show in the Island", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let disabled = Set(s[Settings.disabledCategories])
        for (category, title, symbol) in categories {
            let i = toggle(title, !disabled.contains(category)) {
                var set = Set(s[Settings.disabledCategories])
                if set.contains(category) { set.remove(category) } else { set.insert(category) }
                s[Settings.disabledCategories] = ActivityCategory.allCases.filter(set.contains)
            }
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            i.indentationLevel = 1
            menu.addItem(i)
        }
        // A second ongoing activity in the right wing (LIVE_ACTIVITIES.md §3.1).
        let bubble = toggle("Second Activity in the Right Wing", s[Settings.companionBubble]) { s[Settings.companionBubble].toggle() }
        bubble.image = NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: nil)
        bubble.toolTip = "Music (or a second agent) in the island's right wing while something else uses the island"
        menu.addItem(bubble)
        let preferMusic = toggle("Music Goes in the Right Wing", s[Settings.preferMusicInBubble]) { s[Settings.preferMusicInBubble].toggle() }
        preferMusic.indentationLevel = 1
        preferMusic.isEnabled = s[Settings.companionBubble]
        menu.addItem(preferMusic)
        menu.addItem(.separator())

        menu.addItem(agentsMenu(app: app))
        if style == .menuBar {
            let hud = toggle("Hide macOS Volume & Brightness HUD", s[Settings.suppressSystemHUD]) { s[Settings.suppressSystemHUD].toggle() }
            hud.toolTip = "Needs the Accessibility permission"
            menu.addItem(hud)
            menu.addItem(debugMenu(app: app))
        }

        let settingsItem = item("Settings…") { app.showSettings() }
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = .command
        menu.addItem(settingsItem)
        if style == .menuBar {
            let update = item("Check for Updates…") {}
            update.isEnabled = false
            update.toolTip = "Sparkle updates arrive in S52"
            menu.addItem(update)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit PulseNotch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: style == .menuBar ? "q" : "")
        return menu
    }

    static let categories: [(ActivityCategory, String, String)] = [
        (.agents, "Agents", "sparkles"), (.commands, "Commands & CI", "terminal"), (.music, "Music", "music.note"),
        (.devices, "Devices", "airpodspro"), (.batteryAndHUDs, "Battery & HUDs", "battery.75percent"),
        (.calendar, "Calendar", "calendar"),
    ]

    /// Per-agent approval mode (AGENTS.md §8.1) and hook install / remove (§16).
    private static func agentsMenu(app: AppDelegate) -> NSMenuItem {
        let m = NSMenu()
        m.autoenablesItems = false
        let inst = app.installer()
        for target in HookInstaller.Target.allCases {
            let installed = inst.isInstalled(target)
            let sub = NSMenu()
            sub.autoenablesItems = false
            for mode in AgentModes.Mode.allCases {
                let title = switch mode { case .observe: "Observe (answer in the terminal)"; case .decide: "Decide (Allow / Deny in the notch)"; case .off: "Off (status only)" }
                let i = toggle(title, app.agentHub.modes.mode(for: target.rawValue) == mode) { app.setMode(mode, for: target.rawValue) }
                i.isEnabled = mode != .decide || AgentModes.decideCapable.contains(target.rawValue)
                sub.addItem(i)
            }
            sub.addItem(.separator())
            sub.addItem(item(installed ? "Reinstall Hooks…" : "Install Hooks…") { app.confirmHooks(target, install: true) })
            if installed { sub.addItem(item("Remove Hooks…") { app.confirmHooks(target, install: false) }) }
            let row = NSMenuItem(title: target.displayName + (installed ? "" : " — not set up"), action: nil, keyEquivalent: "")
            row.submenu = sub
            m.addItem(row)
        }
        let cursor = NSMenuItem(title: "Cursor — waiting for confirmed hook docs", action: nil, keyEquivalent: "")
        cursor.isEnabled = false
        m.addItem(cursor)
        m.addItem(.separator())
        m.addItem(item("Connect Other Agents (MCP) & Shell…") { app.showMCPSetup() })
        m.addItem(toggle("Type Replies into the Terminal", app.settings[Settings.typeRepliesInTerminal]) {
            app.settings[Settings.typeRepliesInTerminal].toggle()
        })
        m.addItem(toggle("Local API on 127.0.0.1:\(LocalHTTPAPI.defaultPort)", app.settings[Settings.localHTTPAPI]) {
            app.settings[Settings.localHTTPAPI].toggle()
        })
        if app.settings[Settings.localHTTPAPI] { m.addItem(item("Copy Example curl (with Token)") { app.copyAPIToken() }) }
        m.addItem(.separator())
        m.addItem(item("Next Waiting Session") { app.jumpToNextWaiting() })
        m.addItem(item("Keyboard Mode") { app.island.setKeyboardMode(true) })
        m.addItem(item("Agent Settings…") { app.showSettings(SettingsDeepLink(page: .agents)) })
        let i = NSMenuItem(title: "Agents", action: nil, keyEquivalent: "")
        i.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        i.submenu = m
        return i
    }

    private static func debugMenu(app: AppDelegate) -> NSMenuItem {
        let demo = NSMenu()
        let open: (String) -> Void = { NSWorkspace.shared.open(URL(string: "pulsenotch://demo/\($0)")!) }
        for (title, key) in [("Volume HUD", "volume"), ("Agent needs permission", "permission"), ("Agent finished", "done"),
                             ("Battery low", "low"), ("Battery critical", "critical"), ("Charging", "charging"),
                             ("Unplugged", "unplugged"), ("Battery full", "full"), ("Now Playing", "music"),
                             ("Meeting soon", "meeting"), ("One of everything", "all"), ("Clear all", "clear")] {
            demo.addItem(item(title) { open(key) })
        }
        demo.addItem(.separator())
        let motion = NSMenu()
        for m in MotionStyle.allCases {
            motion.addItem(toggle(m.rawValue.capitalized, app.settings[Settings.motionStyle] == m) { app.settings[Settings.motionStyle] = m })
        }
        let motionItem = NSMenuItem(title: "Animation Style", action: nil, keyEquivalent: "")
        motionItem.submenu = motion
        demo.addItem(motionItem)
        let style = NSMenu()
        for st in IslandStyle.allCases {
            style.addItem(toggle(st.rawValue.capitalized, app.settings[Settings.islandStyle] == st) { app.settings[Settings.islandStyle] = st })
        }
        let styleItem = NSMenuItem(title: "Island Style", action: nil, keyEquivalent: "")
        styleItem.submenu = style
        demo.addItem(styleItem)
        demo.addItem(item("Design Gallery…") { app.showDesignGallery() })
        let i = NSMenuItem(title: "Demo", action: nil, keyEquivalent: "")
        i.submenu = demo
        return i
    }

    // MARK: Closures as menu actions

    static func item(_ title: String, _ run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(ClosureTarget.invoke), keyEquivalent: "")
        let target = ClosureTarget(run)
        item.target = target
        item.representedObject = target // keeps the target alive with the item
        return item
    }

    static func toggle(_ title: String, _ on: Bool, _ run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let i = item(title, run)
        i.state = on ? .on : .off
        return i
    }
}

@MainActor
final class ClosureTarget: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @objc func invoke() { run() }
}
