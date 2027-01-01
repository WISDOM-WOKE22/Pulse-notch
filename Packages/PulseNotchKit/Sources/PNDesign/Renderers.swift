import SwiftUI
import PNCore

/// What a renderer can use besides the activity itself.
public struct RenderContext {
    /// How many activities of this kind are grouped into the peek ("3 agents finished").
    public var groupCount: Int
    /// Presenting mode (F20): show generic labels, never titles, commands or track names.
    public var redacted: Bool
    /// Runs one of the activity's actions.
    public var perform: @MainActor (ActivityAction) -> Void

    public init(groupCount: Int = 1, redacted: Bool = false, perform: @escaping @MainActor (ActivityAction) -> Void = { _ in }) {
        self.groupCount = groupCount
        self.redacted = redacted
        self.perform = perform
    }
}

/// Draws one kind of activity in the wings (compact) and as a banner (peek).
/// Feature modules register their own; anything unregistered uses `ActivityRenderer.standard`.
@MainActor
public struct ActivityRenderer {
    public typealias Draw = @MainActor (Activity, RenderContext) -> AnyView
    public var leading: Draw
    public var trailing: Draw
    public var banner: Draw
    /// Split Island: the single glyph shown in the bubble beside the island (no text).
    /// Falls back to the leading wing.
    public var bubble: Draw?

    public init(leading: @escaping Draw = ActivityRenderer.standardLeading,
                trailing: @escaping Draw = ActivityRenderer.standardTrailing,
                banner: @escaping Draw = ActivityRenderer.standardBanner,
                bubble: Draw? = nil) {
        self.leading = leading
        self.trailing = trailing
        self.banner = banner
        self.bubble = bubble
    }

    public func bubbleView(_ a: Activity, _ ctx: RenderContext) -> AnyView { (bubble ?? leading)(a, ctx) }

    public static let standard = ActivityRenderer()

    public static func standardLeading(_ a: Activity, _ ctx: RenderContext) -> AnyView {
        AnyView(Image(systemName: a.content.symbol ?? "sparkle")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(a.content.status.tint)
            .contentTransition(.symbolEffect(.replace)))
    }

    public static func standardTrailing(_ a: Activity, _ ctx: RenderContext) -> AnyView {
        if ctx.groupCount > 1 {
            return AnyView(Badge("\(ctx.groupCount)", tint: a.content.status.tint.opacity(0.85)))
        }
        if let text = a.content.trailing {
            return AnyView(Text(text).font(PN.Font.numeral(12)).foregroundStyle(a.content.status.tint)
                .contentTransition(.numericText()))
        }
        if let p = a.content.progress {
            return AnyView(ProgressBar(value: p, tint: a.content.status == .info ? .white : a.content.status.tint).frame(width: 40))
        }
        return AnyView(StatusIndicator(a.content.status, size: 10))
    }

    public static func standardBanner(_ a: Activity, _ ctx: RenderContext) -> AnyView {
        AnyView(StandardBanner(activity: a, context: ctx))
    }
}

extension ActivityStatus {
    /// Wing / icon tint: status colour, or white for neutral info.
    public var tint: Color { self == .info || self == .idle ? .white : PN.color(for: self) }
}

/// Renderer lookup by `Activity.renderer`.
@MainActor
public final class RendererRegistry {
    private var renderers: [String: ActivityRenderer] = [:]
    public init() {}

    public func register(_ key: String, _ renderer: ActivityRenderer) { renderers[key] = renderer }
    public func renderer(for a: Activity) -> ActivityRenderer { renderers[a.renderer] ?? .standard }
}

/// The default banner: icon tile, title + subtitle, then the actions (LIVE_ACTIVITIES.md peek layout).
public struct StandardBanner: View {
    let activity: Activity
    let context: RenderContext
    @Environment(\.pnTextScale) private var scale

    public init(activity: Activity, context: RenderContext) {
        self.activity = activity
        self.context = context
    }

    public var body: some View {
        HStack(spacing: PN.Space.md) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(activity.content.status.tint.opacity(0.18))
                Image(systemName: activity.content.symbol ?? "sparkle")
                    .font(.system(size: 15 * scale, weight: .semibold))
                    .foregroundStyle(activity.content.status.tint)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(PN.Font.bodyEmphasis(scale)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if let sub = subtitle {
                    Text(sub).font(PN.Font.caption(scale)).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: PN.Space.sm)
            if let p = activity.content.progress, activity.actions.isEmpty {
                ProgressRing(value: p, tint: activity.content.status.tint).frame(width: 26, height: 26)
            }
            ForEach(activity.actions) { action in
                PillButton(action.title, symbol: action.symbol, role: action.role.pillRole) { context.perform(action) }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        if context.groupCount > 1 { return "\(context.groupCount) \(activity.content.meta["groupNoun"] ?? "activities") finished" }
        return context.redacted ? Redaction.title(for: activity) : activity.content.title
    }

    private var subtitle: String? {
        if context.groupCount > 1 { return nil }
        return context.redacted ? nil : activity.content.subtitle
    }
}

extension ActivityAction.Role {
    var pillRole: PillButton.Role {
        switch self {
        case .primary: .allow
        case .secondary: .glass
        case .join: .join
        case .destructive: .destructive
        }
    }
}

/// Presenting mode labels (F20): agent labels become "Agent · running", media "Now Playing".
public enum Redaction {
    public static func title(for a: Activity) -> String {
        switch a.category {
        case .agents: "Agent · \(StatusIndicator.label(a.content.status).lowercased())"
        case .commands: "Command · \(StatusIndicator.label(a.content.status).lowercased())"
        case .music: "Now Playing"
        case .calendar: "Meeting"
        case .devices, .batteryAndHUDs: a.content.title // device names and battery % aren't sensitive
        }
    }
}

/// Circular progress (battery, usage).
public struct ProgressRing: View {
    let value: Double
    let tint: Color
    let lineWidth: CGFloat

    public init(value: Double, tint: Color, lineWidth: CGFloat = 3) {
        self.value = value
        self.tint = tint
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.22), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0, min(1, value)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.easeOut(duration: 0.6), value: value) // ring.fill
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

// MARK: - Modules (F30)

/// One tab of the expanded island.
@MainActor
public struct IslandModule: Identifiable {
    public let id: String
    public var title: String
    public var symbol: String
    /// Height of the island while this module is open (220–420 pt).
    public var preferredHeight: CGFloat
    /// Blue count badge for unseen items.
    public var badge: @MainActor () -> Int
    public var content: @MainActor () -> AnyView
    /// The tile shown on Home; nil = not on Home.
    public var homeTile: (@MainActor () -> AnyView)?
    /// False for Home-only tiles (battery) that have no tab of their own.
    public var showsInTabBar: Bool
    /// The module draws its own header row (Agents, Commands: Figma 01, 04), so the shell leaves the
    /// band beside the camera empty instead of showing the title and summary.
    public var drawsOwnHeader: Bool
    /// Overrides `preferredHeight` for modules whose views differ in height (Agents › Usage).
    public var height: (@MainActor () -> CGFloat)?
    /// False hides the Home tile while it has nothing to say.
    public var showsOnHome: @MainActor () -> Bool = { true }
    /// A click on the Home tile; nil = open the module's tab.
    public var onTileTap: (@MainActor () -> Void)?

    @MainActor public var currentHeight: CGFloat { height?() ?? preferredHeight }

    public init(id: String, title: String, symbol: String, preferredHeight: CGFloat = 260,
                badge: @escaping @MainActor () -> Int = { 0 },
                content: @escaping @MainActor () -> AnyView = { AnyView(EmptyView()) },
                homeTile: (@MainActor () -> AnyView)? = nil, showsInTabBar: Bool = true, drawsOwnHeader: Bool = false) {
        self.showsInTabBar = showsInTabBar
        self.drawsOwnHeader = drawsOwnHeader
        self.id = id
        self.title = title
        self.symbol = symbol
        self.preferredHeight = preferredHeight
        self.badge = badge
        self.content = content
        self.homeTile = homeTile
    }
}

/// A glass tile for Home. `urgent` outlines it in amber (F30).
public struct HomeTile<Content: View>: View {
    let title: String
    let symbol: String
    let urgent: Bool
    let content: Content
    @Environment(\.pnTextScale) private var scale

    public init(_ title: String, symbol: String, urgent: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.urgent = urgent
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PN.Space.sm) {
            Label(title, systemImage: symbol)
                .font(PN.Font.overline(scale)).tracking(0.8).textCase(.uppercase)
                .foregroundStyle(PN.Palette.textTertiary)
            content
            Spacer(minLength: 0)
        }
        .padding(PN.Space.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: PN.Radius.card, style: .continuous).fill(PN.Palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: PN.Radius.card, style: .continuous)
            .strokeBorder(urgent ? PN.Palette.needsInput : PN.Palette.hairline, lineWidth: urgent ? 1.5 : 1))
    }
}

/// Placeholder content for modules that arrive in later milestones.
public struct ModuleEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    @Environment(\.pnTextScale) private var scale

    public init(symbol: String, title: String, message: String) {
        self.symbol = symbol
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: PN.Space.sm) {
            Image(systemName: symbol).font(.system(size: 26, weight: .regular)).foregroundStyle(PN.Palette.textTertiary)
            Text(title).font(PN.Font.bodyEmphasis(scale)).foregroundStyle(PN.Palette.textPrimary)
            Text(message).font(PN.Font.caption(scale)).foregroundStyle(PN.Palette.textSecondary)
                .multilineTextAlignment(.center).frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
