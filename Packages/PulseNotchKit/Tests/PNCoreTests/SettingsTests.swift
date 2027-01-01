import Foundation
import Testing
@testable import PNCore

@MainActor
@Suite("SettingsStore")
struct SettingsTests {
    func freshDefaults() -> UserDefaults {
        let name = "pn.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test("Defaults match SETTINGS.md")
    func defaults() {
        let s = SettingsStore(defaults: freshDefaults())
        #expect(s[Settings.hoverDelayMs] == 150)
        #expect(s[Settings.closeDelayMs] == 400)
        #expect(s[Settings.islandStyle] == .black)
        #expect(s[Settings.islandSize].expandedWidth == 632)
        #expect(s[Settings.decisionTimeoutSeconds] == 60)
        #expect(s[Settings.batteryLowPercent] == 20)
        #expect(s[Settings.batteryCriticalPercent] == 10)
        #expect(s[Settings.liveActivityModes]["charging"] == .silent)
        #expect(s[Settings.presenting] == false)
        #expect(s[Settings.pausedUntil] == nil)
        #expect(s[Settings.haptics] == false, "privacy/optional features default off")
    }

    @Test("Writes persist and notify subscribers at once")
    func writeAndObserve() async {
        let d = freshDefaults()
        let s = SettingsStore(defaults: d)
        var it = s.changes(of: Settings.islandStyle).makeAsyncIterator()
        #expect(await it.next() == .black) // current value first
        s[Settings.islandStyle] = .glass
        #expect(await it.next() == .glass)
        #expect(SettingsStore(defaults: d)[Settings.islandStyle] == .glass)
    }

    @Test("Export → import round trip, with a preview of changes and no unknown keys")
    func exportImport() throws {
        let a = SettingsStore(defaults: freshDefaults())
        a[Settings.islandStyle] = .tinted
        a[Settings.hoverDelayMs] = 300
        a[Settings.priorityOrder] = [.nowPlaying, .agentNeedsInput]
        let file = try a.exportJSON()

        let b = SettingsStore(defaults: freshDefaults())
        let preview = try b.previewImport(file)
        #expect(Set(preview.map(\.key)) == ["appearance.islandStyle", "interaction.hoverDelayMs", "activities.priorityOrder"])
        try b.applyImport(file)
        #expect(b[Settings.islandStyle] == .tinted)
        #expect(b[Settings.hoverDelayMs] == 300)
        #expect(b.arbiterConfig.order.rank(of: .nowPlaying) == 1)
        #expect(try b.previewImport(file).isEmpty)
    }

    @Test("Import from a newer schema is refused")
    func newerSchema() throws {
        let s = SettingsStore(defaults: freshDefaults())
        let json = #"{"app":"PulseNotch","schemaVersion":99,"values":{}}"#
        #expect(throws: SettingsError.newerSchema(found: 99, supported: SettingsStore.currentSchemaVersion)) {
            try s.previewImport(Data(json.utf8))
        }
        #expect(throws: SettingsError.unreadableFile) { try s.previewImport(Data("nope".utf8)) }
    }

    @Test("Migrations run once, in order")
    func migrations() {
        let d = freshDefaults()
        _ = SettingsStore(defaults: d) // v1
        let log = Box()
        let migrations: [Int: @Sendable (UserDefaults) -> Void] = [
            2: { _ in log.append(2) },
            3: { d in log.append(3); d.set("x", forKey: "pn.migrated") },
        ]
        let s = SettingsStore(defaults: d, migrations: migrations, schemaVersion: 3)
        #expect(log.values == [2, 3])
        #expect(s.schemaVersion == 3)
        _ = SettingsStore(defaults: d, migrations: migrations, schemaVersion: 3)
        #expect(log.values == [2, 3], "not run twice")
    }

    @Test("Restore defaults")
    func restore() {
        let s = SettingsStore(defaults: freshDefaults())
        s[Settings.motionStyle] = .minimal
        s.restoreDefaults()
        #expect(s[Settings.motionStyle] == .lively)
    }

    @Test("Deep links", arguments: [
        ("pulsenotch://settings/appearance#island-style", SettingsDeepLink(page: .appearance, rowID: "island-style")),
        ("pulsenotch://settings/live-activities", SettingsDeepLink(page: .liveActivities)),
        ("pulsenotch://settings", SettingsDeepLink(page: .general)),
    ])
    func deepLinks(url: String, expected: SettingsDeepLink) {
        #expect(SettingsDeepLink(url: URL(string: url)!) == expected)
    }

    @Test("Bad deep links are rejected")
    func badDeepLinks() {
        #expect(SettingsDeepLink(url: URL(string: "pulsenotch://settings/nope")!) == nil)
        #expect(SettingsDeepLink(url: URL(string: "https://settings/general")!) == nil)
        #expect(SettingsDeepLink(page: .agents, rowID: "timeout").url.absoluteString == "pulsenotch://settings/agents#timeout")
    }
}

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Int] = []
    func append(_ v: Int) { lock.withLock { items.append(v) } }
    var values: [Int] { lock.withLock { items } }
}
