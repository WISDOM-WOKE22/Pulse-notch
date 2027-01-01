import SwiftUI
import PNCore

/// Sidebar metadata for each page (SETTINGS.md §2): title, Figma glyph and tile colour.
extension SettingsPage {
    public var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .interaction: "Interaction"
        case .activities: "Activities"
        case .liveActivities: "Live Activities"
        case .music: "Music"
        case .agents: "Agents"
        case .calendar: "Calendar"
        case .batteryAndHUDs: "Battery & HUDs"
        case .alerts: "Alerts & Sounds"
        case .shortcuts: "Keyboard & Shortcuts"
        case .privacy: "Privacy"
        case .developer: "Developer"
        case .stats: "Stats"
        case .about: "About"
        }
    }

    /// Asset name of the Hugeicons glyph from Figma › Settings Kit (template image).
    var glyph: String {
        switch self {
        case .general: "settings-general"
        case .appearance: "settings-appearance"
        case .interaction: "settings-interaction"
        case .activities: "settings-activities"
        case .liveActivities: "settings-live"
        case .music: "settings-music"
        case .agents: "settings-agents"
        case .calendar: "settings-calendar"
        case .batteryAndHUDs: "settings-system"
        case .alerts: "settings-alerts"
        case .shortcuts: "settings-shortcuts"
        case .privacy: "settings-privacy"
        case .developer: "settings-developer"
        case .stats: "settings-stats"
        case .about: "settings-about"
        }
    }

    /// SF Symbol used when the glyph asset isn't in the bundle (tests, previews).
    var fallbackSymbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .interaction: "hand.tap"
        case .activities: "square.grid.2x2"
        case .liveActivities: "capsule"
        case .music: "music.note"
        case .agents: "sparkles"
        case .calendar: "calendar"
        case .batteryAndHUDs: "battery.75percent"
        case .alerts: "bell"
        case .shortcuts: "keyboard"
        case .privacy: "hand.raised"
        case .developer: "chevron.left.forwardslash.chevron.right"
        case .stats: "chart.bar"
        case .about: "info.circle"
        }
    }

    /// Category tile colours from Figma › Settings Kit › Category icons.
    var tint: Color {
        switch self {
        case .general: Color(white: 0.56)
        case .appearance: Color(red: 0.42, green: 0.37, blue: 0.93)
        case .interaction: Color(red: 0.04, green: 0.52, blue: 1.0)
        case .activities: Color(red: 1.0, green: 0.62, blue: 0.04)
        case .liveActivities: Color(red: 0.19, green: 0.69, blue: 0.78)
        case .music: Color(red: 1.0, green: 0.22, blue: 0.37)
        case .agents: Color(red: 0.75, green: 0.35, blue: 0.95)
        case .calendar: Color(red: 1.0, green: 0.42, blue: 0.24)
        case .batteryAndHUDs: Color(red: 0.2, green: 0.78, blue: 0.35)
        case .alerts: Color(red: 1.0, green: 0.27, blue: 0.23)
        case .shortcuts: Color(white: 0.5)
        case .privacy: Color(red: 0.2, green: 0.47, blue: 0.96)
        case .developer: Color(white: 0.42)
        case .stats: Color(red: 0.35, green: 0.78, blue: 0.98)
        case .about: Color(white: 0.56)
        }
    }

    /// Words that find the page itself in search ("theme" → Appearance).
    var synonyms: [String] {
        switch self {
        case .appearance: ["theme", "dark", "light", "colour", "color", "look", "style"]
        case .interaction: ["hover", "click", "gesture", "swipe", "trackpad"]
        case .activities: ["priority", "order", "categories", "peek"]
        case .liveActivities: ["airpods", "bluetooth", "airdrop", "airplay", "devices", "focus"]
        case .music: ["spotify", "apple music", "youtube", "lyrics", "video", "media", "now playing"]
        case .agents: ["claude", "codex", "copilot", "cursor", "gemini", "hooks", "approve", "permission"]
        case .batteryAndHUDs: ["volume", "brightness", "hud", "charging", "power"]
        case .alerts: ["sound", "notification", "away", "focus"]
        case .shortcuts: ["keyboard", "hotkey", "shortcut", "keys"]
        case .privacy: ["permissions", "data", "screen sharing", "crash"]
        case .developer: ["cli", "mcp", "logs", "debug", "ci", "xcode", "github"]
        case .stats: ["usage", "history", "chart"]
        case .about: ["version", "update", "licence", "license", "acknowledgements"]
        default: []
        }
    }
}

/// One searchable row. Cards look rows up by id, so the label and description on screen and the
/// ones search finds are always the same text. Only settings that are on screen are listed.
public struct SettingsRowInfo: Sendable, Equatable {
    public let id: String
    /// The old page it belonged to (deep links, search synonyms).
    public let page: SettingsPage
    public let tab: SettingsTab
    /// The card it sits in ("Music", "Fine-tune"), for the search breadcrumb.
    public let section: String
    /// Set when the card folds: opening the row opens the card.
    public let card: SettingsCard?
    public let label: String
    public let detail: String?
    public let synonyms: [String]

    /// "Look · Fine-tune"
    public var breadcrumb: String { section == tab.title ? tab.title : "\(tab.title) · \(section)" }
}

public enum SettingsCatalog {
    private static func r(_ page: SettingsPage, _ tab: SettingsTab, _ section: String, _ card: SettingsCard? = nil,
                          _ id: String, _ label: String, _ detail: String? = nil, _ syn: [String] = []) -> SettingsRowInfo {
        SettingsRowInfo(id: id, page: page, tab: tab, section: section, card: card, label: label, detail: detail, synonyms: syn)
    }

    public static let rows: [SettingsRowInfo] = [
        // Home
        r(.general, .home, "Home", nil, "general.pausedUntil", "Pause island", "Only permission requests get through.", ["snooze", "do not disturb", "pause"]),
        r(.general, .home, "Home", nil, "general.presenting", "Presenting mode", "Hides names, commands and song titles.", ["presentation", "hide names", "screen sharing"]),
        r(.general, .home, "Home", nil, "general.launchAtLogin", "Launch at login", "Start PulseNotch when you log in.", ["startup", "login item"]),
        r(.general, .home, "Home", nil, "general.hideInFullScreen", "Hide in full-screen apps", "Tucks the island away while you focus.", ["fullscreen"]),
        r(.activities, .home, "In your island", nil, "activities.disabledCategories", "In your island", "Choose what can show in the island.", ["categories", "hide", "show"]),
        r(.general, .home, "Display & menu bar", nil, "general.displayCard", "Display & menu bar", "Which screen, displays without a notch, the menu bar icon.", ["monitor", "screen"]),
        r(.general, .home, "Display & menu bar", .display, "general.display", "Show the island on", nil, ["monitor", "screen", "external display"]),
        r(.general, .home, "Display & menu bar", .display, "general.noNotchBehavior", "On displays without a notch", "A small pill at the top centre instead.", ["pill"]),
        r(.general, .home, "Display & menu bar", .display, "general.showMenuBarIcon", "Show menu bar icon", "When hidden, open PulseNotch again or right-click the island to get here.", ["status item"]),

        // Look
        r(.appearance, .look, "Style", nil, "appearance.islandStyle", "Style", "How the island sits on your desktop.", ["black", "glass", "tinted", "theme"]),
        r(.appearance, .look, "Accent colour", nil, "appearance.accent", "Accent colour", "Used for switches, rings and highlights.", ["accent color", "colour", "color"]),
        r(.appearance, .look, "Size", nil, "appearance.size", "Size", "How big the island gets when it opens. Closed, it always matches your notch.", ["minimal", "compact", "large", "small", "big", "dimensions"]),
        r(.appearance, .look, "Size", nil, "appearance.width", "Width", nil, ["wide", "narrow", "size"]),
        r(.appearance, .look, "Size", nil, "appearance.height", "Height", nil, ["tall", "short", "size"]),
        r(.appearance, .look, "Motion", nil, "appearance.motionStyle", "Motion", "How the island moves when it opens and changes.", ["animation", "springs", "lively", "calm", "minimal"]),
        r(.appearance, .look, "Motion", nil, "appearance.followReduceMotion", "Follow Reduce Motion", "Switches to Minimal when Reduce Motion is on in macOS.", ["accessibility"]),
        r(.appearance, .look, "Fine-tune", nil, "appearance.fineTune", "Fine-tune", "Corner roundness, text size, speed, glows and shadow."),
        r(.appearance, .look, "Fine-tune", .fineTune, "appearance.cornerRoundness", "Corner roundness", nil, ["radius", "corners"]),
        r(.appearance, .look, "Fine-tune", .fineTune, "appearance.textScale", "Text size", nil, ["font"]),
        r(.appearance, .look, "Fine-tune", .fineTune, "appearance.animationSpeed", "Animation speed", nil, ["faster", "slower"]),
        r(.appearance, .look, "Fine-tune", .fineTune, "appearance.albumArtGlow", "Album-art glow", "Soft light from the cover behind the player."),
        r(.appearance, .look, "Fine-tune", .fineTune, "appearance.attentionEdgeGlow", "Edge glow when something needs you"),
        r(.appearance, .look, "Fine-tune", .fineTune, "appearance.shadow", "Shadow under the island"),

        // Activities › Music
        r(.music, .activities, "Music", nil, "activities.music", "Music", "Now playing, controls and album art in the island.", ["now playing", "video", "netflix", "youtube", "media"]),
        r(.music, .activities, "Music", .music, "music.sources", "Sources", nil, ["apple music", "spotify", "connect", "browser"]),
        r(.music, .activities, "Music", .music, "music.lyrics", "Show lyrics", "The current line under the song. Sends the title and artist to LRCLIB.", ["karaoke"]),
        r(.music, .activities, "Music", .music, "music.lyricsInCompact", "Lyric line in the closed island"),
        r(.music, .activities, "Music", .music, "music.onlineCovers", "Find missing covers online", "Off by default. Sends the song title and artist to Apple to find album art.", ["album art", "artwork", "cover", "image"]),
        r(.music, .activities, "Music", .music, "music.trackChangePeek", "Peek when the song changes", "Shows the new song for a few seconds, then tucks away."),
        r(.music, .activities, "Music", .music, "music.upNextPeek", "Peek before the next song", "10 seconds before the end, when the app shares its queue.", ["queue"]),
        r(.music, .activities, "Music", .music, "music.ytmCompanion", "YouTube Music companion app", "Pear Desktop or YTMDesktop, over their local API."),
        r(.music, .activities, "Music", .music, "music.ignoredApps", "Ignored apps", "Apps whose sound never shows in the island."),

        // Activities › Devices
        r(.liveActivities, .activities, "Devices", nil, "activities.devices", "Devices & batteries", "AirPods, keyboards and other Bluetooth devices.", ["airpods", "bluetooth", "airdrop", "airplay", "focus"]),
        r(.liveActivities, .activities, "Devices", .devices, "live.modes", "Per device and event", "Peek shows a card; Silent only updates the dot; Off hides it."),
        r(.liveActivities, .activities, "Devices", .devices, "live.respectFocus", "Quiet in a Focus", "Device peeks become dots while a Focus is on.", ["do not disturb"]),
        r(.liveActivities, .activities, "Devices", .devices, "live.overFullScreen", "Show over full-screen apps", "Otherwise device peeks wait as dots.", ["full screen"]),
        r(.liveActivities, .activities, "Devices", .devices, "live.playSounds", "Device sounds", "A soft pop when AirPods or other devices connect.", ["sound"]),
        r(.liveActivities, .activities, "Devices", .devices, "live.hiddenDevices", "Hidden devices", nil, ["ignored devices"]),

        // Activities › Battery & HUDs
        r(.batteryAndHUDs, .activities, "Battery & HUDs", nil, "activities.battery", "Battery & HUDs", "Volume, brightness and battery replace the macOS pop-ups.", ["hud", "charging", "power"]),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "huds.volume", "Volume", nil, ["sound hud"]),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "huds.brightness", "Brightness"),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "huds.keyboardBacklight", "Keyboard backlight"),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "huds.style", "HUD style", nil, ["bar", "ring"]),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "huds.suppressSystemHUD", "Hide the macOS pop-ups", "Needs Accessibility, so PulseNotch can catch the keys.", ["accessibility"]),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "battery.visibility", "Show battery"),
        r(.batteryAndHUDs, .activities, "Battery & HUDs", .battery, "battery.keepCharging", "Stay while charging", "The level stays in the notch until you unplug. Agents and music come first.", ["charger", "plugged in", "power"]),
        r(.liveActivities, .activities, "Battery & HUDs", .battery, "live.batteryLowPercent", "Low battery at", nil, ["battery warning"]),
        r(.liveActivities, .activities, "Battery & HUDs", .battery, "live.batteryCriticalPercent", "Critical at", "The island glows red below this."),
        r(.liveActivities, .activities, "Battery & HUDs", .battery, "live.fullyChargedNotice", "Fully-charged notice"),

        // Activities › the rest
        r(.calendar, .activities, "Calendar", nil, "activities.calendar", "Calendar", "Your next meeting, with a Join button and a countdown.", ["meeting", "event"]),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.access", "Calendar access", "Read on this Mac only. Nothing leaves it.", ["permission", "eventkit"]),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.hidden", "Calendars", "Tap one to hide it.", ["hide calendar", "choose calendars"]),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.leadMinutes", "Peek before a meeting", "The island shows the meeting with a countdown.", ["reminder", "heads-up", "lead time"]),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.joinButton", "Join button", "Shown when the event has a Zoom, Meet, Teams or Webex link.", ["zoom", "google meet", "teams", "webex"]),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.ignoreAllDay", "Skip all-day events", "Holidays and birthdays never peek."),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.ignoreDeclined", "Skip declined events"),
        r(.calendar, .activities, "Calendar", .calendar, "calendar.hideDuringCalls", "Quiet during calls", "No meeting peek while your camera or mic is on."),
        r(.activities, .activities, "Peeks", nil, "activities.peekDuration", "Peek length", "How long a short peek (a device, a finished agent) stays.", ["duration", "how long"]),
        r(.activities, .activities, "Peeks", nil, "activities.keepFinishedHours", "Keep finished agent sessions", "How long they stay under Completed.", ["history", "completed"]),
        r(.developer, .activities, "Commands", nil, "activities.commands", "Commands", "Builds, tests and scripts you start with pn run.", ["command watcher", "terminal", "build"]),
        r(.developer, .activities, "Commands", .commands, "developer.cli", "pn command-line tool", nil, ["cli", "shell"]),
        r(.developer, .activities, "Commands", .commands, "developer.mcp", "MCP server", "Lets any MCP client show status in the island.", ["mcp"]),
        r(.activities, .activities, "Who goes first", nil, "activities.priorityOrder", "Who goes first", "When several things want the island, the first one wins. Drag to reorder.", ["priority", "order", "reorder"]),
        r(.activities, .activities, "Two at once", nil, "activities.companionBubble", "Second activity beside the notch", "Two live things at once: the second gets its own small bubble.", ["split island", "two activities"]),
        r(.activities, .activities, "Two at once", nil, "activities.preferMusicInBubble", "Music goes in the bubble", "When music and something else are live, the album cover moves beside the notch."),

        // Agents
        r(.agents, .agents, "Your agents", nil, "agents.modes", "Your agents", "Observe shows what they do. Decide lets you answer permission requests from the notch.", ["claude", "codex", "copilot", "cursor", "observe", "decide", "hooks"]),
        r(.agents, .agents, "Your agents", nil, "agents.otherAgents", "Custom agents & scripts", "Local API and MCP · can never approve.", ["mcp", "script"]),
        r(.agents, .agents, "Usage", nil, "agents.dailyUsage", "Count today's tokens and spend", "Reads only the token counts in Claude Code's and Codex's own logs, on this Mac. Spend is an estimate at API prices.", ["usage", "cost", "money", "tokens", "spend"]),
        r(.agents, .agents, "Usage", nil, "agents.claudeLimits", "Claude Code's limits", "Shows what's left of the 5-hour and weekly limits. Adds PulseNotch to Claude Code's status line.", ["limit", "statusline", "ring"]),
        r(.agents, .agents, "Approvals", nil, "agents.decisionTimeoutSeconds", "Decision timeout", "How long the notch waits for your answer.", ["timeout", "approve", "permission"]),
        r(.agents, .agents, "Approvals", nil, "agents.riskySecondAllow", "Risky commands need a second Allow", "rm -rf, force push, sudo, curl | sh…"),
        r(.agents, .agents, "Approvals", nil, "agents.denyWithReason", "Deny with a reason", "What you type goes back to the agent so it can change course."),
        r(.agents, .agents, "Approvals", nil, "agents.typeReplies", "Type replies into the terminal", "tmux, iTerm2 or Terminal. Needs Automation permission."),
        r(.agents, .agents, "Local API", .api, "agents.httpAPI", "Local API", "For scripts and custom agents, with a secret token.", ["http", "port", "token"]),

        // Controls
        r(.interaction, .controls, "Gestures", nil, "interaction.openTrigger", "Open on hover", "Rest the pointer on the island to open it. Off: click to open.", ["hover", "click"]),
        r(.interaction, .controls, "Gestures", nil, "interaction.hoverShows", "Hover shows", "Strip: the song and today's AI usage; click for the rest. Without usage, the island opens.", ["strip", "usage", "hover"]),
        r(.interaction, .controls, "Gestures", nil, "interaction.hoverDelayMs", "Hover delay", "How long the pointer rests before the island opens."),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.closeDelayMs", "Close after the pointer leaves"),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.hoverPrePulse", "Swell while you hover", "The island grows a little while the pointer rests on it."),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.openPeekOnHover", "Open a peek when you hover it"),
        r(.interaction, .controls, "More gestures", nil, "interaction.moreGestures", "More gestures", "Close delay, swell on hover and trackpad swipes.", ["trackpad", "swipe"]),
        r(.interaction, .controls, "Gestures", nil, "interaction.haptics", "Haptics", "A light tap on the trackpad for confirmations.", ["force touch"]),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.swipeToOpenClose", "Swipe down to open, up to close", "Two fingers, with the pointer on the notch.", ["gesture"]),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.swipeToSkipTracks", "Swipe sideways to skip tracks", nil, ["gesture", "next track"]),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.scrollForVolume", "Scroll wheel over the island changes volume", "A mouse wheel only; trackpad swipes still open and close.", ["volume", "mouse"]),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.escCloses", "Esc closes the island", "Needs Accessibility, so macOS shares the key. In Keyboard Mode Esc always works.", ["escape", "close"]),
        r(.interaction, .controls, "More gestures", .gestures, "interaction.twoFingerQuickMenu", "Two-finger click for the quick menu", nil, ["right click", "context menu"]),
        r(.shortcuts, .controls, "Shortcuts", nil, "shortcuts.global", "Shortcuts", "Click a shortcut to change it. Esc cancels; ⌫ removes it.", ["hotkey", "keyboard", "keys"]),
        r(.shortcuts, .controls, "Shortcuts", .otherKeys, "shortcuts.permission", "More keys", "Permission card and open-island keys. Allow waits 400 ms, so a stray key can never approve.", ["allow", "deny"]),
        r(.shortcuts, .controls, "Shortcuts", .otherKeys, "shortcuts.open", "While the island is open", nil, ["play", "lyrics"]),
        r(.alerts, .controls, "Alerts", nil, "alerts.quietWhenFrontmost", "Quiet when the agent's window is in front", "No peek or sound if you're already looking at it."),
        r(.alerts, .controls, "Alerts", nil, "alerts.respectFocus", "Respect Focus", "During a Focus, only requests that need you can peek.", ["do not disturb"]),
        r(.alerts, .controls, "Alerts", nil, "alerts.remindAfterMinutes", "Remind about unanswered requests", "Pulses again if you haven't answered, with a haptic tap.", ["escalate"]),

        // Privacy
        r(.privacy, .privacy, "Permissions", nil, "privacy.permissions", "Permissions", "Asked once, in one go. macOS remembers each answer.", ["accessibility", "bluetooth", "calendar", "microphone", "automation", "setup", "downloads", "focus"]),
        r(.privacy, .privacy, "Screen sharing", nil, "privacy.hideWhileSharing", "Keep the island out of screen shares", "Screen sharing, recordings and screenshots skip it.", ["screen recording", "zoom share", "screenshot", "privacy"]),
        r(.alerts, .controls, "Sounds", nil, "sounds.enabled", "Play sounds", "Needs you, Finished and Failed each have a sound.", ["sound", "audio", "chime"]),
        r(.alerts, .controls, "Sounds", nil, "sounds.set", "Sound set", "Picking a set fills the three sounds below.", ["sound"]),
        r(.alerts, .controls, "Sounds", nil, "sounds.volume", "Volume", nil, ["loudness"]),
        r(.alerts, .controls, "Sounds", nil, "sounds.events", "Sound for each event", nil, ["needs you sound", "finished sound", "failed sound"]),
        r(.privacy, .privacy, "Agent history", nil, "privacy.clearHistory", "Agent history", "Recent steps, messages and replies, kept in memory until you quit.", ["delete", "forget"]),
        r(.general, .privacy, "Developer", .developer, "general.settingsFile", "Back up settings", "Move your setup to another Mac.", ["export", "import", "backup"]),
        r(.general, .privacy, "Developer", .developer, "general.restore", "Restore defaults", "Agent hooks, connected sources and the API token are kept.", ["reset"]),
        r(.developer, .privacy, "Developer", nil, "developer.section", "Developer", "Backups, restore defaults, the event simulator and logs.", ["debug"]),
        r(.developer, .privacy, "Developer", .developer, "developer.simulate", "Simulate a session", "Drives a scripted session into the island, for trying things out.", ["test", "demo"]),
        r(.developer, .privacy, "Developer", .developer, "developer.logs", "Logs", "Never includes commands, paths or messages.", ["console", "debug"]),
        r(.about, .privacy, "About", nil, "about.version", "Version", nil, ["update", "about"]),
        r(.about, .privacy, "About", nil, "about.acknowledgements", "Acknowledgements", nil, ["licence", "license", "credits", "open source"]),
    ]

    private static let byID: [String: SettingsRowInfo] = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })

    public static func row(_ id: String) -> SettingsRowInfo? { byID[id] }

    /// Search: rows whose label, description, section, tab or synonyms contain every word.
    public static func search(_ query: String) -> [SettingsRowInfo] {
        let words = query.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        func matches(_ r: SettingsRowInfo) -> Bool {
            let hay = ([r.label, r.detail ?? "", r.section, r.tab.title] + r.synonyms + r.page.synonyms).joined(separator: " ").lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        // Label hits first, then the rest in tab order.
        let hits = rows.filter(matches)
        let label = hits.filter { r in words.allSatisfy { r.label.lowercased().contains($0) } }
        return label + hits.filter { !label.contains($0) }
    }
}
