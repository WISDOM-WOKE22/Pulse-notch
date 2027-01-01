import AppKit
import SwiftUI
import Testing
@testable import PNSettings
@testable import PNCore

/// One-time permission set-up (F8, Figma › Settings v2 · 10). Requests are faked: tests never
/// raise real macOS prompts.
@MainActor
@Suite("Permission set-up")
struct PermissionSetupTests {
    private func makeStore() throws -> (SettingsStore, () -> Void) {
        let suite = "pn.tests.setup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (SettingsStore(defaults: defaults), { defaults.removePersistentDomain(forName: suite) })
    }

    @Test("Only features that are on are listed")
    func needs() throws {
        let (store, done) = try makeStore(); defer { done() }
        #expect(PermissionNeeds.needed(in: store) == [.accessibility, .bluetooth, .downloads, .calendars, .focus, .automation])
        store[Settings.escClosesIsland] = false
        store[Settings.disabledCategories] = [.devices, .calendar]
        store[Settings.liveRespectFocus] = false
        store[Settings.respectFocus] = false
        var modes = store[Settings.liveActivityModes]; modes["focus"] = .off
        store[Settings.liveActivityModes] = modes
        #expect(PermissionNeeds.needed(in: store) == [.automation])
        store[Settings.suppressSystemHUD] = true
        #expect(PermissionNeeds.needed(in: store) == [.accessibility, .automation])
    }

    @Test("Allow all asks for each missing permission once, in order, then never opens by itself again")
    func allowAll() async throws {
        let (store, done) = try makeStore(); defer { done() }
        var granted: Set<PermissionKind> = [.calendars]
        var asked: [PermissionKind] = []
        let setup = PermissionSetup(store: store, readState: { k, _ in
            k == .automation ? .whenUsed : (granted.contains(k) ? .allowed : .notAsked)
        }, request: { k, _ in
            asked.append(k); granted.insert(k); return .allowed
        })
        var changed = 0
        setup.onChange = { changed += 1 }
        #expect(setup.pending == [.bluetooth, .downloads, .focus, .accessibility], "already allowed ones are skipped; Accessibility last")
        setup.run()
        for _ in 0..<50 where setup.phase != .done { try await Task.sleep(for: .milliseconds(20)) }
        #expect(setup.phase == .done)
        #expect(asked == [.bluetooth, .downloads, .focus, .accessibility])
        #expect(setup.nothingToAsk && setup.progress == (5, 5))
        #expect(store[Settings.permissionsSetupShown] && store[Settings.deviceAccessGranted] && store[Settings.downloadsAsked])
        #expect(changed == 1)
    }

    @Test("Skip stops waiting for Accessibility and the rest carries on")
    func skip() async throws {
        let (store, done) = try makeStore(); defer { done() }
        store[Settings.disabledCategories] = [.devices, .calendar]
        store[Settings.liveRespectFocus] = false; store[Settings.respectFocus] = false
        var modes = store[Settings.liveActivityModes]; modes["focus"] = .off; store[Settings.liveActivityModes] = modes
        let setup = PermissionSetup(store: store, readState: { k, _ in k == .automation ? .whenUsed : .notAsked }, request: { k, stop in
            while !stop() { try? await Task.sleep(for: .milliseconds(10)) } // waits like Accessibility
            return .notAsked
        })
        setup.run()
        for _ in 0..<50 where setup.phase != .running(.accessibility) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(setup.phase == .running(.accessibility))
        setup.skip()
        for _ in 0..<50 where setup.phase != .done { try await Task.sleep(for: .milliseconds(20)) }
        #expect(setup.phase == .done && setup.states[.accessibility] == .notAsked)
        #expect(store[Settings.permissionsSetupShown])
    }

    @Test("In a real window, Later and Allow all respond to clicks")
    func clicks() async throws {
        let (store, done) = try makeStore(); defer { done() }
        var asked: [PermissionKind] = []
        func makeSetup() -> PermissionSetup {
            PermissionSetup(store: store, readState: { k, _ in k == .automation ? .whenUsed : .notAsked },
                            request: { k, _ in asked.append(k); return .allowed })
        }
        func window(for setup: PermissionSetup) -> NSWindow {
            let w = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 560, height: 640), styleMask: [.titled, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false // closing must not free it under ARC
            w.contentView = NSHostingView(rootView: SetupWindowController.rootView(setup: setup) {})
            w.orderFrontRegardless()
            w.layoutIfNeeded()
            return w
        }
        func click(_ w: NSWindow, _ p: CGPoint) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                w.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        // Buttons sit bottom-right, 24 pt from the bottom edge: scan the footer row right to left.
        func scan(_ w: NSWindow, until ok: () -> Bool) async throws -> Bool {
            let y = 24 + 16.0
            for x in stride(from: 540.0, through: 300, by: -6) {
                try await click(w, CGPoint(x: x, y: y))
                if ok() { return true }
            }
            return false
        }

        let allow = makeSetup()
        let w1 = window(for: allow); defer { w1.close() }
        #expect(try await scan(w1) { !asked.isEmpty }, "Allow all (rightmost) starts asking")
        for _ in 0..<50 where allow.phase != .done { try await Task.sleep(for: .milliseconds(20)) }
        #expect(allow.phase == .done && asked.first == .bluetooth)

        store[Settings.permissionsSetupShown] = false
        asked = []
        let later = makeSetup()
        let w2 = window(for: later); defer { w2.close() }
        // Later sits left of Allow all: scanning left to right reaches it first.
        var hitLater = false
        for x in stride(from: 300.0, through: 540, by: 6) {
            try await click(w2, CGPoint(x: x, y: 40))
            if store[Settings.permissionsSetupShown] { hitLater = true; break }
        }
        #expect(hitLater && asked.isEmpty && later.phase == .done, "Later closes without asking anything")
    }

    /// Writes PNGs of the three states (Figma 10, 10b, 10c) for a design check, only when
    /// PN_SETUP_SHOTS names a folder. Rendered off-screen: no screen capture.
    @Test("Renders its three states", .enabled(if: ProcessInfo.processInfo.environment["PN_SETUP_SHOTS"] != nil))
    func shots() async throws {
        let dir = try #require(ProcessInfo.processInfo.environment["PN_SETUP_SHOTS"])
        let (store, done) = try makeStore(); defer { done() }
        var allowed: Set<PermissionKind> = []
        let setup = PermissionSetup(store: store, readState: { k, _ in k == .automation ? .whenUsed : (allowed.contains(k) ? .allowed : .notAsked) },
                                    request: { k, stop in
            if k == .accessibility { while !stop() { try? await Task.sleep(for: .milliseconds(10)) }; allowed.insert(k); return .allowed }
            allowed.insert(k); return .allowed
        })
        var ideal: CGFloat = 700
        let host = NSHostingView(rootView: SetupWindowController.rootView(setup: setup, idealHeight: { ideal = $0 }) {})
        let w = NSWindow(contentRect: CGRect(x: -5000, y: -5000, width: 560, height: 700), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = host
        w.orderFrontRegardless()
        defer { w.close() }
        func shot(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(150))
            host.frame = CGRect(x: 0, y: 0, width: 560, height: ideal)
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: URL(filePath: "\(dir)/\(name).png"))
        }
        try await shot("10-ready")
        setup.run()
        for _ in 0..<100 where setup.phase != .running(.accessibility) { try await Task.sleep(for: .milliseconds(10)) }
        try await shot("10b-waiting")
        setup.skip()
        for _ in 0..<100 where setup.phase != .done { try await Task.sleep(for: .milliseconds(10)) }
        allowed.insert(.accessibility); setup.refresh()
        try await shot("10c-done")
    }

    @Test("The window grows with its content and the buttons stay clickable while waiting for Accessibility")
    func windowFitsContent() async throws {
        let (store, done) = try makeStore(); defer { done() }
        var allowed: Set<PermissionKind> = []
        let setup = PermissionSetup(store: store, readState: { k, _ in k == .automation ? .whenUsed : (allowed.contains(k) ? .allowed : .notAsked) },
                                    request: { k, stop in
            if k == .accessibility { while !stop() { try? await Task.sleep(for: .milliseconds(10)) }; return .notAsked }
            allowed.insert(k); return .allowed
        })
        let controller = SetupWindowController(setup: setup)
        controller.show()
        let w = try #require(controller.window)
        defer { w.close() }
        func settle() async throws { try await Task.sleep(for: .milliseconds(600)) } // includes the resize animation
        try await settle()
        let before = w.contentLayoutRect.height
        let visible = try #require(w.screen ?? NSScreen.main).visibleFrame
        #expect(before > 500 && w.frame.height <= visible.height, "fits the rows: \(before)")

        func click(atFromBottom y: CGFloat, x: CGFloat) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                w.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
        }
        // Allow all: the rightmost footer button, 24 pt above the bottom edge.
        for x in stride(from: 540.0, through: 380, by: -8) where setup.phase == .ready {
            click(atFromBottom: 40, x: x); try await Task.sleep(for: .milliseconds(20))
        }
        for _ in 0..<100 where setup.phase != .running(.accessibility) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(setup.phase == .running(.accessibility))
        try await settle()
        #expect(w.contentLayoutRect.height > before, "taller for the Accessibility hint: \(before) → \(w.contentLayoutRect.height)")

        // Skip this one sits left of the busy Allow all button: scan the footer from the left.
        for x in stride(from: 200.0, through: 540, by: 8) where setup.phase == .running(.accessibility) {
            click(atFromBottom: 40, x: x); try await Task.sleep(for: .milliseconds(20))
        }
        for _ in 0..<100 where setup.phase != .done { try await Task.sleep(for: .milliseconds(10)) }
        #expect(setup.phase == .done, "Skip this one was reachable and clickable")
    }
}
