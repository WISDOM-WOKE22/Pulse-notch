import AppKit
import PNCore
import PNDesign
import SwiftUI

/// Agent identity (AGENTS.md §1.1, Figma *Agent Tile*): the official logo on a dark tile, or the
/// Sparkle for custom / unknown agents. Logos are never recoloured or animated. State is shown by a
/// small badge on the corner (hand, ?, check, warning, spinner), never by tinting the mark.
public struct AgentTile: View {
    public enum Badge: Equatable { case permission, question, done, failed, running, none }

    let agent: AgentKind
    let size: CGFloat
    let badge: Badge

    public init(_ agent: AgentKind, size: CGFloat = 28, badge: Badge = .none) {
        self.agent = agent
        self.size = size
        self.badge = badge
    }

    /// Compatibility: a session state maps to its badge.
    public init(_ agent: AgentKind, size: CGFloat = 28, status: SessionState?) {
        self.init(agent, size: size, badge: status.map(Badge.init) ?? .none)
    }

    public var body: some View {
        let radius = size * 0.26
        ZStack {
            if let name = agent.logoAsset, let image = NSImage(named: name) {
                if agent.logoFillsTile {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(red: 0.145, green: 0.145, blue: 0.16))
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(size * 0.19)
                }
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(red: 0.145, green: 0.145, blue: 0.16))
                Image(systemName: "sparkle")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if badge != .none, size >= 24 { BadgeView(badge: badge, size: max(12, size * 0.36)).offset(x: size * 0.1, y: size * 0.1) }
        }
        .accessibilityLabel(agent.displayName)
    }
}

extension AgentTile.Badge {
    init(_ state: SessionState) {
        switch state {
        case .needsPermission: self = .permission
        case .needsAnswer: self = .question
        case .done: self = .done
        case .failed: self = .failed
        case .running: self = .running
        default: self = .none
        }
    }
}

private struct BadgeView: View {
    let badge: AgentTile.Badge
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(tint)
            Circle().stroke(Color.black, lineWidth: 1.5)
            switch badge {
            case .running:
                ProgressView().controlSize(.mini).tint(.white).scaleEffect(size / 22)
            default:
                Image(systemName: symbol).font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(glyph)
            }
        }
        .frame(width: size, height: size)
    }

    var tint: Color {
        switch badge {
        case .permission, .question: PN.Palette.needsInput
        case .done: PN.Palette.done
        case .failed: PN.Palette.error
        case .running: PN.Palette.running
        case .none: .clear
        }
    }
    var glyph: Color { badge == .permission || badge == .question ? PN.Palette.allowText : .white }
    var symbol: String {
        switch badge {
        case .permission: "hand.raised.fill"
        case .question: "questionmark"
        case .done: "checkmark"
        case .failed: "exclamationmark.triangle.fill"
        default: ""
        }
    }
}

extension SessionState {
    public var ringTint: Color? {
        switch self {
        case .running: PN.Palette.running
        case .needsPermission, .needsAnswer: PN.Palette.needsInput
        case .done: PN.Palette.done
        case .failed: PN.Palette.error
        case .starting, .idle, .stale, .ended: nil
        }
    }

    /// The status dot next to a session in the switcher (Figma 19).
    public var dotTint: Color {
        switch self {
        case .running, .starting: PN.Palette.running
        case .needsPermission, .needsAnswer: PN.Palette.needsInput
        case .done: PN.Palette.done
        case .failed: PN.Palette.error
        case .idle, .stale, .ended: PN.Palette.textTertiary
        }
    }

    public var label: String {
        switch self {
        case .starting: "Starting"
        case .running: "Running"
        case .needsPermission: "Needs permission"
        case .needsAnswer: "Asked a question"
        case .done: "Done"
        case .failed: "Failed"
        case .idle: "Idle"
        case .stale: "No recent activity"
        case .ended: "Ended"
        }
    }

    public var activityStatus: ActivityStatus {
        switch self {
        case .running, .starting: .running
        case .needsPermission, .needsAnswer: .needsInput
        case .done: .done
        case .failed: .error
        case .idle, .stale, .ended: .idle
        }
    }
}

/// Live elapsed time; only redraws once a second while visible.
struct Elapsed: View {
    let since: Date
    var font: Font = PN.Font.numeral(12)
    var tint: Color = PN.Palette.textSecondary

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { ctx in
            Text(Format.clock(ctx.date.timeIntervalSince(since)))
                .font(font).foregroundStyle(tint).contentTransition(.numericText())
        }
    }
}
