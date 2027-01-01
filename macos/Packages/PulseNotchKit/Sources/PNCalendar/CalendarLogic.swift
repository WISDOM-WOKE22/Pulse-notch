import Foundation
import PNCore

/// One calendar event, copied out of EventKit so the rules stay pure and testable.
public struct CalendarEvent: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var calendarID: String
    /// Calendar colour, "RRGGBB".
    public var colorHex: String
    public var isAllDay: Bool
    public var declined: Bool
    /// Meeting link found in the event's URL, location or notes.
    public var joinURL: URL?

    public init(id: String, title: String, start: Date, end: Date, calendarID: String = "", colorHex: String = "0A84FF",
                isAllDay: Bool = false, declined: Bool = false, joinURL: URL? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.calendarID = calendarID
        self.colorHex = colorHex; self.isAllDay = isAllDay; self.declined = declined; self.joinURL = joinURL
    }
}

/// Finds Zoom, Google Meet, Microsoft Teams and Webex links (F7).
public enum MeetingLink {
    public enum Service: String, Sendable { case zoom, meet, teams, webex }

    private static let pattern = try! NSRegularExpression(
        pattern: #"https?://(?:[a-z0-9-]+\.)*(?:zoom\.us|zoomgov\.com|meet\.google\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com)/[^\s<>"')\]]+"#,
        options: [.caseInsensitive])

    /// The first meeting link in these fields, in order (URL, location, notes).
    public static func find(in fields: [String?]) -> URL? {
        for case let text? in fields {
            let range = NSRange(text.startIndex..., in: text)
            if let m = pattern.firstMatch(in: text, range: range), let r = Range(m.range, in: text) {
                var s = String(text[r])
                while let last = s.last, ".,;:".contains(last) { s.removeLast() }
                if let url = URL(string: s) { return url }
            }
        }
        return nil
    }

    public static func service(of url: URL) -> Service? {
        let host = url.host?.lowercased() ?? ""
        if host.hasSuffix("zoom.us") || host.hasSuffix("zoomgov.com") { return .zoom }
        if host == "meet.google.com" { return .meet }
        if host.hasSuffix("teams.microsoft.com") || host.hasSuffix("teams.live.com") { return .teams }
        if host.hasSuffix("webex.com") { return .webex }
        return nil
    }

    /// The native-app URL to try first (Zoom, Teams); nil = open the web link.
    public static func nativeURL(for url: URL) -> URL? {
        switch service(of: url) {
        case .zoom:
            // https://x.zoom.us/j/123?pwd=abc → zoommtg://x.zoom.us/join?confno=123&pwd=abc
            let parts = url.pathComponents
            guard let j = parts.firstIndex(where: { $0 == "j" || $0 == "w" }), j + 1 < parts.count else { return nil }
            var c = URLComponents()
            c.scheme = "zoommtg"; c.host = url.host; c.path = "/join"
            var items = [URLQueryItem(name: "action", value: "join"), URLQueryItem(name: "confno", value: parts[j + 1])]
            if let pwd = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "pwd" })?.value {
                items.append(URLQueryItem(name: "pwd", value: pwd))
            }
            c.queryItems = items
            return c.url
        case .teams:
            guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            c.scheme = "msteams"
            return c.url
        case .meet, .webex, nil:
            return nil
        }
    }
}

/// F7 rules: which events show, when the meeting peek appears and goes.
public struct CalendarLogic: Sendable, Equatable {
    public static let peekID = "calendar.next"
    public static let joinActionPrefix = "calendar.join."

    public var hiddenCalendars: Set<String> = []
    public var ignoreAllDay = true
    public var ignoreDeclined = true
    /// Minutes before the start that the peek appears.
    public var leadMinutes = 2
    public var joinButton = true
    /// No meeting peek while a call is on (camera or mic in use).
    public var hideDuringCallsActive = true
    /// The peek stays this long after the start, so a late join is one click.
    public var graceAfterStart: TimeInterval = 5 * 60

    public init() {}

    public func visible(_ events: [CalendarEvent]) -> [CalendarEvent] {
        events.filter { e in
            !hiddenCalendars.contains(e.calendarID) && !(ignoreAllDay && e.isAllDay) && !(ignoreDeclined && e.declined)
        }
        .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    /// Events still to come or in progress, soonest first.
    public func upcoming(_ events: [CalendarEvent], now: Date) -> [CalendarEvent] {
        visible(events).filter { $0.end > now }
    }

    /// The event that owns the peek right now, if any.
    public func peekEvent(_ events: [CalendarEvent], now: Date) -> CalendarEvent? {
        let lead = TimeInterval(leadMinutes * 60)
        return visible(events).first { e in
            !e.isAllDay && now >= e.start.addingTimeInterval(-lead) && now < min(e.end, e.start.addingTimeInterval(graceAfterStart))
        }
    }

    /// The next moment the answer of `peekEvent` can change (no fixed polling, F7).
    public func nextBoundary(_ events: [CalendarEvent], now: Date) -> Date? {
        let lead = TimeInterval(leadMinutes * 60)
        let times = visible(events).filter { !$0.isAllDay }.flatMap {
            [$0.start.addingTimeInterval(-lead), min($0.end, $0.start.addingTimeInterval(graceAfterStart))]
        }
        return times.filter { $0 > now }.min()
    }

    /// "in 2 min", "now", "started 3 min ago".
    public static func countdown(to start: Date, now: Date) -> String {
        let s = Int(start.timeIntervalSince(now).rounded())
        if s > 59 { return "in \((s + 59) / 60) min" }
        if s > -60 { return "now" }
        return "started \(-s / 60) min ago"
    }

    /// The peek activity for the current moment.
    public func activity(_ events: [CalendarEvent], now: Date) -> Activity? {
        guard let e = peekEvent(events, now: now) else { return nil }
        var actions: [ActivityAction] = []
        if joinButton, e.joinURL != nil {
            actions.append(ActivityAction(id: Self.joinActionPrefix + e.id, title: "Join", symbol: "video.fill", role: .join))
        }
        var meta = ["event": e.id, "color": e.colorHex, "start": String(e.start.timeIntervalSince1970)]
        if let u = e.joinURL { meta["join"] = u.absoluteString }
        return Activity(id: Self.peekID, kind: .meetingSoon, category: .calendar,
                        content: .init(title: e.title, subtitle: Self.countdown(to: e.start, now: now),
                                       symbol: e.joinURL == nil ? "calendar" : "video.fill", status: .info, meta: meta),
                        actions: actions, startedAt: e.start.addingTimeInterval(-TimeInterval(leadMinutes * 60)), updatedAt: now)
    }
}
