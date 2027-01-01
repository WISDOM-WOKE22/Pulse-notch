import SwiftUI
import PNCore

/// What only the app knows, handed to Settings so this module stays free of feature modules:
/// agents and their hooks, the API token, hidden devices' names, and actions that need services.
/// Every closure has a harmless default, so pages render in tests and previews.
@MainActor
@Observable
public final class SettingsContext {
    public struct AgentRow: Identifiable, Equatable, Sendable {
        public var id: String          // wire name, e.g. "claude-code"
        public var name: String
        public var logoAsset: String?
        public var canDecide: Bool
        public var mode: AgentMode
        /// Hooks installed in the agent's user config.
        public var installed: Bool
        /// The agent's CLI was found on this Mac.
        public var detected: Bool
        /// Set when the adapter isn't ready (e.g. "Waiting for confirmed hook docs").
        public var unavailableReason: String?
        /// Installed hooks differ from what this version installs (Figma › Settings v2 · 04b).
        public var needsUpdate: Bool

        public init(id: String, name: String, logoAsset: String?, canDecide: Bool, mode: AgentMode,
                    installed: Bool, detected: Bool, unavailableReason: String? = nil, needsUpdate: Bool = false) {
            self.id = id; self.name = name; self.logoAsset = logoAsset; self.canDecide = canDecide
            self.mode = mode; self.installed = installed; self.detected = detected; self.unavailableReason = unavailableReason
            self.needsUpdate = needsUpdate
        }
    }

    public struct MusicSourceRow: Identifiable, Equatable, Sendable {
        public var id: String          // bundle id
        public var name: String
        public var logoAsset: String?
        public var status: String      // "Connected", "Allowed", "Not running"…
        public init(id: String, name: String, logoAsset: String?, status: String) {
            self.id = id; self.name = name; self.logoAsset = logoAsset; self.status = status
        }
    }

    public struct StatsDay: Identifiable, Equatable, Sendable {
        public var id: String { label }
        public var label: String
        public var agentMinutes: Double
        public var waitingMinutes: Double
        public init(label: String, agentMinutes: Double, waitingMinutes: Double) {
            self.label = label; self.agentMinutes = agentMinutes; self.waitingMinutes = waitingMinutes
        }
    }

    public var version = "dev"
    public var build = ""

    // Agents
    public var agents: [AgentRow] = []
    /// Claude Code's status line passes its usage limits on to PulseNotch.
    public var claudeLimitsConnected = false
    public var setUpClaudeLimits: (Bool) -> Void = { _ in }
    public var refreshAgents: () -> Void = {}
    public var setAgentMode: (String, AgentMode) -> Void = { _, _ in }
    /// Install (true) or remove (false) hooks: the app shows the diff preview and confirms.
    public var setUpAgent: (String, Bool) -> Void = { _, _ in }
    public var runChecks: (String) -> Void = { _ in }
    public var showOtherAgentsSetup: () -> Void = {}
    public var apiPort = 0
    public var copyAPIExample: () -> Void = {}
    public var apiTokenPreview: () -> String? = { nil }
    public var rotateAPIToken: () -> Void = {}
    public var clearAgentHistory: () -> Void = {}
    public var onDecisionTimeoutChange: (Int) -> Void = { _ in }

    // Music
    public var musicSources: [MusicSourceRow] = []
    public var refreshMusicSources: () -> Void = {}
    public var connectMusicSource: (String) -> Void = { _ in }

    // Devices
    public var deviceName: (String) -> String? = { _ in nil }

    // Calendar (F7)
    public enum CalendarAccess: Sendable, Equatable { case notDetermined, granted, denied }
    public struct CalendarRow: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var colorHex: String
        public init(id: String, title: String, colorHex: String) { self.id = id; self.title = title; self.colorHex = colorHex }
    }
    public var calendarAccess: CalendarAccess = .notDetermined
    public var calendars: [CalendarRow] = []
    public var requestCalendarAccess: () -> Void = {}
    public var grantDeviceAccess: () -> Void = {}
    /// Opens the one-time permission set-up window again (Settings › Privacy).
    public var openPermissionSetup: () -> Void = {}

    // Island
    /// Pulses the real island (hover / close delay preview).
    public var pulseIsland: () -> Void = {}
    public var shortcutsInUse: Set<ShortcutAction> = []
    /// Actions whose shortcut macOS refused (taken by another app).
    public var shortcutConflicts: Set<ShortcutAction> = []
    /// While a shortcut field records, global shortcuts are paused so the keys reach the field.
    public var setShortcutsSuspended: (Bool) -> Void = { _ in }

    // Developer
    public var cliPath: String?
    public var showLogs: () -> Void = {}
    public var simulations: [String] = []
    public var simulate: (String) -> Void = { _ in }

    // Stats
    public var statsWeek: [StatsDay] = []
    public var statsTotals: [(String, String)] = []
    public var resetStats: () -> Void = {}

    public init() {}
}
