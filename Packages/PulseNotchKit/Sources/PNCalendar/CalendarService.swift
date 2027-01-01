import AppKit
import EventKit
import Observation
import PNCore

/// F7 via EventKit (public). Reads events from the start of this month to two weeks ahead,
/// refreshes on `EKEventStoreChanged` and wakes only at the next event boundary (no polling).
@MainActor
@Observable
public final class CalendarService: NotchService {
    public enum Access: Equatable, Sendable { case notDetermined, granted, denied }

    public nonisolated let id = "calendar.events"
    public nonisolated let category = ActivityCategory.calendar

    public var logic = CalendarLogic() { didSet { publish() } }
    /// Calls & meetings: no meeting peek while the camera or mic is in use (hideDuringCalls).
    @ObservationIgnored public var inCall: (@MainActor () -> Bool)?

    public private(set) var access: Access = CalendarService.currentAccess()
    /// Every event read (unfiltered); views use `visibleEvents`.
    public private(set) var events: [CalendarEvent] = []
    /// The user's calendars, for Settings (id, title, colour).
    public private(set) var calendars: [(id: String, title: String, colorHex: String)] = []
    public var visibleEvents: [CalendarEvent] { logic.visible(events) }

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private weak var sink: (any ActivitySink)?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var wake: Task<Void, Never>?
    @ObservationIgnored private var published = false
    @ObservationIgnored private var running = false

    public init() {}

    public static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    public func start(sink: any ActivitySink) async throws {
        self.sink = sink
        running = true
        access = Self.currentAccess()
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
        }
        reload()
    }

    public func stop() async {
        running = false
        wake?.cancel(); wake = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if published { sink?.remove(id: CalendarLogic.peekID); published = false }
    }

    /// Shows the system prompt (only ever from a user action: the module's or Settings' Enable button).
    public func requestAccess() {
        Task { @MainActor in
            _ = try? await store.requestFullAccessToEvents()
            access = Self.currentAccess()
            if access == .denied, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
            reload()
        }
    }

    public func reload() {
        access = Self.currentAccess()
        guard access == .granted else { events = []; calendars = []; publish(); return }
        let cal = Calendar.current
        let now = Date()
        let monthStart = cal.dateInterval(of: .month, for: now)?.start ?? cal.startOfDay(for: now)
        let monthEnd = cal.dateInterval(of: .month, for: now)?.end ?? now
        let end = max(monthEnd, cal.date(byAdding: .day, value: 14, to: now) ?? now)
        let all = store.calendars(for: .event)
        calendars = all.map { ($0.calendarIdentifier, $0.title, Self.hex($0.color)) }
        let predicate = store.predicateForEvents(withStart: monthStart, end: end, calendars: all)
        events = store.events(matching: predicate).map(Self.convert)
        publish()
    }

    /// Opens the meeting: the native app when installed (Zoom, Teams), otherwise the browser.
    public static func join(_ url: URL) {
        if let native = MeetingLink.nativeURL(for: url), NSWorkspace.shared.urlForApplication(toOpen: native) != nil {
            NSWorkspace.shared.open(native)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Previews and UI checks only: shows these events as if access were granted (never reads EventKit).
    public func showPreview(events: [CalendarEvent]) {
        access = .granted
        self.events = events
    }

    public func event(id: String) -> CalendarEvent? { events.first { $0.id == id } }

    private func publish() {
        guard running else { return }
        let now = Date()
        let muted = logic.hideDuringCallsActive && (inCall?() ?? false)
        if !muted, let a = logic.activity(events, now: now) {
            sink?.upsert(a); published = true
        } else if published {
            sink?.remove(id: CalendarLogic.peekID); published = false
        }
        scheduleWake(now: now)
    }

    private func scheduleWake(now: Date) {
        wake?.cancel()
        var next = logic.nextBoundary(events, now: now)
        // While the peek shows, its countdown ticks each minute; at midnight the day changes.
        if published { next = min(next ?? .distantFuture, now.addingTimeInterval(60 - now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60))) }
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 1)
        let at = min(next ?? midnight, midnight)
        wake = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(1, at.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            if Calendar.current.isDateInToday(at) { self.publish() } else { self.reload() }
        }
    }

    private static func convert(_ e: EKEvent) -> CalendarEvent {
        let declined = e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
        let join = MeetingLink.find(in: [e.url?.absoluteString, e.location, e.notes])
        let id = (e.calendarItemIdentifier) + "@" + String(Int(e.startDate.timeIntervalSince1970))
        return CalendarEvent(id: id, title: e.title?.isEmpty == false ? e.title! : "Untitled event",
                             start: e.startDate, end: e.endDate, calendarID: e.calendar?.calendarIdentifier ?? "",
                             colorHex: hex(e.calendar?.color), isAllDay: e.isAllDay, declined: declined, joinURL: join)
    }

    private static func hex(_ c: NSColor?) -> String {
        guard let c = c?.usingColorSpace(.sRGB) else { return "0A84FF" }
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
