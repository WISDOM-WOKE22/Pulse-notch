import PNCore
import PNDesign
import SwiftUI

/// Running sessions of one provider, parsed from the running activity's `providers` meta
/// (`claude-code:3,codex:2`, lead's provider first).
public struct ProviderGroup: Hashable, Sendable {
    public let agent: AgentKind
    public let count: Int

    public static func parse(_ meta: String?) -> [ProviderGroup] {
        guard let meta, !meta.isEmpty else { return [] }
        return meta.split(separator: ",").compactMap { part in
            guard let i = part.lastIndex(of: ":"), let n = Int(part[part.index(after: i)...]), n > 0 else { return nil }
            return ProviderGroup(agent: AgentKind(wire: String(part[..<i])), count: n)
        }
    }

    /// From a running activity: its provider list, or the lead agent alone (older payloads).
    public static func groups(of activity: Activity) -> [ProviderGroup] {
        let parsed = parse(activity.content.meta["providers"])
        if !parsed.isEmpty { return parsed }
        return [ProviderGroup(agent: AgentKind(wire: activity.content.meta["agent"] ?? ""), count: max(1, Int(activity.content.meta["count"] ?? "") ?? 1))]
    }
}

extension AgentKind {
    /// Spinner colour per provider. The logo itself is never tinted (AGENTS.md §1.1); this only
    /// colours the ring around the work, so sessions of different providers read apart.
    var spinnerTint: Color {
        switch self {
        case .claudeCode: Color(hex: 0xD97757)
        case .codex, .cursor, .opencode: Color.white.opacity(0.9)
        case .copilot: Color(hex: 0xA371F7)
        case .gemini: Color(hex: 0x4796E3)
        case .amp: Color(hex: 0xF34E3F)
        case .aider: Color(hex: 0x30D158)
        case .custom: PN.Palette.running
        }
    }
}

/// One provider's spinner: a comet ring that keeps turning while its sessions work, with the
/// number of sessions inside when there is more than one. A single Claude Code session gets the
/// cycling ✻ star of Claude Code's own terminal spinner; others a breathing dot.
/// Reduce Motion: a still ring (count / dot stays).
struct AgentSpinner: View {
    let group: ProviderGroup
    var size: CGFloat = 20
    @Environment(\.pnMotion) private var motion

    private static let claudeFrames = ["·", "✢", "✳", "✶", "✻", "✽", "✻", "✶", "✳", "✢"]

    var body: some View {
        let tint = group.agent.spinnerTint
        let line = max(1.6, size * 0.1)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !motion.allowsScale)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            // Several sessions spin a touch faster: busier provider, busier ring.
            let period = group.count > 1 ? 0.95 : 1.25
            let angle = motion.allowsScale ? (t / period).truncatingRemainder(dividingBy: 1) * 360 : -90
            let breathe = motion.allowsScale ? 0.75 + 0.25 * sin(t * 3.2) : 1
            ZStack {
                Circle().stroke(tint.opacity(0.16), lineWidth: line)
                Circle().trim(from: 0, to: 0.72)
                    .stroke(AngularGradient(gradient: Gradient(colors: [tint.opacity(0), tint.opacity(0.55), tint]),
                                            center: .center, startAngle: .degrees(0), endAngle: .degrees(0.72 * 360)),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(angle))
                center(tint: tint, t: t, breathe: breathe)
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private func center(tint: Color, t: TimeInterval, breathe: Double) -> some View {
        if group.count > 1 {
            Text("\(min(group.count, 99))")
                .font(PN.Font.numeral(size * (group.count > 9 ? 0.4 : 0.5)))
                .foregroundStyle(PN.Palette.textPrimary)
                .contentTransition(.numericText())
                .animation(motion.pop, value: group.count)
        } else if group.agent == .claudeCode {
            let frames = Self.claudeFrames
            let i = motion.allowsScale ? Int(t / 0.12) % frames.count : 4
            Text(frames[i]).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(tint)
        } else {
            Circle().fill(tint).frame(width: size * 0.24, height: size * 0.24).scaleEffect(breathe)
        }
    }
}

/// Right wing while agents run: one spinner per provider. The wing is 56 pt, so two rings at
/// most; further providers fold into "+N" (their sessions).
struct AgentProviderSpinners: View {
    let groups: [ProviderGroup]
    @Environment(\.pnMotion) private var motion

    var body: some View {
        let shown = Array(groups.prefix(2))
        let extra = groups.dropFirst(2).reduce(0) { $0 + $1.count }
        HStack(spacing: 3) {
            ForEach(shown, id: \.agent.wire) { g in
                AgentSpinner(group: g, size: shown.count == 1 ? 20 : (extra > 0 ? 15 : 17))
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
            if extra > 0 {
                Text("+\(extra)").font(PN.Font.numeral(10)).foregroundStyle(PN.Palette.textSecondary)
                    .fixedSize()
            }
        }
        .animation(motion.pop, value: groups)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(groups.map { "\($0.count) \($0.agent.displayName) \($0.count == 1 ? "session" : "sessions")" }
            .joined(separator: ", ") + " running")
    }
}

/// Left wing while several providers run: their logos, overlapped (lead in front), sized to fit
/// the 40 pt wing.
struct AgentLogoStack: View {
    let agents: [AgentKind]
    var size: CGFloat = 18

    var body: some View {
        let shown = Array(agents.prefix(3))
        ZStack(alignment: .leading) {
            ForEach(Array(shown.enumerated().reversed()), id: \.element.wire) { i, agent in
                AgentTile(agent, size: size)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).stroke(Color.black, lineWidth: 1.5))
                    .offset(x: CGFloat(i) * size * step(shown.count))
            }
        }
        .frame(width: size + CGFloat(max(0, shown.count - 1)) * size * step(shown.count), alignment: .leading)
    }

    private func step(_ n: Int) -> CGFloat { n > 2 ? 0.36 : 0.5 }
}
