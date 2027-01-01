import SwiftUI
import PNCore

// Shared island controls (Figma *Island v3* components). They never take keyboard focus from
// the frontmost app: buttons are plain, and the panel is non-activating.

/// Capsule button. `.allow` is the one warm-orange action that needs you; `.glass` is secondary.
public struct PillButton: View {
    public enum Role: Sendable { case allow, glass, join, destructive }

    let title: String
    let symbol: String?
    let role: Role
    let keycap: String?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.pnMotion) private var motion
    @Environment(\.pnTextScale) private var scale

    public init(_ title: String, symbol: String? = nil, role: Role = .glass, keycap: String? = nil,
                action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.role = role
        self.keycap = keycap
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: PN.Space.xs + 2) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12 * scale, weight: .semibold)) }
                Text(title).font(PN.Font.bodyEmphasis(scale))
                if let keycap { Keycap(keycap, onLight: role == .allow || role == .join) }
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, PN.Space.md + 2)
            .frame(height: 30)
            .background(Capsule().fill(background))
            .overlay(Capsule().fill(Color.white.opacity(hovering ? 0.10 : 0)))
            .scaleEffect(hovering && motion.allowsScale ? 1.06 : 1)
            .animation(motion.prePulse, value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
    }

    private var background: Color {
        switch role {
        case .allow: PN.Palette.allow
        case .glass: PN.Palette.glassStrong
        case .join: PN.Palette.join
        case .destructive: PN.Palette.error.opacity(0.22)
        }
    }

    private var foreground: Color {
        switch role {
        case .allow: PN.Palette.allowText
        case .join: .black
        case .glass: PN.Palette.textPrimary
        case .destructive: PN.Palette.error
        }
    }
}

/// Round glass icon button (play/pause, close, more).
public struct IconButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.pnMotion) private var motion

    public init(_ symbol: String, label: String, size: CGFloat = 30, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(PN.Palette.textPrimary)
                .frame(width: size, height: size)
                .background(Circle().fill(PN.Palette.glassStrong.opacity(hovering ? 1.4 : 1)))
                .scaleEffect(hovering && motion.allowsScale ? 1.06 : 1)
                .animation(motion.prePulse, value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
    }
}

/// A keyboard shortcut keycap. `esc` is spelled out (FEATURES tokens).
public struct Keycap: View {
    let text: String
    let onLight: Bool
    @Environment(\.pnTextScale) private var scale

    public init(_ text: String, onLight: Bool = false) {
        self.text = text
        self.onLight = onLight
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10 * scale, weight: .semibold, design: .rounded))
            .foregroundStyle(onLight ? Color.black.opacity(0.7) : PN.Palette.textSecondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 16)
            .background(RoundedRectangle(cornerRadius: PN.Radius.keycap, style: .continuous)
                .fill(onLight ? Color.black.opacity(0.12) : PN.Palette.glass))
            .overlay(RoundedRectangle(cornerRadius: PN.Radius.keycap, style: .continuous)
                .strokeBorder(onLight ? Color.black.opacity(0.1) : PN.Palette.hairline))
    }
}

/// Small count / label badge.
public struct Badge: View {
    let text: String
    let tint: Color
    @Environment(\.pnTextScale) private var scale

    public init(_ text: String, tint: Color = PN.Palette.glassStrong) {
        self.text = text
        self.tint = tint
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10 * scale, weight: .semibold).monospacedDigit())
            .foregroundStyle(PN.Palette.textPrimary)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: PN.Radius.badge, style: .continuous).fill(tint))
    }
}

/// Thin progress bar (volume, brightness, scrubber).
public struct ProgressBar: View {
    let value: Double
    let tint: Color

    public init(value: Double, tint: Color = .white) {
        self.value = value
        self.tint = tint
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule().fill(tint).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: 4)
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

/// Status is never shown by colour alone: each state also has its own shape (PRD §7).
public struct StatusIndicator: View {
    let status: ActivityStatus
    let size: CGFloat
    @State private var pulsing = false
    @Environment(\.pnMotion) private var motion

    public init(_ status: ActivityStatus, size: CGFloat = 10) {
        self.status = status
        self.size = size
    }

    public var body: some View {
        ZStack {
            switch status {
            case .idle, .info:
                Circle().strokeBorder(PN.Palette.idle, lineWidth: 1.5)
            case .running:
                Circle().fill(PN.Palette.running)
                Circle().stroke(PN.Palette.running.opacity(0.35), lineWidth: 3).padding(-2)
            case .needsInput:
                Circle().fill(PN.Palette.needsInput)
                Circle().stroke(PN.Palette.needsInput.opacity(pulsing ? 0 : 0.5), lineWidth: 3)
                    .scaleEffect(pulsing && motion.allowsScale ? 1.8 : 1)
            case .done:
                Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(PN.Palette.done)
            case .error:
                Image(systemName: "exclamationmark.circle.fill").resizable().foregroundStyle(PN.Palette.error)
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            guard status == .needsInput else { return }
            withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulsing = true }
        }
        .accessibilityLabel(Self.label(status))
    }

    public static func label(_ status: ActivityStatus) -> String {
        switch status {
        case .running: "Running"
        case .needsInput: "Needs you"
        case .done: "Done"
        case .error: "Failed"
        case .idle: "Idle"
        case .info: "Info"
        }
    }
}

/// A 1 pt violet border plus a 3 pt glow at 24 %: keyboard selection and the reply field only.
public struct FocusRing: ViewModifier {
    let active: Bool
    let radius: CGFloat

    public func body(content: Content) -> some View {
        content.overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(PN.Palette.focus, lineWidth: active ? 1 : 0)
                .shadow(color: PN.Palette.focus.opacity(active ? 0.24 : 0), radius: 3)
        )
    }
}

extension View {
    public func pnFocusRing(_ active: Bool, radius: CGFloat = PN.Radius.row) -> some View {
        modifier(FocusRing(active: active, radius: radius))
    }
}
