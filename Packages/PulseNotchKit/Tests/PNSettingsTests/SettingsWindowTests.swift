import Foundation
import Testing
@testable import PNSettings
@testable import PNCore

@Suite struct CatalogTests {
    @Test func idsAreUniqueAndEveryTabHasRows() {
        let ids = SettingsCatalog.rows.map(\.id)
        #expect(Set(ids).count == ids.count)
        for tab in SettingsTab.allCases {
            #expect(SettingsCatalog.rows.contains { $0.tab == tab }, "\(tab) has no rows")
        }
    }

    @Test func everyOldPageHasATab() {
        #expect(SettingsPage.general.tab == .home)
        #expect(SettingsPage.appearance.tab == .look)
        #expect(SettingsPage.music.tab == .activities)
        #expect(SettingsPage.shortcuts.tab == .controls)
        #expect(SettingsPage.about.tab == .privacy)
        #expect(Set(SettingsPage.allCases.map(\.tab)) == Set(SettingsTab.allCases))
    }

    @Test func searchFindsLabelsAndSynonyms() {
        #expect(SettingsCatalog.search("glow").map(\.id).contains("appearance.albumArtGlow"))
        #expect(SettingsCatalog.search("hover delay").first?.id == "interaction.hoverDelayMs")
        #expect(SettingsCatalog.search("theme").contains { $0.tab == .look })
        #expect(SettingsCatalog.search("claude").contains { $0.tab == .agents })
        #expect(SettingsCatalog.search("netflix").map(\.page).contains(.music))
        #expect(SettingsCatalog.search("album art").map(\.id).contains("music.onlineCovers"))
        #expect(SettingsCatalog.search("zzzz").isEmpty)
        #expect(SettingsCatalog.search("   ").isEmpty)
    }

    @Test func breadcrumbsNameTabAndCard() {
        #expect(SettingsCatalog.row("appearance.cornerRoundness")?.breadcrumb == "Look · Fine-tune")
        #expect(SettingsCatalog.row("music.lyrics")?.breadcrumb == "Activities · Music")
        #expect(SettingsCatalog.row("general.presenting")?.breadcrumb == "Home")
    }

    @Test func labelMatchesComeFirst() {
        let r = SettingsCatalog.search("battery")
        #expect(r.first.map { $0.label.lowercased().contains("battery") } == true)
    }

    @Test func privacyDefaultsAreOff() {
        // Everything that can send data off the Mac is off on a fresh install (SETTINGS §6).
        for key in [Settings.crashReports, Settings.usageCounts, Settings.awayMode, Settings.lyricsEnabled, Settings.localHTTPAPI] {
            #expect(key.defaultValue == false, "\(key.name)")
        }
    }

    @Test func newKeysAreRegistered() {
        let names = Set(Settings.all.map(\.name))
        #expect(names.count == Settings.all.count)
        for n in ["shortcuts.global", "calendar.leadMinutes", "privacy.hideWhileSharing", "about.updateChannel"] { #expect(names.contains(n)) }
        #expect(Settings.shortcuts.defaultValue[ShortcutAction.keyboardMode.rawValue] == Shortcut(keyCode: 40, modifiers: 0x1800))
    }
}

@MainActor
@Suite struct ModelTests {
    @Test @MainActor func historyAndDeepLinks() {
        let m = SettingsModel()
        #expect(m.tab == .home && !m.canGoBack)
        m.show(SettingsTab.agents, row: "agents.modes")
        #expect(m.tab == .agents && m.flashRow == "agents.modes")
        m.show(SettingsTab.look)
        m.goBack()
        #expect(m.tab == .agents && m.canGoForward)
        m.goForward()
        #expect(m.tab == .look)
        m.open(SettingsDeepLink(page: .liveActivities, rowID: "live.batteryLowPercent"))
        #expect(m.tab == .activities && m.flashRow == "live.batteryLowPercent")
        #expect(m.isExpanded(.battery) && m.isExpanded(.devices))
        #expect(!m.canGoForward)
    }

    @Test @MainActor func oldPagesOpenTheirCard() {
        let m = SettingsModel()
        m.setExpanded(.music, false)
        m.open(SettingsDeepLink(page: .music))
        #expect(m.tab == .activities && m.isExpanded(.music))
        m.open(SettingsDeepLink(page: .appearance, rowID: "appearance.textScale"))
        #expect(m.tab == .look && m.isExpanded(.fineTune))
        m.open(SettingsDeepLink(page: .developer))
        #expect(m.tab == .privacy && m.isExpanded(.developer))
    }

    @Test @MainActor func returnOpensSelectedResult() {
        let m = SettingsModel()
        m.searchOpen = true
        m.query = "lyrics"
        #expect(!m.results.isEmpty)
        m.openFirstResult()
        #expect(!m.searchOpen && m.query.isEmpty)
        #expect(m.tab == .activities && m.isExpanded(.music))
        #expect(m.flashRow?.hasPrefix("music.") == true)
    }

    @Test @MainActor func selectionWraps() {
        let m = SettingsModel()
        m.query = "battery"
        let n = m.results.count
        #expect(n > 1)
        m.moveSelection(-1)
        #expect(m.selection == n - 1)
        m.moveSelection(1)
        #expect(m.selection == 0)
    }

    @Test @MainActor func toastUndo() {
        let m = SettingsModel()
        var value = "glass"
        m.saved("Glass style") { value = "black" }
        #expect(m.toast?.text == "Glass style" && m.canUndo)
        m.undoLast()
        #expect(value == "black" && m.toast == nil && !m.canUndo)
    }
}

@Suite struct ShortcutFormatTests {
    @Test func capsAndFunctionKeys() {
        #expect(ShortcutFormat.caps(Shortcut(keyCode: 49, modifiers: 0x1800)) == ["⌃", "⌥", "Space"])
        #expect(ShortcutFormat.keyName(122) == "F1")
        #expect(ShortcutFormat.keyName(111) == "F12")
        #expect(ShortcutFormat.carbon([.command, .shift]) == 0x300)
    }
}
