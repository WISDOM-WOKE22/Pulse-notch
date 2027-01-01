import Foundation

// Every setting PulseNotch stores, with its default from SETTINGS.md §3.
// Keys are added here when the module that uses them is built (BUILD_PLAN.md); the names are
// stable forever, because exported settings files and migrations refer to them.

// MARK: Value types

public enum DisplayChoice: String, SettingValue, CaseIterable { case builtIn, main, all, withPointer }
public enum NoNotchBehavior: String, SettingValue, CaseIterable { case pill, hide }
public enum IslandStyle: String, SettingValue, CaseIterable { case black, glass, tinted }
public enum AccentChoice: String, SettingValue, CaseIterable {
    case multicolor, blue, purple, pink, red, orange, yellow, green, graphite
}
public enum WindowAppearance: String, SettingValue, CaseIterable { case auto, light, dark }
public enum IslandSize: String, SettingValue, CaseIterable {
    /// See IslandDimensions for the sizes. Custom = the width and height sliders.
    case minimal, compact, standard, large, custom
}
public enum MotionStyle: String, SettingValue, CaseIterable { case lively, calm, minimal }
/// What resting the pointer on the island shows.
public enum HoverShows: String, SettingValue, CaseIterable { case strip, island }
public enum OpenTrigger: String, SettingValue, CaseIterable { case hover, click }
public enum PeekDuration: String, SettingValue, CaseIterable {
    case short, normal, long
    public var seconds: Double { switch self { case .short: 2; case .normal: 4; case .long: 6 } }
    /// How much every peek's own length is stretched (NotchStateStore.peekScale).
    public var scale: Double { switch self { case .short: 0.6; case .normal: 1; case .long: 1.6 } }
}
public enum ActivityMode: String, SettingValue, CaseIterable { case peek, silent, off }
public enum AgentMode: String, SettingValue, CaseIterable { case off, observe, decide }
public enum HUDStyle: String, SettingValue, CaseIterable { case bar, ring, number }
public enum BatteryVisibility: String, SettingValue, CaseIterable { case always, whenLow, never }
public enum SoundSet: String, SettingValue, CaseIterable { case soft, classic, minimal }
public enum UpdateChannel: String, SettingValue, CaseIterable { case stable, beta }
public enum AwayService: String, SettingValue, CaseIterable { case ntfy, pushover }

/// A global keyboard shortcut: a virtual key code (kVK_*) and Carbon modifier flags.
public struct Shortcut: SettingValue, Hashable {
    public var keyCode: Int
    public var modifiers: Int
    public init(keyCode: Int, modifiers: Int) { self.keyCode = keyCode; self.modifiers = modifiers }
}

/// The global shortcuts the user can record (SETTINGS S11 "Anywhere").
public enum ShortcutAction: String, SettingValue, CaseIterable, Sendable {
    case toggleIsland, nextWaiting, keyboardMode, presenting, pauseHour, identifySong
}

// MARK: Keys

public enum Settings {
    // S01 General
    public static let launchAtLogin = SettingKey("general.launchAtLogin", default: true)
    public static let showMenuBarIcon = SettingKey("general.showMenuBarIcon", default: true)
    public static let autoUpdate = SettingKey("general.autoUpdate", default: true)
    public static let display = SettingKey("general.display", default: DisplayChoice.builtIn)
    public static let noNotchBehavior = SettingKey("general.noNotchBehavior", default: NoNotchBehavior.pill)
    public static let hideInFullScreen = SettingKey("general.hideInFullScreen", default: false)
    /// F1: on displays without a notch, show the pill even when nothing is happening.
    public static let alwaysShowPill = SettingKey("general.alwaysShowPill", default: false)
    public static let hugCameraIsland = SettingKey("general.hugCameraIsland", default: true)
    /// When set and in the future, the island is paused (permission requests still show).
    public static let pausedUntil = SettingKey<Date?>("general.pausedUntil", default: nil)
    public static let presenting = SettingKey("general.presenting", default: false)
    /// Last "Check for updates" result shown next to the button (set by the updater).
    public static let lastUpdateCheck = SettingKey<Date?>("general.lastUpdateCheck", default: nil)

    // S02 Appearance
    public static let islandStyle = SettingKey("appearance.islandStyle", default: IslandStyle.black)
    public static let accent = SettingKey("appearance.accent", default: AccentChoice.multicolor)
    public static let windowAppearance = SettingKey("appearance.window", default: WindowAppearance.auto)
    public static let islandSize = SettingKey("appearance.size", default: IslandSize.standard)
    /// Custom size only: open width in points, and height as a factor of each module's own height.
    public static let islandWidth = SettingKey("appearance.width", default: 632.0)
    public static let islandHeight = SettingKey("appearance.height", default: 1.0)
    public static let cornerRoundness = SettingKey("appearance.cornerRoundness", default: 0.62)
    public static let textScale = SettingKey("appearance.textScale", default: 1.0)
    public static let albumArtGlow = SettingKey("appearance.albumArtGlow", default: true)
    public static let attentionEdgeGlow = SettingKey("appearance.attentionEdgeGlow", default: true)
    public static let islandShadow = SettingKey("appearance.shadow", default: true)
    public static let motionStyle = SettingKey("appearance.motionStyle", default: MotionStyle.lively)
    public static let animationSpeed = SettingKey("appearance.animationSpeed", default: 1.0)
    public static let followReduceMotion = SettingKey("appearance.followReduceMotion", default: true)

    // S03 Interaction
    public static let openTrigger = SettingKey("interaction.openTrigger", default: OpenTrigger.hover)
    public static let hoverShows = SettingKey("interaction.hoverShows", default: HoverShows.strip)
    public static let hoverDelayMs = SettingKey("interaction.hoverDelayMs", default: 150)
    public static let closeDelayMs = SettingKey("interaction.closeDelayMs", default: 400)
    public static let hoverPrePulse = SettingKey("interaction.hoverPrePulse", default: true)
    public static let openPeekOnHover = SettingKey("interaction.openPeekOnHover", default: true)
    public static let swipeToOpenClose = SettingKey("interaction.swipeToOpenClose", default: true)
    public static let swipeToSkipTracks = SettingKey("interaction.swipeToSkipTracks", default: true)
    public static let twoFingerQuickMenu = SettingKey("interaction.twoFingerQuickMenu", default: true)
    public static let scrollForVolume = SettingKey("interaction.scrollForVolume", default: false)
    public static let haptics = SettingKey("interaction.haptics", default: false)
    /// AGENTS.md §9 rung 4: type replies into the agent's terminal (tmux / iTerm2 / Terminal). Off by default.
    public static let dailyUsage = SettingKey("agents.dailyUsage", default: true)
    public static let typeRepliesInTerminal = SettingKey("agents.typeReplies", default: false)
    /// F3.4 local HTTP API on 127.0.0.1 (bearer token). Off by default.
    public static let localHTTPAPI = SettingKey("agents.httpAPI", default: false)
    public static let holdToConfirmRisky = SettingKey("interaction.holdToConfirmRisky", default: false)
    public static let escClosesIsland = SettingKey("interaction.escCloses", default: true)

    // S04 Activities
    public static let disabledCategories = SettingKey("activities.disabledCategories", default: [ActivityCategory]())
    /// A second ongoing activity in a bubble right of the compact island (on by default).
    public static let companionBubble = SettingKey("activities.companionBubble", default: true)
    /// Music goes to the bubble when another ongoing activity is live (on by default).
    public static let preferMusicInBubble = SettingKey("activities.preferMusicInBubble", default: true)
    public static let priorityOrder = SettingKey("activities.priorityOrder", default: PriorityOrder.default.reorderable)
    public static let peekDuration = SettingKey("activities.peekDuration", default: PeekDuration.normal)
    public static let keepFinishedHours = SettingKey("activities.keepFinishedHours", default: 1.0)
    public static let mergeFinishes = SettingKey("activities.mergeFinishes", default: true)

    // S05 Live Activities › Behaviour
    public static let livePlaySounds = SettingKey("live.playSounds", default: false)
    public static let liveOverFullScreen = SettingKey("live.overFullScreen", default: false)
    public static let liveRespectFocus = SettingKey("live.respectFocus", default: true)

    // S05 Live Activities
    public static let batteryLowPercent = SettingKey("live.batteryLowPercent", default: 20)
    public static let batteryCriticalPercent = SettingKey("live.batteryCriticalPercent", default: 10)
    public static let fullyChargedNotice = SettingKey("live.fullyChargedNotice", default: true)
    public static let liveActivityModes = SettingKey("live.modes", default: [
        "airpods": ActivityMode.peek, "bluetooth": .peek, "airplay": .peek, "airdrop": .peek,
        "charging": .silent, "batteryLowFull": .peek, "focus": .silent, "songIdentified": .peek,
    ])
    public static let hiddenDevices = SettingKey("live.hiddenDevices", default: [String]())
    /// Bluetooth, Downloads (AirDrop) and Focus need system permission. Their services start only
    /// after the user agreed in onboarding / Settings (M4), so a launch never raises surprise prompts.
    public static let deviceAccessGranted = SettingKey("live.deviceAccess", default: false)
    /// The in-island consent (L27) was shown and answered, so it never asks again.
    public static let deviceAccessAsked = SettingKey("live.deviceAccessAsked", default: false)
    /// The one-time permission set-up (F8, Figma Settings v2 · 10) was shown: it never opens by
    /// itself again, only from Settings › Privacy.
    public static let permissionsSetupShown = SettingKey("setup.permissionsShown", default: false)
    /// The Downloads folder was asked for once (macOS offers no way to read that status silently).
    public static let downloadsAsked = SettingKey("setup.downloadsAsked", default: false)

    // S06 Music (MUSIC.md §9)
    public static let musicInIsland = SettingKey("music.showInIsland", default: true)
    /// Off until the user accepts the consent card (M08); turning it off clears the lyrics cache.
    public static let lyricsEnabled = SettingKey("music.lyrics", default: false)
    /// Look up a cover online when the player gives none (title and artist go to Apple). Off by default.
    public static let onlineCovers = SettingKey("music.onlineCovers", default: false)
    public static let lyricsInCompact = SettingKey("music.lyricsInCompact", default: false)
    public static let upNextPeek = SettingKey("music.upNextPeek", default: true)
    public static let trackChangePeek = SettingKey("music.trackChangePeek", default: true)
    /// Bundle ids whose playback is ignored (e.g. video players).
    public static let ignoredMusicApps = SettingKey("music.ignoredApps", default: [String]())
    /// Opt-in local companion APIs (Pear Desktop, YTMDesktop).
    public static let youTubeMusicCompanion = SettingKey("music.ytmCompanion", default: false)

    // S07 Agents
    public static let agentModes = SettingKey("agents.modes", default: [String: AgentMode]())
    public static let decisionTimeoutSeconds = SettingKey("agents.decisionTimeoutSeconds", default: 60)
    public static let denyWithReason = SettingKey("agents.denyWithReason", default: true)
    public static let liveStepLine = SettingKey("agents.liveStepLine", default: true)
    public static let usageRings = SettingKey("agents.usageRings", default: true)
    public static let planProgressRing = SettingKey("agents.planProgressRing", default: true)

    // S08 Calendar
    /// Calendar identifiers the user unticked (all calendars show by default).
    public static let hiddenCalendars = SettingKey("calendar.hidden", default: [String]())
    public static let meetingLeadMinutes = SettingKey("calendar.leadMinutes", default: 2)
    public static let meetingJoinButton = SettingKey("calendar.joinButton", default: true)
    public static let ignoreAllDay = SettingKey("calendar.ignoreAllDay", default: true)
    public static let ignoreDeclined = SettingKey("calendar.ignoreDeclined", default: true)
    public static let hideDuringCalls = SettingKey("calendar.hideDuringCalls", default: true)

    // S09 Battery & HUDs
    public static let volumeHUD = SettingKey("huds.volume", default: true)
    public static let brightnessHUD = SettingKey("huds.brightness", default: true)
    public static let keyboardBacklightHUD = SettingKey("huds.keyboardBacklight", default: true)
    public static let hudStyle = SettingKey("huds.style", default: HUDStyle.bar)
    /// F4: hide the macOS volume/brightness HUD (needs Accessibility). Off by default.
    public static let suppressSystemHUD = SettingKey("huds.suppressSystemHUD", default: false)
    public static let batteryVisibility = SettingKey("battery.visibility", default: BatteryVisibility.whenLow)
    /// Charging stays in the notch (or the bubble) until the Mac is unplugged.
    public static let keepCharging = SettingKey("battery.keepCharging", default: true)
    public static let batteryShowPercent = SettingKey("battery.showPercent", default: true)
    public static let chargingAnimation = SettingKey("battery.chargingAnimation", default: true)
    public static let showDeviceBatteries = SettingKey("battery.showDevices", default: true)

    // S10 Alerts & Sounds
    public static let quietWhenFrontmost = SettingKey("alerts.quietWhenFrontmost", default: true)
    public static let respectFocus = SettingKey("alerts.respectFocus", default: true)
    public static let remindAfterMinutes = SettingKey("alerts.remindAfterMinutes", default: 2)
    public static let playSounds = SettingKey("sounds.enabled", default: true)
    public static let soundVolume = SettingKey("sounds.volume", default: 0.45)
    public static let soundSet = SettingKey("sounds.set", default: SoundSet.soft)
    /// Per event ("needsYou", "finished", "failed"): a macOS system sound name.
    public static let eventSounds = SettingKey("sounds.events", default: ["needsYou": "Glass", "finished": "Tink", "failed": "Basso"])
    public static let awayMode = SettingKey("away.enabled", default: false)
    public static let awayService = SettingKey("away.service", default: AwayService.ntfy)
    public static let awayIncludeAgentName = SettingKey("away.includeAgentName", default: false)

    // S11 Keyboard & Shortcuts (nil = no shortcut)
    public static let shortcuts = SettingKey("shortcuts.global", default: [
        ShortcutAction.toggleIsland.rawValue: Shortcut(keyCode: 45, modifiers: 0x1000 | 0x0800),   // ⌃⌥N
        ShortcutAction.nextWaiting.rawValue: Shortcut(keyCode: 49, modifiers: 0x1000 | 0x0800),    // ⌃⌥Space
        ShortcutAction.keyboardMode.rawValue: Shortcut(keyCode: 40, modifiers: 0x1000 | 0x0800),   // ⌃⌥K
        ShortcutAction.presenting.rawValue: Shortcut(keyCode: 35, modifiers: 0x1000 | 0x0800),     // ⌃⌥P
        ShortcutAction.identifySong.rawValue: Shortcut(keyCode: 1, modifiers: 0x1000 | 0x0800),    // ⌃⌥S
    ])

    // S12 Privacy (everything that leaves the Mac is off)
    public static let hideWhileSharing = SettingKey("privacy.hideWhileSharing", default: true)
    public static let crashReports = SettingKey("privacy.crashReports", default: false)
    public static let usageCounts = SettingKey("privacy.usageCounts", default: false)

    // S13 Developer
    public static let commandTracking = SettingKey("developer.commandTracking", default: false)
    public static let commandMinSeconds = SettingKey("developer.commandMinSeconds", default: 10)
    public static let debugLogging = SettingKey("developer.debugLogging", default: false)

    // S14 Stats
    public static let dailySummary = SettingKey("stats.dailySummary", default: false)
    /// Minutes after midnight (18:00).
    public static let dailySummaryMinute = SettingKey("stats.dailySummaryMinute", default: 18 * 60)

    // S15 About
    public static let updateChannel = SettingKey("about.updateChannel", default: UpdateChannel.stable)
    public static let installUpdatesAutomatically = SettingKey("about.installAutomatically", default: true)

    /// Every registered key, for export/import and Restore Defaults.
    public static let all: [AnySettingKey] = [
        .init(launchAtLogin), .init(showMenuBarIcon), .init(autoUpdate), .init(display),
        .init(noNotchBehavior), .init(hideInFullScreen), .init(alwaysShowPill), .init(hugCameraIsland), .init(pausedUntil),
        .init(presenting),
        .init(islandStyle), .init(accent), .init(windowAppearance), .init(islandSize), .init(islandWidth), .init(islandHeight),
        .init(cornerRoundness), .init(textScale), .init(albumArtGlow), .init(attentionEdgeGlow),
        .init(islandShadow), .init(motionStyle), .init(animationSpeed), .init(followReduceMotion),
        .init(openTrigger), .init(hoverShows), .init(hoverDelayMs), .init(closeDelayMs), .init(hoverPrePulse),
        .init(openPeekOnHover), .init(swipeToOpenClose), .init(swipeToSkipTracks),
        .init(twoFingerQuickMenu), .init(scrollForVolume), .init(haptics), .init(typeRepliesInTerminal), .init(dailyUsage), .init(localHTTPAPI), .init(holdToConfirmRisky),
        .init(escClosesIsland),
        .init(disabledCategories), .init(priorityOrder), .init(companionBubble), .init(preferMusicInBubble), .init(peekDuration),
        .init(keepFinishedHours), .init(mergeFinishes),
        .init(batteryLowPercent), .init(batteryCriticalPercent), .init(fullyChargedNotice),
        .init(liveActivityModes), .init(hiddenDevices), .init(deviceAccessGranted), .init(deviceAccessAsked), .init(permissionsSetupShown), .init(downloadsAsked),
        .init(musicInIsland), .init(lyricsEnabled), .init(lyricsInCompact), .init(upNextPeek),
        .init(trackChangePeek), .init(ignoredMusicApps), .init(youTubeMusicCompanion), .init(onlineCovers),
        .init(agentModes), .init(decisionTimeoutSeconds), .init(denyWithReason), .init(liveStepLine),
        .init(usageRings), .init(planProgressRing),
        .init(volumeHUD), .init(brightnessHUD), .init(keyboardBacklightHUD), .init(hudStyle), .init(suppressSystemHUD),
        .init(batteryVisibility), .init(keepCharging), .init(batteryShowPercent), .init(chargingAnimation),
        .init(quietWhenFrontmost), .init(respectFocus), .init(remindAfterMinutes),
        .init(playSounds), .init(soundVolume),
        .init(lastUpdateCheck), .init(livePlaySounds), .init(liveOverFullScreen), .init(liveRespectFocus),
        .init(hiddenCalendars), .init(meetingLeadMinutes), .init(meetingJoinButton), .init(ignoreAllDay), .init(ignoreDeclined),
        .init(hideDuringCalls), .init(showDeviceBatteries), .init(soundSet), .init(eventSounds), .init(awayMode), .init(awayService),
        .init(awayIncludeAgentName), .init(shortcuts), .init(hideWhileSharing), .init(crashReports), .init(usageCounts),
        .init(commandTracking), .init(commandMinSeconds), .init(debugLogging), .init(dailySummary), .init(dailySummaryMinute),
        .init(updateChannel), .init(installUpdatesAutomatically),
    ]
}

extension SettingsStore {
    /// The arbiter config implied by the current settings.
    public var arbiterConfig: ArbiterConfig {
        ArbiterConfig(order: PriorityOrder(self[Settings.priorityOrder]),
                      disabledCategories: Set(self[Settings.disabledCategories]),
                      pausedUntil: self[Settings.pausedUntil],
                      companionEnabled: self[Settings.companionBubble],
                      preferMusicCompanion: self[Settings.preferMusicInBubble])
    }
}
