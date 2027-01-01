import CoreGraphics
import Foundation
import PNCore
import PNDesign
import SwiftUI
import Testing
@testable import PNShell

@MainActor
@Suite("Hover strip")
struct StripTests {
    let base = IslandLayout(notchSize: CGSize(width: 208, height: 32), kind: .notch)

    @Test("As designed at Standard; follows Look › Size; never leaves the panel")
    func size() {
        #expect(base.shapeSize(for: .strip) == CGSize(width: 490 + 16, height: 92))
        #expect(base.shapeSize(for: .strip, prePulse: true) == base.shapeSize(for: .strip))
        let sizes = [IslandSize.minimal, .standard, .large].map { base.sized($0.preset!, moduleHeight: 300).shapeSize(for: .strip) }
        #expect(sizes[0].width < sizes[1].width && sizes[1].width < sizes[2].width)
        #expect(sizes.allSatisfy { $0.width <= base.panelSize.width })
    }

    @Test("The bubble stays under the strip, so hovering it doesn't make the strip flicker")
    func coversBubble() {
        for size in [IslandSize.minimal, .compact, .standard, .large] {
            let l = base.sized(size.preset!, moduleHeight: 300)
            #expect(l.bubbleCenterX(prePulse: true) + l.bubbleSize.width / 2 <= l.shapeSize(for: .strip).width / 2 - l.shoulder + 8)
        }
    }

    @Test("A banner comes before the strip, and the open island before both")
    func priority() {
        let store = NotchStateStore()
        store.isStripShown = true
        #expect(store.presentation == .strip)
        store.upsert(Activity(id: "a", kind: .agentNeedsInput, category: .agents,
                              content: .init(title: "Claude Code", symbol: "hand.raised", status: .needsInput), startedAt: .now))
        #expect(store.presentation == .peek)
        store.remove(id: "a")
        #expect(store.presentation == .strip)
        store.isExpandedByUser = true
        #expect(store.presentation == .expanded)
    }

    @Test("Opening a part of the strip replaces it with that module")
    func opening() {
        let shared = IslandShared()
        shared.modules = ["home", "agents", "media"].map { IslandModule(id: $0, title: $0, symbol: "circle") }
        shared.strip = IslandStrip(isAvailable: { true }, content: { AnyView(EmptyView()) }, open: {})
        let c = IslandController(store: NotchStateStore(), shared: shared)
        c.setStrip(true)
        #expect(c.store.presentation == .strip)
        c.open(module: "media")
        #expect(c.store.presentation == .expanded && shared.selectedModuleID == "media" && !c.store.isStripShown)
        c.setStrip(true)
        #expect(!c.store.isStripShown, "not while the island is open")
        c.setExpanded(false)
        #expect(c.store.presentation == .idle)
    }

    @Test("Home: a module can hide its tile")
    func homeTiles() {
        let shared = IslandShared()
        var usage = IslandModule(id: "usage", title: "Usage", symbol: "circle", homeTile: { AnyView(EmptyView()) }, showsInTabBar: false)
        usage.showsOnHome = { false }
        shared.modules = [usage]
        #expect(shared.homeModules.isEmpty && shared.tabModules.isEmpty)
    }
}
