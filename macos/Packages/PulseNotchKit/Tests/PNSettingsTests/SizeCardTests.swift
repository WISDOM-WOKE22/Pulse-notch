import AppKit
import SwiftUI
import Testing
@testable import PNSettings
@testable import PNCore

/// Look › Size in a real window, driven by mouse events.
@MainActor
@Suite("Size card")
struct SizeCardTests {
    @Test("The cards and both sliders respond to the mouse, and a slider starts from the chosen size")
    func clicks() async throws {
        let suite = "pn.tests.size.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)
        let model = SettingsModel()
        model.show(SettingsTab.look)
        let height: CGFloat = 1100 // tall enough to need no scrolling
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 760, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsWindowController.rootView(store: store, model: model, context: SettingsContext())
            .frame(width: 760, height: height))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))

        func click(_ x: CGFloat, _ fromTop: CGFloat) async throws {
            // Press, a 2 pt drag and release, spaced like a hand does it: sliders ignore an instant click.
            for (type, dx) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 2), (.leftMouseUp, 2)] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x + dx, y: window.frame.height - fromTop), modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        /// Clicks down a column until the size setting changes; returns where that happened.
        func find(x: CGFloat, from: CGFloat, _ done: () -> Bool) async throws -> CGFloat? {
            for y in stride(from: from, to: height - 20, by: 10) {
                try await click(x, y)
                if done() { return y }
            }
            return nil
        }

        let row = try #require(try await find(x: 148, from: 250) { store[Settings.islandSize] == .minimal })
        for (i, size) in [IslandSize.compact, .standard, .large].enumerated() {
            try await click(148 + CGFloat(i + 1) * 154, row + 20)
            #expect(store[Settings.islandSize] == size)
        }
        if let path = ProcessInfo.processInfo.environment["PN_SNAPSHOT"], let view = window.contentView,
           let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }

        let widthRow = try #require(try await find(x: 380, from: row + 140) { store[Settings.islandSize] == .custom })
        #expect(abs(store.islandDimensions.width - 600) <= 10, "middle of 440…760")
        #expect(store.islandDimensions.height == 1.1, "height kept from Large")
        let width = store.islandDimensions.width
        _ = try #require(try await find(x: 380, from: widthRow + 30) { store.islandDimensions.height != 1.1 })
        #expect(store.islandDimensions.width == width)
    }
}
