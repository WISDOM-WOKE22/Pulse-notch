import SwiftUI
import AppKit
import PNCore
import PNDesign

/// Island › Calendar (F7, Figma Screens 07): today's header and the next events with Join on the
/// left, the month at a glance on the right.
public struct CalendarModuleView: View {
    let service: CalendarService
    let presenting: Bool
    @Environment(\.pnTextScale) private var scale

    public init(service: CalendarService, presenting: Bool = false) {
        self.service = service
        self.presenting = presenting
    }

    public var body: some View {
        TimelineView(.everyMinute) { ctx in
            HStack(alignment: .top, spacing: PN.Space.xl) {
                VStack(alignment: .leading, spacing: PN.Space.sm) {
                    DayHeader(now: ctx.date)
                    switch service.access {
                    case .granted: EventList(events: service.logic.upcoming(service.events, now: ctx.date), now: ctx.date,
                                             joinButton: service.logic.joinButton, presenting: presenting)
                    case .notDetermined, .denied: EnableCard(denied: service.access == .denied) { service.requestAccess() }
                    }
                }
                .frame(width: 260, alignment: .leading)
                VStack(alignment: .trailing, spacing: PN.Space.sm) {
                    MonthHeader(now: ctx.date)
                    MonthGrid(now: ctx.date, busyDays: busyDays)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// yyyymmdd of every day with a visible event.
    private var busyDays: Set<Int> {
        Set(service.visibleEvents.map { MonthGrid.key(for: $0.start) })
    }
}

private struct DayHeader: View {
    let now: Date
    @Environment(\.pnTextScale) private var scale
    var body: some View {
        let cal = Calendar.current
        HStack(spacing: 6) {
            Text(now.formatted(.dateTime.weekday(.abbreviated)).uppercased()).foregroundStyle(PN.Palette.error)
            Text("\(cal.component(.day, from: now))").foregroundStyle(PN.Palette.textPrimary)
            Text("W\(cal.component(.weekOfYear, from: now))").foregroundStyle(PN.Palette.error.opacity(0.55))
        }
        .font(.system(size: 17 * scale, weight: .semibold))
        .frame(height: 28)
    }
}

private struct MonthHeader: View {
    let now: Date
    @Environment(\.pnTextScale) private var scale
    var body: some View {
        HStack(spacing: PN.Space.sm) {
            CircleIcon(symbol: "plus", label: "New event in Calendar") { CalendarApp.open(new: true) }
            CircleIcon(symbol: "arrow.up.left.and.arrow.down.right", label: "Open Calendar") { CalendarApp.open(new: false) }
            Text(now.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.system(size: 17 * scale, weight: .semibold)).foregroundStyle(PN.Palette.error)
                .padding(.leading, PN.Space.xs)
        }
        .frame(height: 28)
    }
}

private struct CircleIcon: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(PN.Palette.textPrimary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(hover ? PN.Palette.glassStrong : PN.Palette.glass))
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel(label).help(label)
    }
}

private struct EventList: View {
    let events: [CalendarEvent]
    let now: Date
    let joinButton: Bool
    let presenting: Bool

    var body: some View {
        let groups = grouped(Array(events.prefix(6)))
        if events.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing coming up").font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
                Text("Your next two weeks are clear.").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
            }
            .padding(.top, PN.Space.sm)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: PN.Space.sm) {
                    ForEach(groups, id: \.day) { g in
                        if !Calendar.current.isDate(g.day, inSameDayAs: now) {
                            Text(g.day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()).uppercased())
                                .font(PN.Font.overline()).foregroundStyle(PN.Palette.textTertiary).padding(.top, 2)
                        }
                        ForEach(g.events) { e in EventCard(event: e, now: now, joinButton: joinButton, presenting: presenting) }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func grouped(_ list: [CalendarEvent]) -> [(day: Date, events: [CalendarEvent])] {
        let cal = Calendar.current
        var out: [(day: Date, events: [CalendarEvent])] = []
        for e in list {
            let d = cal.startOfDay(for: max(e.start, now))
            if let i = out.firstIndex(where: { $0.day == d }) { out[i].events.append(e) } else { out.append((d, [e])) }
        }
        return out
    }
}

private struct EventCard: View {
    let event: CalendarEvent
    let now: Date
    let joinButton: Bool
    let presenting: Bool
    @Environment(\.pnTextScale) private var scale

    var body: some View {
        let color = Color(hex: UInt32(event.colorHex, radix: 16) ?? 0x0A84FF)
        HStack(spacing: PN.Space.sm) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(presenting ? "Event" : event.title).font(PN.Font.bodyEmphasis(scale)).lineLimit(1)
                Text(timeText).font(PN.Font.body(scale)).opacity(0.8).lineLimit(1)
            }
            .foregroundStyle(color.mix(with: .white, by: 0.25))
            Spacer(minLength: 4)
            if joinButton, let url = event.joinURL {
                PillButton("Join", role: .join) { CalendarService.join(url) }
            }
        }
        .padding(.leading, PN.Space.sm).padding(.trailing, PN.Space.sm)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: PN.Radius.button, style: .continuous).fill(color.opacity(0.28)))
        .accessibilityElement(children: .combine)
    }

    private var timeText: String {
        let f = Date.FormatStyle.dateTime.hour().minute()
        if event.start <= now && event.end > now { return "Now · until \(event.end.formatted(f))" }
        return "\(event.start.formatted(f)) – \(event.end.formatted(f))"
    }
}

private struct EnableCard: View {
    let denied: Bool
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: PN.Space.sm) {
            Text("See your next meeting here").font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
            Text(denied ? "Calendar access is off. Turn it on in System Settings › Privacy › Calendars."
                        : "PulseNotch reads your calendars on this Mac to show what's next and a Join button. Nothing leaves your Mac.")
                .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            PillButton(denied ? "Open Settings" : "Enable", role: .allow, action: action)
        }
        .padding(PN.Space.md)
        .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.elevated))
    }
}

/// Monday-first month grid: weekends dimmed, a dot under days with events, today in a red circle.
private struct MonthGrid: View {
    static func key(for date: Date) -> Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    let now: Date
    let busyDays: Set<Int>
    @Environment(\.pnTextScale) private var scale

    var body: some View {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let month = cal.dateInterval(of: .month, for: now)!
        let days = cal.range(of: .day, in: .month, for: now)!.count
        let lead = (cal.component(.weekday, from: month.start) - cal.firstWeekday + 7) % 7
        let today = cal.component(.day, from: now)
        let cells: [Int?] = Array(repeating: nil, count: lead) + (1...days).map { Optional($0) }
        let symbols = ["M", "T", "W", "T", "F", "S", "S"]
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                Text(symbols[i]).font(.system(size: 11 * scale, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).frame(height: 18)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { i, day in
                if let day {
                    let weekend = i % 7 >= 5
                    let busy = busyDays.contains(cal.component(.year, from: now) * 10_000 + cal.component(.month, from: now) * 100 + day)
                    ZStack {
                        if day == today { Circle().fill(PN.Palette.error).frame(width: 26, height: 26) }
                        Text("\(day)").font(.system(size: 13 * scale, weight: .semibold).monospacedDigit())
                            .foregroundStyle(day == today || !weekend ? PN.Palette.textPrimary : PN.Palette.textTertiary)
                        if busy && day != today {
                            Circle().fill(PN.Palette.textSecondary).frame(width: 3, height: 3).offset(y: 11)
                        }
                    }
                    .frame(height: 30)
                } else {
                    Color.clear.frame(height: 30)
                }
            }
        }
        .accessibilityLabel(now.formatted(.dateTime.month(.wide).year()))
    }
}

enum CalendarApp {
    /// Calendar has no public "new event" URL, so + and ⤢ both open Calendar (today's view).
    @MainActor static func open(new: Bool) {
        let url = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
