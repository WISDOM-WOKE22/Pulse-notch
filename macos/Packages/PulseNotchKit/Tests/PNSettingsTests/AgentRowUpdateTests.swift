import AppKit
import SwiftUI
import Testing
@testable import PNSettings
@testable import PNCore

/// Agents row with outdated hooks (Figma › Settings v2 · 04b): the Update… button responds to a click
/// and opens the same confirm-the-diff flow as Set up.
@MainActor
@Suite("Agent row · hooks need an update")
struct AgentRowUpdateTests {
    @Test("Update… is clickable and asks to reinstall that agent's hooks")
    func updateClick() async throws {
        let context = SettingsContext()
        var calls: [(String, Bool)] = []
        context.setUpAgent = { id, install in calls.append((id, install)) }
        let row = SettingsContext.AgentRow(id: "claude-code", name: "Claude Code", logoAsset: nil, canDecide: true, mode: .decide,
                                           installed: true, detected: true, needsUpdate: true)
        let window = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 600, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AgentRowView(agent: row).padding(.horizontal, 16)
            .environment(context).environment(SettingsModel()).frame(width: 600, height: 60))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))
        for x in stride(from: 580.0, through: 380, by: -8) where calls.isEmpty {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 30), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(calls.count == 1 && calls.first?.0 == "claude-code" && calls.first?.1 == true)
    }
}
