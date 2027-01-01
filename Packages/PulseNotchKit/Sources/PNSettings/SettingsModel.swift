import SwiftUI
import PNCore

/// The six tabs of Settings v2 (Figma › Settings v2): the old 15 pages folded into what people
/// look for. Deep links still name the old pages; each maps to its tab.
public enum SettingsTab: String, CaseIterable, Sendable {
    case home, look, activities, agents, controls, privacy

    public var title: String {
        switch self {
        case .home: "Home"
        case .look: "Look"
        case .activities: "Activities"
        case .agents: "Agents"
        case .controls: "Controls"
        case .privacy: "Privacy"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .look: "paintpalette"
        case .activities: "square.grid.2x2"
        case .agents: "sparkles"
        case .controls: "command"
        case .privacy: "shield"
        }
    }

    /// Tile colour for search results.
    var tint: Color {
        switch self {
        case .home: Color(white: 0.42)
        case .look: Color(red: 0.55, green: 0.49, blue: 1.0)
        case .activities: Color(red: 1.0, green: 0.62, blue: 0.04)
        case .agents: Color(red: 0.55, green: 0.49, blue: 1.0)
        case .controls: Color(red: 0.04, green: 0.52, blue: 1.0)
        case .privacy: Color(red: 0.19, green: 0.82, blue: 0.35)
        }
    }
}

extension SettingsPage {
    /// Where an old page (deep links, the island's menus) lives now.
    public var tab: SettingsTab {
        switch self {
        case .general: .home
        case .appearance: .look
        case .interaction, .alerts, .shortcuts: .controls
        case .activities, .liveActivities, .music, .calendar, .batteryAndHUDs: .activities
        case .agents: .agents
        case .privacy, .developer, .stats, .about: .privacy
        }
    }

    /// The foldable card an old page opens, if it's one card of its tab.
    var card: SettingsCard? {
        switch self {
        case .music: .music
        case .liveActivities: .devices
        case .batteryAndHUDs: .battery
        case .calendar: .calendar
        case .developer: .developer
        default: nil
        }
    }
}

/// Cards that fold open (a main switch, with options below when open).
public enum SettingsCard: String, Sendable, Hashable {
    case display, fineTune, music, devices, battery, calendar, commands, api, otherKeys, gestures, developer
}

/// Navigation, history, search and the "Saved" toast for the Settings window.
@MainActor
@Observable
public final class SettingsModel {
    public private(set) var tab: SettingsTab = .home
    private var back: [SettingsTab] = []
    private var forward: [SettingsTab] = []

    /// Cards open right now. Music starts open: it's the card people come for most.
    public private(set) var expanded: Set<SettingsCard> = [.music]

    // Search palette (⌘F)
    public var searchOpen = false { didSet { if !searchOpen { query = ""; selection = 0 } } }
    public var query = "" { didSet { selection = 0 } }
    public var selection = 0

    /// The row to scroll to and flash (deep links, search results).
    public private(set) var flashRow: String?
    /// Bumped on every flash, so the same row can flash twice.
    public private(set) var flashToken = 0

    /// "Saved · Glass style" after a change, with Undo.
    public struct Toast: Equatable {
        public let id: Int
        public let text: String
    }
    public private(set) var toast: Toast?
    @ObservationIgnored private var undo: (() -> Void)?
    @ObservationIgnored private var toastCount = 0

    public init() {}

    public var canGoBack: Bool { !back.isEmpty }
    public var canGoForward: Bool { !forward.isEmpty }

    public func show(_ t: SettingsTab, row: String? = nil) {
        if t != tab {
            back.append(tab)
            forward.removeAll()
            tab = t
        }
        if let row {
            if let card = SettingsCatalog.row(row)?.card { expanded.insert(card) }
            flash(row)
        }
    }

    /// An old page name (deep links): its tab, with its card open.
    public func show(_ page: SettingsPage, row: String? = nil) {
        if let card = page.card { expanded.insert(card) }
        show(row.flatMap { SettingsCatalog.row($0)?.tab } ?? page.tab, row: row)
    }

    public func goBack() {
        guard let t = back.popLast() else { return }
        forward.append(tab)
        tab = t
    }

    public func goForward() {
        guard let t = forward.popLast() else { return }
        back.append(tab)
        tab = t
    }

    public func open(_ link: SettingsDeepLink) { show(link.page, row: link.rowID) }

    public func isExpanded(_ c: SettingsCard) -> Bool { expanded.contains(c) }

    public func toggle(_ c: SettingsCard) {
        if expanded.contains(c) { expanded.remove(c) } else { expanded.insert(c) }
    }

    public func setExpanded(_ c: SettingsCard, _ open: Bool) {
        if open { expanded.insert(c) } else { expanded.remove(c) }
    }

    // MARK: Search

    public var results: [SettingsRowInfo] { Array(SettingsCatalog.search(query).prefix(8)) }

    public func moveSelection(_ d: Int) {
        let n = results.count
        guard n > 0 else { return }
        selection = (selection + d + n) % n
    }

    public func openResult(_ r: SettingsRowInfo) {
        searchOpen = false
        show(r.tab, row: r.id)
    }

    /// Return in the search field: opens the selected (first) result and flashes its row.
    public func openFirstResult() {
        let r = results
        guard !r.isEmpty else { return }
        openResult(r[min(selection, r.count - 1)])
    }

    public func flash(_ row: String) {
        flashRow = row
        flashToken += 1
        let token = flashToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            if self?.flashToken == token { self?.flashRow = nil }
        }
    }

    // MARK: Toast

    public func saved(_ text: String, undo: (() -> Void)? = nil) {
        toastCount += 1
        let id = toastCount
        toast = Toast(id: id, text: text)
        self.undo = undo
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            if self?.toast?.id == id { self?.toast = nil; self?.undo = nil }
        }
    }

    public var canUndo: Bool { undo != nil }

    public func undoLast() {
        let u = undo
        undo = nil
        toast = nil
        u?()
    }
}
