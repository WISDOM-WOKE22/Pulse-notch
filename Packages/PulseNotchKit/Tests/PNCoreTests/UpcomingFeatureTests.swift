import Foundation
import Testing
@testable import PNCore
import PNTestSupport

@MainActor
@Suite("Peek length, quiet devices, sounds")
struct UpcomingFeatureTests {
    func device(_ id: String, at t: Date) -> Activity {
        Activity(id: id, kind: .connection, category: .devices, lifetime: .transient(seconds: 4),
                 content: .init(title: "AirPods"), startedAt: t)
    }

    @Test func peekScaleStretchesOnce() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        store.peekScale = 1.6
        store.upsert(device("d", at: clock.now))
        store.upsert(store.activities["d"]!) // an update must not stretch it again
        if case .transient(let s) = store.activities["d"]!.lifetime { #expect(abs(s - 6.4) < 0.001) } else { Issue.record("lifetime") }
    }

    @Test func keepsQuietTurnsNewPeeksIntoDots() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        store.keepsQuiet = { $0.category == .devices }
        store.upsert(device("d", at: clock.now))
        #expect(store.activities["d"]?.showsInPeek == false)
        store.upsert(Demo.permission(at: clock.now))
        #expect(store.activities["agent.permission.1"]?.showsInPeek == true)
    }

    @Test func soundEvents() {
        let t = Date()
        #expect(AlertSounds.event(for: Demo.permission(at: t)) == .needsYou)
        #expect(AlertSounds.event(for: Demo.agentDone(at: t)) == .finished)
        #expect(AlertSounds.event(for: device("d", at: t)) == .device)
        #expect(AlertSounds.event(for: Demo.meeting(at: t)) == nil)
        #expect(AlertSounds.preset(.classic)["finished"] == "Hero")
        for set in SoundSet.allCases { #expect(Set(AlertSounds.preset(set).keys) == ["needsYou", "finished", "failed"]) }
    }

    @Test func peekDurationScale() {
        #expect(PeekDuration.short.scale < 1 && PeekDuration.normal.scale == 1 && PeekDuration.long.scale > 1)
    }
}
