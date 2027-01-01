import AppKit
import SwiftUI
import Testing
import PNCore
@testable import PNShell

@MainActor
@Suite("Split Island bubble")
struct BubbleTests {
    private func setUp(presenting: Bool = false) -> (NotchStateStore, IslandViewModel) {
        let store = NotchStateStore()
        store.isPresenting = presenting
        let now = Date()
        store.upsert(Activity(id: "media.nowPlaying", kind: .nowPlaying, category: .music, lifetime: .persistent, style: .wings,
                              content: .init(title: "Song", symbol: "music.note", status: .info), startedAt: now))
        store.upsert(Activity(id: "agents.running", kind: .agentRunning, category: .agents, lifetime: .persistent, style: .wings,
                              content: .init(title: "api", symbol: "sparkles", status: .running), startedAt: now))
        let layout = IslandLayout(notchSize: CGSize(width: 208, height: 37.5), kind: .notch)
        return (store, IslandViewModel(layout: layout, shared: IslandShared()))
    }

    @Test("Music sits in the bubble while an agent runs, in Presenting mode too; gone when open or full screen")
    func visibility() {
        for presenting in [false, true] {
            let (store, model) = setUp(presenting: presenting)
            #expect(store.resolution.peekOwner?.id == "agents.running")
            #expect(model.companion(store)?.id == "media.nowPlaying")
            model.hiddenForFullScreen = true
            #expect(model.companion(store) == nil)
            model.hiddenForFullScreen = false
            store.isExpandedByUser = true
            #expect(model.companion(store) == nil)
        }
    }

    @Test("A click on the bubble reaches it; a click in the gap doesn't")
    func click() async throws {
        let (store, model) = setUp()
        var tapped: [String] = []
        model.shared.onBubbleTap = { tapped.append($0.id) }
        let size = model.layout.panelSize
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: IslandView(store: store, model: model))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        func click(_ x: CGFloat) async throws {
            let p = CGPoint(x: size.width / 2 + x, y: size.height - 18)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        let centre = model.layout.bubbleCenterX(prePulse: false)
        try await click(centre - model.layout.bubbleSize.width / 2 - 4)
        #expect(tapped.isEmpty)
        try await click(centre)
        #expect(tapped == ["media.nowPlaying"])
    }
}
