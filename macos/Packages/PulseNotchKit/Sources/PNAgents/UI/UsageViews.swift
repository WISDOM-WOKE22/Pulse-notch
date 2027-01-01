import PNCore
import PNDesign
import SwiftUI

// Usage (AGENTS.md §12; Figma Screens 27–32).

extension AgentKind {
    /// Bar and dot colour in charts. Chosen to be told apart on black; logos are never recoloured.
    var chartColor: Color {
        switch self {
        case .claudeCode: Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
        case .codex: Color(red: 0x6E / 255, green: 0x7B / 255, blue: 1)
        case .gemini: Color(red: 0x3F / 255, green: 0xB6 / 255, blue: 0xA8 / 255)
        case .copilot: Color(red: 0xC7 / 255, green: 0x7D / 255, blue: 0xD9 / 255)
        default: Color(red: 0xB0 / 255, green: 0xB4 / 255, blue: 0xBE / 255)
        }
    }
}

private func limitTint(_ left: Double) -> Color { left < 0.2 ? PN.Palette.needsInput : PN.Palette.running }

/// The agent's logo in a ring showing how much of its 5-hour limit is left. No limit known: no arc.
struct LimitRing: View {
    let row: UsageOverview.Row
    let size: CGFloat

    var body: some View {
        let line = max(2.5, size * 0.075)
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: line)
            if let left = row.left {
                Circle().trim(from: 0, to: left)
                    .stroke(limitTint(left), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            AgentTile(row.agent, size: size * 0.66)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.agent.displayName), \(row.left.map(UsageOverview.percentLeft) ?? "no limit reported")")
    }
}

struct UsageStat: View {
    let value: String
    let label: String
    var valueSize: CGFloat = 13
    var spacing: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(value).font(.system(size: valueSize, weight: .semibold).monospacedDigit()).foregroundStyle(PN.Palette.textPrimary)
            Text(label).font(.system(size: 11)).foregroundStyle(PN.Palette.textTertiary)
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Strip (Figma 27–29)

/// What a hover shows below the notch: the song, if one is on, and today's AI usage.
/// 450 × 40 pt; the shell scales it with Look › Size.
public struct UsageStripView<Song: View>: View {
    let service: AgentsService
    let presenting: Bool
    let hasSong: Bool
    let song: Song
    let openSong: () -> Void
    let openUsage: () -> Void

    public init(service: AgentsService, presenting: Bool, hasSong: Bool, openSong: @escaping () -> Void,
                openUsage: @escaping () -> Void, @ViewBuilder song: () -> Song) {
        self.service = service; self.presenting = presenting; self.hasSong = hasSong
        self.openSong = openSong; self.openUsage = openUsage; self.song = song()
    }

    public var body: some View {
        let o = service.usageOverview
        HStack(spacing: 12) {
            if hasSong {
                Button(action: openSong) { song.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Media")
                Rectangle().fill(PN.Palette.hairline).frame(width: 1, height: 28)
            }
            Button(action: openUsage) {
                usage(o).frame(maxWidth: hasSong ? nil : .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(presenting ? "" : UsageOverview.estimateHelp)
            .accessibilityHint("Opens Usage")
        }
        .frame(height: 40)
        .onAppear { service.refreshUsage() }
    }

    @ViewBuilder private func usage(_ o: UsageOverview) -> some View {
        if !hasSong, o.rows.count == 1, let r = o.rows.first {
            HStack(spacing: 12) {
                LimitRing(row: r, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.agent.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                    Text(limitLine(r)).font(.system(size: 13)).foregroundStyle(r.isLow ? PN.Palette.needsInput : PN.Palette.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if !presenting, r.day != nil { stats(o) }
            }
        } else {
            HStack(spacing: 6) {
                let size: CGFloat = o.rows.count == 1 ? 36 : 32
                ForEach(o.rows.prefix(3)) { LimitRing(row: $0, size: size) }
                if o.rows.count > 3 {
                    Text("+\(o.rows.count - 3)").font(.system(size: 11, weight: .semibold)).foregroundStyle(PN.Palette.textSecondary)
                }
                if !hasSong {
                    Spacer(minLength: 8)
                    if !presenting, o.hasTokens { stats(o) }
                } else if !presenting, o.hasTokens {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(o.costText.map { "\($0) today" } ?? "\(UsageOverview.count(o.tokens)) today")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(PN.Palette.textPrimary)
                        Text("\(UsageOverview.count(o.tokens)) tokens · \(UsageOverview.count(o.tokensThisHour))/h")
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(PN.Palette.textTertiary)
                    }
                    .lineLimit(1).fixedSize()
                    .padding(.leading, 6)
                } else if let r = o.rows.first, o.rows.count == 1 {
                    Text(r.left.map(UsageOverview.percentLeft) ?? r.agent.displayName)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1).fixedSize()
                        .padding(.leading, 6)
                }
            }
        }
    }

    private func stats(_ o: UsageOverview) -> some View {
        HStack(spacing: 21) {
            if let c = o.costText { UsageStat(value: c, label: "Spent today") }
            UsageStat(value: UsageOverview.count(o.tokens), label: "Tokens")
            UsageStat(value: UsageOverview.count(o.tokensThisHour), label: "This hour")
        }
    }

    private func limitLine(_ r: UsageOverview.Row) -> String {
        guard let left = r.left else { return "No limit reported" }
        return [UsageOverview.percentLeft(left), r.resetsAt.map { "resets \(UsageOverview.clock($0))" }].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Home tile (Figma 32)

public struct UsageHomeTile: View {
    let service: AgentsService
    let presenting: Bool
    public init(service: AgentsService, presenting: Bool) { self.service = service; self.presenting = presenting }

    public var body: some View {
        let o = service.usageOverview
        let counts = "\(UsageOverview.count(o.tokens)) · \(UsageOverview.count(o.tokensThisHour))/h"
        VStack(alignment: .leading, spacing: 3) {
            if presenting {
                Text("Hidden while presenting").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
            } else if !o.hasTokens {
                Text("Nothing yet").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
            } else {
                Text(o.costText ?? UsageOverview.count(o.tokens)).font(PN.Font.bodyEmphasis().monospacedDigit()).foregroundStyle(PN.Palette.textPrimary)
                Text(counts).font(PN.Font.caption().monospacedDigit()).foregroundStyle(PN.Palette.textSecondary)
            }
        }
        .lineLimit(1)
        .onAppear { service.refreshUsage() }
    }
}

// MARK: - Usage view (Figma 30, 31)

struct UsageView: View {
    let service: AgentsService

    var body: some View {
        let o = service.usageOverview
        Group {
            if o.rows.isEmpty {
                ModuleEmptyState(symbol: "gauge.with.dots.needle.67percent", title: "No AI usage today",
                                 message: "Tokens and spend from Claude Code and Codex show up here as you work.")
            } else if o.rows.count == 1 {
                HStack(alignment: .top, spacing: 12) {
                    LimitsCard(row: o.rows[0], service: service).frame(width: 228)
                    TodayCard(overview: o)
                }
                .frame(height: 136)
            } else {
                VStack(spacing: 12) {
                    totals(o)
                    VStack(spacing: 8) { ForEach(o.rows.prefix(AgentsService.maxUsageRows)) { AgentUsageRow(row: $0, service: service) } }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(UsageCard())
                }
            }
        }
        .onAppear { service.refreshUsage() }
    }

    private func totals(_ o: UsageOverview) -> some View {
        HStack(alignment: .bottom, spacing: 32) {
            TodayStats(overview: o, spacing: 32)
            Spacer(minLength: 0)
            if o.hasTokens { HourChart(overview: o, gap: 4).frame(width: 172, height: 42) }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }
}

private struct UsageCard: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous).fill(PN.Palette.glass)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(PN.Palette.hairline))
    }
}

private struct TodayStats: View {
    let overview: UsageOverview
    let spacing: CGFloat
    var body: some View {
        HStack(spacing: spacing) {
            if let c = overview.costText { UsageStat(value: c, label: "Spent today") }
            UsageStat(value: UsageOverview.count(overview.tokens), label: "Tokens today")
            UsageStat(value: UsageOverview.count(overview.tokensThisHour), label: "This hour")
        }
        .help(UsageOverview.estimateHelp)
    }
}

struct LimitsCard: View {
    let row: UsageOverview.Row
    let service: AgentsService

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                LimitRing(row: row, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.agent.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                    Text(row.resetsAt.map { "Resets at \(UsageOverview.clock($0))" } ?? (row.weekLeft == nil ? "No limit reported" : "This week's limit"))
                        .font(.system(size: 11)).foregroundStyle(PN.Palette.textSecondary)
                }
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            if row.left == nil && row.weekLeft == nil {
                missing
            } else {
                VStack(spacing: 10) {
                    if let l = row.left { bar("5 hours", l) }
                    if let w = row.weekLeft { bar("This week", w).help(row.weekResetsAt.map { "Resets \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "") }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(UsageCard())
    }

    @ViewBuilder private var missing: some View {
        if service.canConnectLimits(row.agent) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Claude Code shares its limits through its status line.")
                    .font(.system(size: 11)).foregroundStyle(PN.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                PillButton("Show limits…", role: .glass) { service.connectLimits?() }
            }
        } else {
            Text(row.agent == .claudeCode ? "Limits appear after Claude Code's next answer, on Pro, Max and Ultra plans."
                                          : "\(row.agent.displayName) doesn't report a limit.")
                .font(.system(size: 11)).foregroundStyle(PN.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bar(_ title: String, _ left: Double) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title).foregroundStyle(PN.Palette.textSecondary)
                Spacer()
                Text(UsageOverview.percentLeft(left)).foregroundStyle(left < 0.2 ? PN.Palette.needsInput : PN.Palette.textPrimary)
            }
            .font(.system(size: 11).monospacedDigit())
            LimitBar(left: left)
        }
        .accessibilityElement(children: .combine)
    }
}

struct LimitBar: View {
    let left: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule().fill(limitTint(left)).frame(width: max(left > 0 ? 4 : 0, g.size.width * left))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct TodayCard: View {
    let overview: UsageOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayStats(overview: overview, spacing: 28)
            Spacer(minLength: 10)
            if overview.hasTokens {
                HourChart(overview: overview, gap: 5).frame(height: 44)
                HStack {
                    Text(String(format: "%02d:00", overview.chartHours.lowerBound))
                    Spacer()
                    Text("Now")
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(PN.Palette.textTertiary)
                .padding(.top, 5)
            } else {
                Text(overview.rows.first?.day == nil && !["claude-code", "codex"].contains(overview.rows.first?.agent.wire ?? "")
                     ? "\(overview.rows.first?.agent.displayName ?? "This agent") doesn't report tokens." : "No tokens yet today.")
                    .font(.system(size: 11)).foregroundStyle(PN.Palette.textSecondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(UsageCard())
    }
}

/// Tokens per hour, stacked by agent; the current hour is solid, earlier ones are dimmed.
struct HourChart: View {
    let overview: UsageOverview
    let gap: CGFloat

    var body: some View {
        let hours = Array(overview.chartHours)
        let totals = hours.map { h in overview.rows.reduce(0) { $0 + ($1.day?.tokensByHour[h] ?? 0) } }
        let top = CGFloat(max(1, totals.max() ?? 1))
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: hours.count > 12 ? 2 : gap) {
                ForEach(Array(zip(hours, totals)), id: \.0) { h, total in
                    // The busiest agent sits at the bottom of every bar.
                    VStack(spacing: 1) {
                        if total == 0 {
                            RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.14)).frame(height: 2)
                        } else {
                            ForEach(overview.rows.reversed()) { r in
                                let n = r.day?.tokensByHour[h] ?? 0
                                if n > 0 {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(r.agent.chartColor)
                                        .frame(height: max(2, (g.size.height - CGFloat(overview.rows.count - 1)) * CGFloat(n) / top))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .opacity(h == overview.hour || total == 0 ? 1 : 0.6)
                    .contentShape(Rectangle())
                    .help("\(String(format: "%02d:00", h)) · \(UsageOverview.count(total)) tokens")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(h):00, \(UsageOverview.count(total)) tokens")
                }
            }
        }
    }
}

struct AgentUsageRow: View {
    let row: UsageOverview.Row
    let service: AgentsService

    var body: some View {
        HStack(spacing: 10) {
            AgentTile(row.agent, size: 28)
            Text(row.agent.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                .lineLimit(1).frame(width: 92, alignment: .leading)
            limit
            Spacer(minLength: 0)
            if let d = row.day, d.tokens > 0 {
                Circle().fill(row.agent.chartColor).frame(width: 6, height: 6)
                Text(UsageOverview.count(d.tokens)).font(.system(size: 13).monospacedDigit()).foregroundStyle(PN.Palette.textSecondary)
                    .frame(width: 44, alignment: .trailing)
            }
            Text(UsageOverview.cost(row.day) ?? "–").font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(row.day?.pricedTokens ?? 0 > 0 ? PN.Palette.textPrimary : PN.Palette.textTertiary)
                .frame(minWidth: 62, alignment: .trailing)
        }
        .lineLimit(1)
        .frame(height: 28)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var limit: some View {
        if let l = row.left ?? row.weekLeft {
            LimitBar(left: l).frame(width: 110)
            Text(UsageOverview.percentLeft(l)).font(.system(size: 11).monospacedDigit())
                .foregroundStyle(l < 0.2 ? PN.Palette.needsInput : PN.Palette.textSecondary)
                .help([row.left == nil ? "This week" : "5 hours", row.resetsAt.map { "resets \(UsageOverview.clock($0))" },
                       row.left == nil ? nil : row.weekLeft.map { "this week \(UsageOverview.percentLeft($0))" }].compactMap { $0 }.joined(separator: " · "))
        } else if service.canConnectLimits(row.agent) {
            Button { service.connectLimits?() } label: {
                Text("Show limits…").font(.system(size: 11, weight: .medium)).foregroundStyle(PN.Palette.running).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text("No limit reported").font(.system(size: 11)).foregroundStyle(PN.Palette.textTertiary)
        }
    }
}
