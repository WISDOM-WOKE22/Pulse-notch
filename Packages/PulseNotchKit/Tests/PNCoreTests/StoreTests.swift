import Foundation
import Testing
@testable import PNCore
import PNTestSupport

@MainActor
@Suite("NotchStateStore & services")
struct StoreTests {
    @Test("upsert keeps the original start time; presentation follows the owner")
    func upsertAndPresentation() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        #expect(store.presentation == .idle)
        store.upsert(Demo.permission(at: clock.now))
        #expect(store.presentation == .peek, "a permission request is a banner")
        let started = store.activities["agent.permission.1"]!.startedAt
        clock.advance(10)
        store.upsert(Demo.permission(at: clock.now))
        #expect(store.activities["agent.permission.1"]!.startedAt == started)
        store.isExpandedByUser = true
        #expect(store.presentation == .expanded)
        store.isExpandedByUser = false
        store.remove(id: "agent.permission.1")
        #expect(store.presentation == .idle)
    }

    @Test("Expired transients are pruned on refresh")
    func pruning() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        store.upsert(Demo.volume(0.3, at: clock.now))
        clock.advance(2)
        store.refresh()
        #expect(store.activities.isEmpty)
    }

    @Test("Turning a category off removes it from the resolution")
    func configChange() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        store.upsert(Demo.nowPlaying(at: clock.now))
        #expect(store.resolution.peekOwner != nil)
        store.config = ArbiterConfig(disabledCategories: [.music])
        #expect(store.resolution.peekOwner == nil)
    }

    @Test("A failing service is retried with backoff and never crashes the supervisor")
    func supervisorRetries() async throws {
        let store = NotchStateStore()
        let supervisor = ServiceSupervisor(sink: store)
        let service = FlakyService(failures: 2)
        supervisor.register(service)
        supervisor.start(service.id)
        try await Task.sleep(for: .seconds(4))
        #expect(service.attempts == 3)
        #expect(supervisor.states[service.id] == .running)
        #expect(store.activities["flaky"] != nil)
        supervisor.stop(service.id)
        #expect(supervisor.states[service.id] == .stopped)
    }
}

@MainActor
final class FlakyService: NotchService {
    let id = "test.flaky"
    let category = ActivityCategory.devices
    var failures: Int
    var attempts = 0
    struct Boom: Error {}

    init(failures: Int) { self.failures = failures }

    func start(sink: any ActivitySink) async throws {
        attempts += 1
        if attempts <= failures { throw Boom() }
        sink.upsert(Activity(id: "flaky", kind: .connection, category: .devices,
                             lifetime: .sticky, content: .init(title: "ok"), startedAt: Date()))
    }

    func stop() async {}
}
