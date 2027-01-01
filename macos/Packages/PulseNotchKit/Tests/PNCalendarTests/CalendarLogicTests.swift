import Foundation
import Testing
import PNCore
@testable import PNCalendar

@Suite struct MeetingLinkTests {
    @Test func findsEachService() {
        #expect(MeetingLink.find(in: [nil, "Room 4", "Join: https://acme.zoom.us/j/123456789?pwd=abc."])?.absoluteString
                == "https://acme.zoom.us/j/123456789?pwd=abc")
        #expect(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]).flatMap(MeetingLink.service) == .meet)
        #expect(MeetingLink.find(in: ["<https://teams.microsoft.com/l/meetup-join/19%3a>"]).flatMap(MeetingLink.service) == .teams)
        #expect(MeetingLink.find(in: ["https://acme.webex.com/meet/ana"]).flatMap(MeetingLink.service) == .webex)
        #expect(MeetingLink.find(in: ["https://example.com/zoom.us/j/1", "no link"]) == nil)
    }

    @Test func urlFieldWinsOverNotes() {
        let u = MeetingLink.find(in: ["https://meet.google.com/aaa-bbbb-ccc", nil, "https://acme.zoom.us/j/1"])
        #expect(u?.host == "meet.google.com")
    }

    @Test func nativeURLs() {
        let z = MeetingLink.nativeURL(for: URL(string: "https://acme.zoom.us/j/123?pwd=xyz")!)
        #expect(z?.scheme == "zoommtg")
        #expect(z?.absoluteString.contains("confno=123") == true)
        #expect(z?.absoluteString.contains("pwd=xyz") == true)
        #expect(MeetingLink.nativeURL(for: URL(string: "https://teams.microsoft.com/l/meetup-join/x")!)?.scheme == "msteams")
        #expect(MeetingLink.nativeURL(for: URL(string: "https://meet.google.com/abc")!) == nil)
    }
}

@Suite struct CalendarLogicTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func ev(_ id: String, in minutes: Double, length: Double = 30, cal: String = "work", allDay: Bool = false,
            declined: Bool = false, link: Bool = true) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: t0.addingTimeInterval(minutes * 60), end: t0.addingTimeInterval((minutes + length) * 60),
                      calendarID: cal, isAllDay: allDay, declined: declined,
                      joinURL: link ? URL(string: "https://meet.google.com/abc") : nil)
    }

    @Test func filtersHiddenAllDayAndDeclined() {
        var l = CalendarLogic()
        l.hiddenCalendars = ["home"]
        let v = l.visible([ev("a", in: 5), ev("b", in: 6, cal: "home"), ev("c", in: 7, allDay: true), ev("d", in: 8, declined: true)])
        #expect(v.map(\.id) == ["a"])
        l.ignoreAllDay = false; l.ignoreDeclined = false
        #expect(l.visible([ev("c", in: 7, allDay: true), ev("d", in: 8, declined: true)]).count == 2)
    }

    @Test func peekAppearsAtLeadAndLeavesAfterGrace() {
        var l = CalendarLogic(); l.leadMinutes = 2
        let events = [ev("standup", in: 10)]
        #expect(l.activity(events, now: t0.addingTimeInterval(7 * 60)) == nil)
        let a = l.activity(events, now: t0.addingTimeInterval(8 * 60))
        #expect(a?.kind == .meetingSoon)
        #expect(a?.content.subtitle == "in 2 min")
        #expect(a?.actions.first?.role == .join)
        #expect(l.activity(events, now: t0.addingTimeInterval(14 * 60))?.content.subtitle == "started 4 min ago")
        #expect(l.activity(events, now: t0.addingTimeInterval(15 * 60)) == nil)
    }

    @Test func noJoinWithoutLinkOrWhenOff() {
        var l = CalendarLogic()
        #expect(l.activity([ev("x", in: 1, link: false)], now: t0)?.actions.isEmpty == true)
        l.joinButton = false
        #expect(l.activity([ev("x", in: 1)], now: t0)?.actions.isEmpty == true)
    }

    @Test func nextBoundaryIsPeekStartOrEnd() {
        var l = CalendarLogic(); l.leadMinutes = 2
        let events = [ev("a", in: 10), ev("b", in: 60)]
        #expect(l.nextBoundary(events, now: t0) == t0.addingTimeInterval(8 * 60))
        #expect(l.nextBoundary(events, now: t0.addingTimeInterval(9 * 60)) == t0.addingTimeInterval(15 * 60))
    }

    @Test func countdownWords() {
        #expect(CalendarLogic.countdown(to: t0.addingTimeInterval(61), now: t0) == "in 2 min")
        #expect(CalendarLogic.countdown(to: t0.addingTimeInterval(20), now: t0) == "now")
    }
}
