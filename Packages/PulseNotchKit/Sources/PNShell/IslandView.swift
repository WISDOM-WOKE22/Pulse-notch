import SwiftUI
import PNCore
import PNDesign

/// What a hover shows below the notch before the island is opened. Made by the app.
@MainActor
public struct IslandStrip {
    /// False: a hover opens the island straight away, as there's nothing to put in the strip.
    public var isAvailable: () -> Bool
    public var content: () -> AnyView
    /// A click that no part of the strip handled.
    public var open: () -> Void

    public init(isAvailable: @escaping () -> Bool, content: @escaping () -> AnyView, open: @escaping () -> Void) {
        self.isAvailable = isAvailable; self.content = content; self.open = open
    }
}

/// State shared by the islands on every display: modules, renderers, the open tab.
@MainActor
@Observable
public final class IslandShared {
    public var modules: [IslandModule] = []
    public var selectedModuleID = "home"
    /// Last module the user opened, so re-opening lands there (F30).
    public var lastModuleID: String?
    public var strip: IslandStrip?
    @ObservationIgnored public let renderers = RendererRegistry()
    // Appearance, from settings.
    public var motion = PNMotion()
    public var textScale: CGFloat = 1
    public var style: IslandStyle = .black
    /// Look › Accent colour: the Tinted style's glow. nil = follow macOS (Multicolour).
    public var accent: Color?
    /// Look › Fine-tune › Corner roundness, 0…1 (0.62 = the designed radii).
    public var roundness: CGFloat = 0.62
    /// Look › Size.
    public var dimensions = IslandSize.standard.preset!
    public var shadow = true
    public var attentionGlow = true
    public var showIdlePill = false
    public var reduceTransparency = false
    public var increaseContrast = false
    /// Keyboard Mode (F27) is on: the panel is key and controls show keycaps.
    public var keyboardMode = false
    @ObservationIgnored public var requestKeyboard: (@MainActor () -> Void)?
    /// The second activity's bubble was clicked (opens the island on that activity's module).
    @ObservationIgnored public var onBubbleTap: (@MainActor (Activity) -> Void)?
    /// The island opened on an activity's own module (hover or click on it): lets the module
    /// focus that item, e.g. the Agents tab shows the session in the wing.
    @ObservationIgnored public var onOpenActivity: (@MainActor (Activity) -> Void)?

    public init() {}

    /// The module an activity lives in (second-activity click, F30).
    public func moduleID(for category: ActivityCategory) -> String {
        let id = switch category {
        case .agents: "agents"
        case .commands: "commands"
        case .music: "media"
        case .batteryAndHUDs: "battery"
        case .calendar: "calendar"
        case .devices: "home"
        }
        return tabModules.contains { $0.id == id } ? id : "home"
    }

    /// Modules with a tile on Home right now.
    public var homeModules: [IslandModule] { modules.filter { $0.homeTile != nil && $0.showsOnHome() } }
    public var tabModules: [IslandModule] { modules.filter(\.showsInTabBar) }
    public var selectedModule: IslandModule? { tabModules.first { $0.id == selectedModuleID } ?? tabModules.first }

    /// +1 when the last tab change moved right, -1 left (module content slides that way).
    public private(set) var tabDirection: CGFloat = 1

    public func select(_ id: String) {
        guard tabModules.contains(where: { $0.id == id }) else { return }
        let tabs = tabModules.map(\.id)
        if let from = tabs.firstIndex(of: selectedModuleID), let to = tabs.firstIndex(of: id), from != to {
            tabDirection = to > from ? 1 : -1
        }
        selectedModuleID = id
        lastModuleID = id
    }

    /// F30: Agents if anything needs you, otherwise the last module used, otherwise Home.
    public func landingModule(store: NotchStateStore) -> String {
        if store.activities.values.contains(where: { $0.kind == .agentNeedsInput }), tabModules.contains(where: { $0.id == "agents" }) {
            return "agents"
        }
        return lastModuleID ?? "home"
    }

    public func selectAdjacent(_ step: Int) {
        let tabs = tabModules
        guard let i = tabs.firstIndex(where: { $0.id == selectedModuleID }), !tabs.isEmpty else { return }
        select(tabs[(i + step + tabs.count) % tabs.count].id)
    }
}

/// Per-display state.
@MainActor
@Observable
public final class IslandViewModel {
    public var layout: IslandLayout
    public var prePulse = false
    /// The expanded island shows only on the display the user opened it on.
    public var isActiveDisplay = true
    /// Hidden while another app is full screen on this display (setting).
    public var hiddenForFullScreen = false
    public let shared: IslandShared

    public init(layout: IslandLayout, shared: IslandShared) {
        self.layout = layout
        self.shared = shared
    }

    /// The layout with the open module's height applied.
    public var effectiveLayout: IslandLayout {
        layout.sized(shared.dimensions, moduleHeight: shared.selectedModule?.currentHeight ?? layout.expandedHeight)
    }

    public func presentation(_ store: NotchStateStore) -> IslandPresentation {
        isActiveDisplay ? store.presentation : store.basePresentation
    }

    /// The second ongoing activity, in its own bubble right of the compact island (Split Island).
    /// Banners and the open island tuck it away. It has no text, so Presenting mode keeps it.
    public func companion(_ store: NotchStateStore) -> Activity? {
        guard presentation(store) == .compact, !hiddenForFullScreen else { return nil }
        return store.resolution.companion
    }

    /// Reduce Motion: no size pre-pulse; a brightness change instead (F23).
    var sizePrePulse: Bool { prePulse && shared.motion.allowsScale }
}

/// Renders the island from `NotchStateStore` (FEATURES F1, F2, F30; LIVE_ACTIVITIES.md §2).
public struct IslandView: View {
    let store: NotchStateStore
    let model: IslandViewModel

    public init(store: NotchStateStore, model: IslandViewModel) {
        self.store = store
        self.model = model
    }

    private var shared: IslandShared { model.shared }
    private var presentation: IslandPresentation { model.presentation(store) }
    private var layout: IslandLayout { model.effectiveLayout }

    private var hidden: Bool {
        if model.hiddenForFullScreen { return true }
        return layout.kind == .pill && presentation == .idle && !shared.showIdlePill && store.resolution.dots.isEmpty
    }

    /// Edge glow when something needs you; breathes for critical states (LIVE_ACTIVITIES.md §4.3).
    private var glow: Color? {
        guard shared.attentionGlow, presentation != .expanded, let owner = store.resolution.peekOwner else { return nil }
        switch owner.kind {
        case .agentNeedsInput: return PN.Palette.needsInput
        case .batteryCritical: return PN.Palette.error
        default: return nil
        }
    }

    public var body: some View {
        let size = layout.shapeSize(for: presentation, prePulse: model.sizePrePulse)
        let shape = IslandShape(bottomRadius: layout.bottomRadius(for: presentation, roundness: shared.roundness), shoulderRadius: layout.shoulder)
        VStack(spacing: IslandLayout.tabBarGap) {
            ZStack(alignment: .top) {
                IslandSurface(shape: shape, expanded: presentation == .expanded, style: shared.style,
                              reduceTransparency: shared.reduceTransparency, accent: shared.accent ?? Color(nsColor: .controlAccentColor),
                              tintStrength: presentation == .expanded ? 1 : presentation == .peek || presentation == .strip ? 0.6 : 0)
                content
                    .padding(.horizontal, layout.shoulder)
                    .transition(.opacity)
                if model.prePulse && !shared.motion.allowsScale {
                    shape.fill(Color.white.opacity(0.06)) // Reduce Motion pre-pulse: brightness, not size
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            // Unequal wings: the notch stays behind the gap between them.
            .offset(x: layout.horizontalShift(for: presentation))
            // Always in the tree so it follows the shell as it grows and shrinks (an inserted view
            // would appear at the final size); only its colour fades in and out.
            .overlay {
                EdgeGlow(shape: shape, color: glow ?? .clear, breathe: store.resolution.peekOwner?.kind == .batteryCritical)
                    .opacity(glow == nil ? 0 : 1)
            }
            .overlay {
                if shared.increaseContrast && presentation != .idle {
                    shape.stroke(Color.white.opacity(0.35), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(shared.shadow && presentation == .expanded ? 0.45 : 0), radius: 18, y: 8)

            if presentation == .expanded {
                TabBar(shared: shared)
                    .transition(shared.motion.allowsScale
                                ? .modifier(active: Reveal(dy: -10, scale: 0.92, blur: 6, opacity: 0, anchor: .top), identity: Reveal(anchor: .top))
                                : .opacity)
            }
            Spacer(minLength: 0)
        }
        .opacity(hidden ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(alignment: .top) { bubble } // behind the island, so it splits off from it
        .padding(.top, layout.kind == .pill ? IslandLayout.pillTopInset : 0)
        .animation(presentation == .expanded || presentation == .strip ? shared.motion.expand : shared.motion.collapse, value: presentation)
        .animation(shared.motion.expand, value: shared.selectedModuleID)
        .animation(shared.motion.expand, value: shared.dimensions)
        .animation(shared.motion.expand, value: layout.expandedHeight)
        .animation(shared.motion.prePulse, value: model.prePulse)
        .animation(shared.motion.swap, value: store.resolution.peekOwner?.id)
        .animation(shared.motion.swap, value: companion?.id)
        .animation(shared.motion.pop, value: store.resolution.dots.map(\.activityID))
        .environment(\.pnMotion, shared.motion)
        .environment(\.pnTextScale, shared.textScale)
        .environment(\.pnKeyboardMode, shared.keyboardMode)
        .environment(\.pnRequestKeyboard, KeyboardRequest { [shared] in shared.requestKeyboard?() })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PulseNotch")
    }

    private var companion: Activity? { model.companion(store) }

    /// Split Island: the second activity's glyph on its own piece of island, beside the first.
    @ViewBuilder private var bubble: some View {
        let size = layout.bubbleSize
        let shape = RoundedRectangle(cornerRadius: IslandLayout.bubbleRadius, style: .continuous)
        ZStack {
            if let companion {
                ZStack {
                    shape.fill(PN.Palette.island)
                    if shared.increaseContrast { shape.stroke(Color.white.opacity(0.35), lineWidth: 1) }
                    shared.renderers.renderer(for: companion)
                        .bubbleView(companion, RenderContext(groupCount: 1, redacted: store.isPresenting) { _ in })
                        .id(companion.id)
                        .transition(shared.motion.glyphSwap)
                }
                .frame(width: size.width, height: size.height)
                .contentShape(shape)
                .onTapGesture { [shared] in shared.onBubbleTap?(companion) }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(store.isPresenting ? Redaction.title(for: companion)
                                    : [companion.content.title, companion.content.subtitle].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Opens it in the island")
                .transition(shared.motion.allowsScale
                            ? .modifier(active: Reveal(dx: -(size.width + IslandLayout.bubbleGap + layout.shoulder), scale: 0.6, opacity: 0), identity: Reveal())
                            : .opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .offset(x: layout.bubbleCenterX(prePulse: model.sizePrePulse), y: (layout.notchSize.height - size.height) / 2)
    }

    private var context: RenderContext {
        RenderContext(groupCount: store.resolution.peekGroupCount, redacted: store.isPresenting) { [store] action in
            if let owner = store.resolution.peekOwner { store.perform(action, on: owner) }
        }
    }

    @ViewBuilder private var content: some View {
        switch presentation {
        case .idle:
            IndicatorDots(resolution: store.resolution)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 4)
        case .compact:
            if let owner = store.resolution.peekOwner {
                Wings(activity: owner, renderer: shared.renderers.renderer(for: owner), context: context, layout: layout,
                      motion: shared.motion)
                    .transition(shared.motion.allowsScale
                                ? .modifier(active: WingsReveal(progress: 0), identity: WingsReveal(progress: 1))
                                : .opacity)
            }
        case .peek:
            if let owner = store.resolution.peekOwner {
                VStack(spacing: 0) {
                    Color.clear.frame(height: layout.notchBand)
                    shared.renderers.renderer(for: owner).banner(owner, context)
                        .padding(.horizontal, PN.Space.lg)
                        .frame(maxHeight: .infinity)
                }
                .id(owner.id)
                .transition(shared.motion.peekContent)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(store.isPresenting ? Redaction.title(for: owner) : owner.content.title)
            }
        case .strip:
            let scale = layout.stripScale
            let size = layout.shapeSize(for: .strip)
            VStack(spacing: 0) {
                Color.clear.frame(height: layout.notchBand)
                shared.strip?.content()
                    .frame(width: IslandLayout.stripDesignWidth - 40, height: 40)
                    .scaleEffect(scale)
                    .frame(width: size.width - 2 * layout.shoulder, height: layout.stripContentHeight)
            }
            .transition(shared.motion.peekContent)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Now playing and AI usage")
        case .expanded:
            // Laid out at full size and drawn smaller (or larger), so every size is the same design.
            let scale = layout.contentScale
            let width = layout.shapeSize(for: .expanded).width - 2 * layout.shoulder
            ExpandedContent(store: store, shared: shared, layout: layout.unscaledContent)
                .frame(width: width / scale, height: layout.expandedHeight / scale)
                .scaleEffect(scale, anchor: .top)
                .frame(width: width, height: layout.expandedHeight, alignment: .top)
                .transition(shared.motion.settle)
        }
    }
}

/// Glass or black surface (F30 v3 direction). Glass = black at the top merging into the notch,
/// fading to translucent graphite with a background blur. Reduce Transparency → solid black.
struct IslandSurface: View {
    let shape: IslandShape
    let expanded: Bool
    let style: IslandStyle
    let reduceTransparency: Bool
    var accent: Color = .accentColor
    /// How much of the Tinted glow shows: none while compact (it sits beside the camera), more when open.
    var tintStrength: CGFloat = 1

    var body: some View {
        ZStack {
            if expanded && style == .glass && !reduceTransparency {
                VisualEffectBlur().clipShape(shape)
                shape.fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.18),
                                                  .init(color: PN.Palette.graphite.opacity(0.30), location: 1)],
                                          startPoint: .top, endPoint: .bottom))
            } else {
                shape.fill(PN.Palette.island)
                if expanded && !reduceTransparency {
                    shape.fill(LinearGradient(colors: [.clear, PN.Palette.graphite.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                }
                // Tinted: black at the camera, a hint of the accent towards the bottom edge.
                if style == .tinted && tintStrength > 0 {
                    shape.fill(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.25),
                                                      .init(color: accent.opacity(0.34 * tintStrength), location: 1)],
                                              startPoint: .top, endPoint: .bottom))
                }
            }
        }
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .fullScreenUI
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct EdgeGlow: View {
    let shape: IslandShape
    let color: Color
    let breathe: Bool
    @State private var phase = false
    @Environment(\.pnMotion) private var motion

    var body: some View {
        shape.stroke(color.opacity(breathe && motion.allowsScale ? (phase ? 0.8 : 0.4) : 0.6), lineWidth: 1.5)
            .shadow(color: color.opacity(0.6), radius: 6)
            .allowsHitTesting(false)
            .onAppear {
                guard breathe && motion.allowsScale else { return }
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { phase = true } // attention.breathe
            }
    }
}

/// Idle ⇄ compact: both wings slide out from behind the camera together (and back in), driven
/// frame by frame through the environment so each side moves its own way.
struct WingsReveal: ViewModifier, @preconcurrency Animatable {
    var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View { content.environment(\.wingReveal, progress) }
}

extension EnvironmentValues {
    @Entry var wingReveal: CGFloat = 1
}

/// Left wing / notch gap / right wing.
struct Wings: View {
    let activity: Activity
    let renderer: ActivityRenderer
    let context: RenderContext
    let layout: IslandLayout
    let motion: PNMotion
    @Environment(\.wingReveal) private var reveal

    private func side(_ sign: CGFloat, width: CGFloat) -> Reveal {
        let hidden = 1 - reveal
        return Reveal(dx: sign * hidden * width * 0.7, scale: 0.7 + 0.3 * reveal, blur: 6 * hidden, opacity: Double(reveal))
    }

    var body: some View {
        // Each side slides out from behind the camera when a new activity takes the island, and
        // back in when it leaves.
        HStack(spacing: 0) {
            ZStack {
                renderer.leading(activity, context)
                    .id(activity.id)
                    .transition(motion.wing(towardCenter: layout.leadingWing * 0.7))
            }
            .frame(width: layout.leadingWing)
            .modifier(side(1, width: layout.leadingWing))
            Spacer(minLength: layout.notchSize.width)
            ZStack {
                renderer.trailing(activity, context)
                    .id(activity.id)
                    .transition(motion.wing(towardCenter: -layout.trailingWing * 0.7))
            }
            .frame(width: layout.trailingWing)
            .modifier(side(-1, width: layout.trailingWing))
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(context.redacted ? Redaction.title(for: activity)
                            : [activity.content.title, activity.content.subtitle, activity.content.trailing].compactMap { $0 }.joined(separator: ", "))
    }
}

struct IndicatorDots: View {
    let resolution: ArbiterResolution

    var body: some View {
        HStack(spacing: 4) {
            ForEach(resolution.dots, id: \.activityID) { dot in
                Circle().fill(dot.status.tint == .white ? PN.Palette.textSecondary : dot.status.tint).frame(width: 5, height: 5)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
            if resolution.overflow > 0 {
                Text("+\(resolution.overflow)").font(.system(size: 8, weight: .bold)).foregroundStyle(PN.Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(resolution.dots.isEmpty ? "" : "\(resolution.dots.count + resolution.overflow) waiting")
    }
}

/// The open module below a header that uses the wings beside the camera (F1, F30).
struct ExpandedContent: View {
    let store: NotchStateStore
    let shared: IslandShared
    let layout: IslandLayout
    @Environment(\.pnTextScale) private var scale

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if shared.selectedModule?.drawsOwnHeader != true {
                    Text(shared.selectedModule?.title ?? "")
                        .font(PN.Font.moduleTitle(scale)).foregroundStyle(PN.Palette.textPrimary)
                    Spacer(minLength: layout.notchSize.width + PN.Space.lg)
                    Text(summary).font(PN.Font.caption(scale)).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: max(layout.notchBand, 30))
            .padding(.horizontal, PN.Space.xl)
            if let module = shared.selectedModule {
                module.content()
                    .padding(.horizontal, module.drawsOwnHeader ? PN.Space.xl : PN.Space.lg)
                    .padding(.bottom, PN.Space.lg)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .id(module.id)
                    .transition(shared.motion.moduleContent(direction: shared.tabDirection))
            }
        }
    }

    /// "1 needs you · 2 running" (F28 Home summary), from the live activities.
    private var summary: String {
        // Agents and commands only (F28); music, battery and devices aren't "running" work.
        let all = store.resolution.expanded.filter { $0.category == .agents || $0.category == .commands }
        let needs = all.filter { $0.kind == .agentNeedsInput }.count
        // The agents' running wing carries the session count; its Split Island twin isn't counted twice.
        let running = all.filter { $0.content.status == .running && $0.content.meta["secondary"] != "1" }
            .reduce(0) { $0 + (Int($1.content.meta["count"] ?? "") ?? 1) }
        var parts: [String] = []
        if needs > 0 { parts.append("\(needs) need\(needs == 1 ? "s" : "") you") }
        if running > 0 { parts.append("\(running) running") }
        return parts.joined(separator: " · ")
    }
}

/// Floating tab bar 12 pt below the island (F30). The active tab shows its label in a glass capsule.
struct TabBar: View {
    let shared: IslandShared
    @Environment(\.pnTextScale) private var scale
    @Environment(\.pnMotion) private var motion
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(shared.tabModules) { module in
                let selected = module.id == shared.selectedModuleID
                Button { shared.select(module.id) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: module.symbol).font(.system(size: 13 * scale, weight: .semibold))
                        if selected {
                            // Folds out of the icon (and back in), so neighbours never overlap it.
                            Text(module.title).font(PN.Font.bodyEmphasis(scale)).lineLimit(1).fixedSize()
                                .transition(motion.allowsScale
                                            ? .asymmetric(insertion: .modifier(active: Reveal(dx: -8, scale: 0.6, blur: 4, opacity: 0, anchor: .leading), identity: Reveal(anchor: .leading))
                                                            .animation(motion.expand.delay(0.05)),
                                                          removal: .opacity.animation(.easeOut(duration: 0.08)))
                                            : .opacity)
                        }
                    }
                    .foregroundStyle(selected ? PN.Palette.textPrimary : PN.Palette.textSecondary)
                    .padding(.horizontal, selected ? 12 : 10)
                    .frame(height: 28)
                    .clipShape(Capsule()) // before the badge overlay, which sits outside the capsule
                    .background {
                        if selected {
                            Capsule().fill(PN.Palette.glassStrong).matchedGeometryEffect(id: "tab", in: ns)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        let n = module.badge()
                        if n > 0 && !selected {
                            Text("\(n)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 4).frame(minWidth: 14, minHeight: 14)
                                .background(Capsule().fill(PN.Palette.running)).offset(x: 4, y: -3)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(module.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(height: IslandLayout.tabBarHeight)
        .background(Capsule().fill(Color.black.opacity(0.85)))
        .overlay(Capsule().strokeBorder(PN.Palette.hairline))
        .animation(motion.expand, value: shared.selectedModuleID)
    }
}

/// Home: one glass tile per module; the urgent one outlined in amber (F30).
public struct HomeView: View {
    let store: NotchStateStore
    let shared: IslandShared

    public init(store: NotchStateStore, shared: IslandShared) {
        self.store = store
        self.shared = shared
    }

    public var body: some View {
        let tiles = shared.homeModules
        if tiles.isEmpty {
            ModuleEmptyState(symbol: "house", title: "All quiet", message: "Activities from your agents, music and devices show up here.")
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PN.Space.sm), count: tiles.count == 4 ? 2 : min(3, tiles.count)),
                      spacing: PN.Space.sm) {
                ForEach(tiles) { m in
                    Button { if let tap = m.onTileTap { tap() } else { shared.select(m.id) } } label: { m.homeTile!().frame(height: 96) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}
