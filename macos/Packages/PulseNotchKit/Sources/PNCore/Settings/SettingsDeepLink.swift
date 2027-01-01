import Foundation

/// The Settings pages, in sidebar order (SETTINGS.md §2).
public enum SettingsPage: String, CaseIterable, Sendable {
    case general, appearance, interaction
    case activities, liveActivities = "live-activities", music, agents, calendar, batteryAndHUDs = "battery-huds"
    case alerts, shortcuts
    case privacy, developer, stats, about
}

/// `pulsenotch://settings/<page>#<row-id>` (SETTINGS.md §4).
public struct SettingsDeepLink: Equatable, Sendable {
    public var page: SettingsPage
    public var rowID: String?

    public init(page: SettingsPage, rowID: String? = nil) {
        self.page = page
        self.rowID = rowID
    }

    public init?(url: URL) {
        guard url.scheme == "pulsenotch", url.host == "settings" else { return nil }
        let name = url.pathComponents.dropFirst().first ?? SettingsPage.general.rawValue
        guard let page = SettingsPage(rawValue: name.lowercased()) else { return nil }
        self.page = page
        let fragment = url.fragment
        rowID = (fragment?.isEmpty ?? true) ? nil : fragment
    }

    public var url: URL {
        var s = "pulsenotch://settings/\(page.rawValue)"
        if let rowID { s += "#\(rowID)" }
        return URL(string: s)!
    }
}
