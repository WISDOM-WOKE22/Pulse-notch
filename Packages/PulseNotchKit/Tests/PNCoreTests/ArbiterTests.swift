import Foundation
import Testing
@testable import PNCore
import PNTestSupport

/// PRD §6.1 / FEATURES F2 arbitration rules.
@Suite("ActivityArbiter")
struct ArbiterTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func resolve(_ acts: [Activity], at offset: TimeInterval = 0, config: ArbiterConfig = .init()) -> ArbiterResolution {
        var arbiter = ActivityArbiter(config: config)
        return arbiter.resolve(acts, now: t0 + offset)
    }

    @Test("Default order is the PRD §6.1 order")
    func defaultOrder() {
        let order = PriorityOrder.default
        let ranked = ActivityKind.allCases.sorted { order.rank(of: $0) < order.rank(of: $1) }
        #expect(ranked == [.systemFeedback, .agentNeedsInput, .batteryCritical, .meetingSoon,
                           .completed, .connection, .batteryLow, .nowPlaying, .agentRunning])
    }

    /// "Unit tests cover every pairwise preemption across the 8 activity types." (F2 acceptance)
    @Test("Every pair: the higher priority owns the peek", arguments: ActivityKind.allCases)
    func pairwise(high: ActivityKind) {
        let order = PriorityOrder.default
        for low in ActivityKind.allCases where order.rank(of: low) > order.rank(of: high) {
            // Low started first, high arrives later: high preempts.
            let lowAct = Demo.make(low, at: t0)
            let highAct = Demo.make(high, at: t0 + 0.1)
            let r = resolve([lowAct, highAct], at: 0.2, config: .init(companionEnabled: false))
            #expect(r.peekOwner?.kind == high, "\(high) should preempt \(low)")
            #expect(r.dots.map(\.kind) == [low], "\(low) should be a dot")
            // And the reverse arrival order gives the same owner.
            let r2 = resolve([Demo.make(high, at: t0), Demo.make(low, at: t0 + 0.1)], at: 0.2, config: .init(companionEnabled: false))
            #expect(r2.peekOwner?.kind == high)
        }
    }

    @Test("Music + volume → volume HUD → music again 1.5 s after the last key")
    func volumeOverMusic() {
        var arbiter = ActivityArbiter()
        let music = Demo.nowPlaying(at: t0)
        var volume = Demo.volume(0.4, at: t0 + 1)
        #expect(arbiter.resolve([music, volume], now: t0 + 1.1).peekOwner?.kind == .systemFeedback)
        // Another key press at +2 extends the HUD.
        volume.updatedAt = t0 + 2
        #expect(arbiter.resolve([music, volume], now: t0 + 3.4).peekOwner?.kind == .systemFeedback)
        // 1.5 s after the last press the volume HUD has expired; music returns after the hysteresis.
        let atExpiry = arbiter.resolve([music, volume], now: t0 + 3.51)
        #expect(atExpiry.peekOwner == nil, "250 ms hysteresis before falling back")
        let after = arbiter.resolve([music, volume], now: t0 + 3.8)
        #expect(after.peekOwner?.kind == .nowPlaying)
    }

    @Test("Agent waiting + volume → back to the agent, not music")
    func volumeOverAgent() {
        var arbiter = ActivityArbiter()
        let music = Demo.nowPlaying(at: t0)
        let agent = Demo.permission(at: t0 + 0.5)
        let volume = Demo.volume(0.4, at: t0 + 1)
        #expect(arbiter.resolve([music, agent, volume], now: t0 + 1.2).peekOwner?.kind == .systemFeedback)
        _ = arbiter.resolve([music, agent, volume], now: t0 + 2.6)
        #expect(arbiter.resolve([music, agent, volume], now: t0 + 3).peekOwner?.kind == .agentNeedsInput)
    }

    @Test("A transient that expires while hidden is never shown late")
    func expiredTransientDropped() {
        var arbiter = ActivityArbiter()
        let agent = Demo.permission(at: t0)
        let done = Demo.agentDone(at: t0 + 1) // 5 s transient, hidden behind the sticky permission
        #expect(arbiter.resolve([agent, done], now: t0 + 2).peekOwner?.kind == .agentNeedsInput)
        // The permission is answered at +10: the "done" peek expired at +6 and must not appear.
        let r = arbiter.resolve([done], now: t0 + 10)
        #expect(r.peekOwner == nil)
        #expect(r.expanded.isEmpty)
    }

    @Test("Sticky and persistent activities are never dropped")
    func stickyNeverDropped() {
        let acts = [Demo.permission(at: t0), Demo.meeting(at: t0), Demo.nowPlaying(at: t0)]
        let r = resolve(acts, at: 3600)
        #expect(r.expanded.count == 3)
        #expect(r.peekOwner?.kind == .agentNeedsInput)
    }

    @Test("Battery critical peeks for 6 s, then stays as a dot")
    func transientThenDot() {
        var arbiter = ActivityArbiter()
        let battery = Demo.batteryCritical(at: t0)
        #expect(arbiter.resolve([battery], now: t0 + 5).peekOwner?.kind == .batteryCritical)
        let later = arbiter.resolve([battery], now: t0 + 7)
        #expect(later.peekOwner == nil)
        #expect(later.dots.map(\.kind) == [.batteryCritical])
    }

    @Test("Several waiting agents: the oldest owns the peek")
    func oldestWaitingWins() {
        let a = Demo.permission(1, at: t0 + 5)
        let b = Demo.permission(2, at: t0)
        #expect(resolve([a, b], at: 6).peekOwner?.id == b.id)
    }

    @Test("At most 3 dots, then +N")
    func dotsCap() {
        let r = resolve(Demo.oneOfEach(at: t0), at: 0.1)
        #expect(r.peekOwner?.kind == .systemFeedback)
        #expect(r.dots.count == 3)
        #expect(r.overflow == 4, "music went to the Split Island bubble")
        #expect(r.companion?.kind == .nowPlaying)
        #expect(r.dots.map(\.kind) == [.agentNeedsInput, .batteryCritical, .meetingSoon])
    }

    @Test("Expanded view lists everything in priority order")
    func expandedOrder() {
        let r = resolve(Demo.oneOfEach(at: t0).shuffled(), at: 0.1)
        #expect(r.expanded.map(\.kind) == ActivityKind.allCases)
    }

    @Test("A switched-off category disappears everywhere")
    func disabledCategory() {
        let config = ArbiterConfig(disabledCategories: [.music])
        let r = resolve([Demo.nowPlaying(at: t0)], config: config)
        #expect(r.peekOwner == nil && r.expanded.isEmpty && r.dots.isEmpty)
    }

    @Test("Don't show in peek: expanded and dot only")
    func dontShowInPeek() {
        var music = Demo.nowPlaying(at: t0)
        music.showsInPeek = false
        let r = resolve([music])
        #expect(r.peekOwner == nil)
        #expect(r.dots.count == 1 && r.expanded.count == 1)
    }

    @Test("User reorder: Now Playing above Low battery; volume stays first")
    func reorder() {
        let order = PriorityOrder([.nowPlaying, .systemFeedback, .agentNeedsInput])
        #expect(order.rank(of: .systemFeedback) == 0)
        #expect(order.rank(of: .nowPlaying) == 1)
        #expect(order.reorderable.count == 8, "missing kinds are repaired")
        let r = resolve([Demo.batteryLow(at: t0), Demo.nowPlaying(at: t0)], at: 0.1, config: .init(order: order))
        #expect(r.peekOwner?.kind == .nowPlaying)
    }

    @Test("A brand-new event shows immediately, without hysteresis")
    func newEventSkipsHysteresis() {
        var arbiter = ActivityArbiter()
        let volume = Demo.volume(0.4, at: t0)
        _ = arbiter.resolve([volume], now: t0 + 1)
        // Volume expired at +1.5; a new charging event arrives at +1.6.
        let charging = Demo.charging(at: t0 + 1.6)
        #expect(arbiter.resolve([volume, charging], now: t0 + 1.61).peekOwner?.kind == .connection)
    }

    @Test("nextChangeAt points at the next automatic change")
    func nextChange() {
        let r = resolve([Demo.volume(0.4, at: t0), Demo.nowPlaying(at: t0)], at: 0.5)
        #expect(r.nextChangeAt == t0 + 1.5)
    }
}

@Suite("Arbiter: pause, grouping, style (M1)")
struct ArbiterM1Tests {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("While paused only permission requests peek; others wait as dots")
    func pause() {
        var arbiter = ActivityArbiter(config: .init(pausedUntil: t0 + 3600))
        let r = arbiter.resolve([Demo.nowPlaying(at: t0), Demo.batteryLow(at: t0)], now: t0 + 1)
        #expect(r.peekOwner == nil)
        #expect(r.dots.count == 2)
        #expect(r.nextChangeAt == t0 + 4, "low battery's peek ends first")
        #expect(arbiter.resolve([Demo.permission(at: t0), Demo.nowPlaying(at: t0)], now: t0 + 1).peekOwner?.kind == .agentNeedsInput)
        var later = ActivityArbiter(config: .init(pausedUntil: t0 + 10))
        #expect(later.resolve([Demo.nowPlaying(at: t0)], now: t0 + 11).peekOwner?.kind == .nowPlaying)
    }

    @Test("Several finishes within the peek window merge into one peek")
    func grouping() {
        var arbiter = ActivityArbiter()
        let r = arbiter.resolve([Demo.agentDone(1, at: t0), Demo.agentDone(2, at: t0 + 1), Demo.agentDone(3, at: t0 + 2),
                                 Demo.nowPlaying(at: t0)], now: t0 + 2.5)
        #expect(r.peekOwner?.kind == .completed)
        #expect(r.peekGroupCount == 3)
        #expect(r.dots.isEmpty, "grouped finishes don't also show as dots")
        #expect(r.companion?.kind == .nowPlaying, "music sits in the bubble beside the grouped peek")
    }

    @Test("Banner kinds and wing kinds")
    func styles() {
        #expect(Demo.permission(at: t0).style == .banner)
        #expect(Demo.volume(0.3, at: t0).style == .wings)
        #expect(Demo.nowPlaying(at: t0).style == .wings)
        #expect(Demo.charging(at: t0).style == .banner)
    }
}

@MainActor
@Suite("Store: dismiss, presentation, actions")
struct StoreM1Tests {
    @Test("Dismissed peeks stay as dots and don't re-peek for the same event")
    func dismiss() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        store.upsert(Demo.permission(at: clock.now))
        #expect(store.presentation == .peek)
        store.dismissPeek()
        #expect(store.presentation == .idle)
        #expect(store.resolution.dots.count == 1)
        store.upsert(Demo.permission(at: clock.now)) // same event updated
        #expect(store.presentation == .idle)
        store.upsert(Demo.permission(2, at: clock.now)) // a new event peeks
        #expect(store.presentation == .peek)
    }

    @Test("Wings activities are compact; actions route by id prefix")
    func actions() {
        let clock = TestClock()
        let store = NotchStateStore(clock: clock)
        store.upsert(Demo.nowPlaying(at: clock.now))
        #expect(store.presentation == .compact)
        var got: String?
        store.registerActionHandler(prefix: "media.") { _, action in got = action.id }
        store.perform(ActivityAction(id: "gesture.next", title: "Next"), on: store.resolution.peekOwner!)
        #expect(got == "gesture.next")
    }

}

@Suite("Split Island arbitration")
struct SplitIslandArbiterTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func resolve(_ acts: [Activity], at offset: TimeInterval = 0, config: ArbiterConfig = .init()) -> ArbiterResolution {
        var arbiter = ActivityArbiter(config: config)
        return arbiter.resolve(acts, now: t0 + offset)
    }

    // MARK: Split Island (Figma Live Activities › Split Island)

    func music(_ id: String = "media.nowPlaying", at t: Date? = nil) -> Activity {
        Activity(id: id, kind: .nowPlaying, category: .music, content: .init(title: "Song"), renderer: "media.nowPlaying", startedAt: t ?? t0)
    }
    func agent(_ id: String = "agents.running", session: String = "s1", at t: Date? = nil) -> Activity {
        Activity(id: id, kind: .agentRunning, category: .agents, content: .init(title: "api", meta: ["session": session]), renderer: "agent", startedAt: t ?? t0)
    }

    @Test("S01: agent running takes the island, music moves to the bubble (and isn't a dot)")
    func agentPlusMusic() {
        let r = resolve([music(at: t0), agent(at: t0 + 1)], at: 2)
        #expect(r.peekOwner?.id == "agents.running")
        #expect(r.companion?.id == "media.nowPlaying")
        #expect(r.dots.isEmpty)
    }

    @Test("Prefer music off: music keeps the island by the F2 order, the agent goes to the bubble")
    func preferMusicOff() {
        let r = resolve([music(at: t0), agent(at: t0 + 1)], at: 2, config: .init(preferMusicCompanion: false))
        #expect(r.peekOwner?.id == "media.nowPlaying")
        #expect(r.companion?.id == "agents.running")
    }

    @Test("Bubble off: one activity, the other is a dot")
    func bubbleOff() {
        let r = resolve([music(at: t0), agent(at: t0 + 1)], at: 2, config: .init(companionEnabled: false))
        #expect(r.peekOwner?.id == "media.nowPlaying" && r.companion == nil && r.dots.count == 1)
    }

    @Test("S02/S05: announcements and permission requests own the island; music stays in the bubble")
    func announcementsKeepMusicBubble() {
        let charging = Activity(id: "system.power", kind: .connection, category: .batteryAndHUDs, lifetime: .transient(seconds: 5),
                                style: .wings, content: .init(title: "Charging"), startedAt: t0 + 1)
        var r = resolve([music(at: t0), charging], at: 2)
        #expect(r.peekOwner?.id == "system.power" && r.companion?.id == "media.nowPlaying")
        let ask = Demo.make(.agentNeedsInput, at: t0 + 1)
        r = resolve([music(at: t0), agent(at: t0), ask], at: 2)
        #expect(r.peekOwner?.kind == .agentNeedsInput)
        #expect(r.companion?.id == "media.nowPlaying", "music first in the bubble")
        // Once charging ends, the agent/music split comes back.
        r = resolve([music(at: t0), charging], at: 7)
        #expect(r.peekOwner?.id == "media.nowPlaying" && r.companion == nil)
    }

    @Test("Announcements never go to the bubble; a track change doesn't pair with its own wing")
    func onlyOngoingInBubble() {
        let done = Demo.make(.completed, at: t0 + 1)
        var r = resolve([agent(at: t0), done], at: 1.5)
        #expect(r.peekOwner?.kind == .completed && r.companion?.id == "agents.running")
        let track = Activity(id: "media.track", kind: .nowPlaying, category: .music, lifetime: .transient(seconds: 3), style: .banner,
                             content: .init(title: "New song"), startedAt: t0 + 1)
        r = resolve([music(at: t0), track], at: 1.5)
        #expect(r.peekOwner?.id == "media.track" && r.companion == nil)
    }

    @Test("S06: a second agent session can be the bubble; the same session never pairs with itself")
    func twoAgents() {
        var r = resolve([agent("agents.running", session: "a", at: t0), agent("agents.running.second", session: "b", at: t0 + 0.001)], at: 1)
        #expect(r.peekOwner?.id == "agents.running" && r.companion?.id == "agents.running.second")
        var ask = Demo.make(.agentNeedsInput, at: t0 + 0.5)
        ask.content.meta["session"] = "a"
        r = resolve([agent("agents.running", session: "a", at: t0), ask], at: 1)
        #expect(r.peekOwner?.kind == .agentNeedsInput && r.companion == nil)
    }

    @Test("Paused island: no bubble")
    func pausedNoBubble() {
        let r = resolve([music(at: t0), agent(at: t0)], at: 1, config: .init(pausedUntil: t0 + 60))
        #expect(r.companion == nil)
    }

    func charging(at t: Date) -> Activity {
        Activity(id: "system.battery.charging", kind: .connection, category: .batteryAndHUDs, lifetime: .persistent, style: .wings,
                 content: .init(title: "Charging"), renderer: "battery", startedAt: t)
    }

    @Test("Charging is announced, then gives the island back and takes the bubble")
    func chargingStepsAside() {
        let acts = [agent(at: t0), charging(at: t0 + 10)]
        let first = resolve(acts, at: 11)
        #expect(first.peekOwner?.id == "system.battery.charging" && first.companion?.id == "agents.running")
        #expect(first.nextChangeAt == t0 + 15)
        let later = resolve(acts, at: 16)
        #expect(later.peekOwner?.id == "agents.running" && later.companion?.id == "system.battery.charging")
    }

    @Test("Charging keeps the island beside music, and is a dot when two others are live")
    func chargingAndMusic() {
        let two = resolve([music(at: t0), charging(at: t0)], at: 20)
        #expect(two.peekOwner?.id == "system.battery.charging" && two.companion?.id == "media.nowPlaying")
        let three = resolve([music(at: t0), agent(at: t0), charging(at: t0)], at: 20)
        #expect(three.peekOwner?.id == "agents.running" && three.companion?.id == "media.nowPlaying")
        #expect(three.dots.map(\.activityID) == ["system.battery.charging"])
        #expect(resolve([charging(at: t0)], at: 9999).peekOwner?.id == "system.battery.charging")
    }
}
