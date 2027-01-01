import SwiftUI
import AppKit
import PNCore
import PNDesign

// Live previews (Figma › Settings v2 › IslandPreview): the island with its flared top corners
// on a lilac desktop strip, drawn from the same settings the real island uses.

/// The island outline: full width at the top edge, concave "shoulders" flaring into the
/// screen edge, round bottom corners.
struct IslandShape: Shape {
    var shoulder: CGFloat = 8
    var radius: CGFloat = 18

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulder, radius) }
        set { shoulder = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let s = min(shoulder, rect.width / 4), w = rect.width, h = rect.height
        let r = min(radius, (w - 2 * s) / 2, h - s)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addQuadCurve(to: CGPoint(x: w - s, y: s), control: CGPoint(x: w - s, y: 0))
        p.addLine(to: CGPoint(x: w - s, y: h - r))
        p.addArc(center: CGPoint(x: w - s - r, y: h - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: s + r, y: h))
        p.addArc(center: CGPoint(x: s + r, y: h - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: s, y: s))
        p.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: s, y: 0))
        p.closeSubpath()
        return p
    }
}

extension IslandStyle {
    var title: String { switch self { case .black: "Black"; case .glass: "Glass"; case .tinted: "Tinted" } }
    var blurb: String {
        switch self {
        case .black: "Blends into the notch"
        case .glass: "Soft and see-through"
        case .tinted: "A hint of your accent"
        }
    }
}

extension IslandSize {
    var title: String {
        switch self {
        case .minimal: "Minimal"
        case .compact: "Compact"
        case .standard: "Standard"
        case .large: "Large"
        case .custom: "Custom"
        }
    }
    var blurb: String {
        switch self {
        case .minimal: "Small and tidy"
        case .compact: "A little smaller"
        case .standard: "As designed"
        case .large: "Easier to read"
        case .custom: "Your own size"
        }
    }
}

extension MotionStyle {
    var title: String { switch self { case .lively: "Lively"; case .calm: "Calm"; case .minimal: "Minimal" } }
    var blurb: String {
        switch self {
        case .lively: "Springy and playful"
        case .calm: "Slow, gentle fades"
        case .minimal: "Almost no motion"
        }
    }
    /// The spring the preview plays when this style is picked.
    var previewAnimation: Animation {
        switch self {
        case .lively: .spring(response: 0.42, dampingFraction: 0.55)
        case .calm: .easeInOut(duration: 0.55)
        case .minimal: .linear(duration: 0.12)
        }
    }
}

/// Fill for an island body in a given style.
struct IslandFill: View {
    let style: IslandStyle
    var accent: Color = NC.brand
    var shape: IslandShape

    var body: some View {
        switch style {
        case .black:
            shape.fill(.black)
        case .glass:
            shape.fill(LinearGradient(colors: [.black, Color(white: 0.16).opacity(0.92)], startPoint: .top, endPoint: .bottom))
                .overlay(shape.stroke(.white.opacity(0.14), lineWidth: 0.5))
        case .tinted:
            shape.fill(LinearGradient(colors: [.black, accent.opacity(0.42)], startPoint: .top, endPoint: .bottom))
        }
    }
}

/// Demo cover art (a gradient, never a real album cover).
struct DemoArt: View {
    var size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xFF6B8A), Color(hex: 0xFFB24D), Color(hex: 0xB46CFF)],
                                 startPoint: .topTrailing, endPoint: .bottomLeading))
            .frame(width: size, height: size)
    }
}

struct Bars: View {
    var height: CGFloat
    var count = 5
    var animated = false
    @State private var phase = false
    var body: some View {
        HStack(spacing: height * 0.12) {
            ForEach(0..<count, id: \.self) { i in
                let base: [CGFloat] = [0.45, 0.9, 0.6, 1.0, 0.7, 0.5]
                Capsule().fill(.white.opacity(0.9))
                    .frame(width: max(2, height * 0.12), height: height * (animated && phase ? base[(i + 2) % 6] : base[i % 6]))
            }
        }
        .frame(height: height)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { phase = true }
        }
    }
}

/// The big live preview at the top of Home and Look.
struct LiveIslandPreview: View {
    @Environment(SettingsStore.self) private var store
    @Environment(\.settingsAccent) private var accent
    var height: CGFloat = 128
    /// Bumped when the motion style changes, so the island "pops" with that style.
    @State private var pop = false

    var body: some View {
        let style = store[Settings.islandStyle]
        let size = store[Settings.islandSize]
        let roundness = store[Settings.cornerRoundness]
        let scale = store[Settings.textScale]
        let dimensions = store.islandDimensions
        let width = dimensions.width * 420 / 632
        let zoom = dimensions.contentScale
        let bodyHeight = 72 * dimensions.height
        let shape = IslandShape(shoulder: 10, radius: (10 + 20 * roundness) * min(1, zoom))
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NC.desktop)
            HStack(spacing: 12) {
                DemoArt(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Night Drive").font(.system(size: 14 * scale, weight: .semibold)).foregroundStyle(.white)
                    Text("Neon Harbor").font(.system(size: 12 * scale)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 8)
                Bars(height: 20, animated: true)
                Rectangle().fill(.white.opacity(0.14)).frame(width: 1, height: 26)
                LogoTile(asset: "logo-claude-code", size: 28)
                Circle().fill(PN.Palette.running).frame(width: 7, height: 7)
            }
            .padding(.horizontal, 24)
            .frame(width: width / zoom).scaleEffect(zoom)
            .frame(width: pop ? width + 14 : width, height: bodyHeight)
            .background(IslandFill(style: style, accent: accent, shape: shape)
                .shadow(color: .black.opacity(store[Settings.islandShadow] ? 0.45 : 0), radius: 14, y: 6))
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: dimensions)
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: roundness)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: store[Settings.motionStyle]) { _, m in
            withAnimation(m.previewAnimation) { pop = true }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(260))
                withAnimation(m.previewAnimation) { pop = false }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Preview of the island: \(style.title), \(size.rawValue)")
    }
}

/// Size cards: the open island on a little screen, all four to the same scale.
struct SizeThumb: View {
    let dimensions: IslandDimensions

    var body: some View {
        let width = dimensions.width * 0.15, height = 50 * dimensions.height * dimensions.height
        ZStack(alignment: .top) {
            NC.desktop
            IslandShape(shoulder: 4, radius: 9).fill(.black)
                .frame(width: width, height: height)
                .overlay {
                    HStack(spacing: 5) {
                        DemoArt(size: height * 0.42)
                        VStack(alignment: .leading, spacing: 3) {
                            Capsule().fill(.white.opacity(0.85)).frame(width: width * 0.34, height: 3)
                            Capsule().fill(.white.opacity(0.35)).frame(width: width * 0.22, height: 3)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, width * 0.14)
                }
        }
    }
}

/// Small island thumbnails for the choice cards.
struct IslandThumb: View {
    var style: IslandStyle = .black
    var motion: MotionStyle? = nil
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        let shape = IslandShape(shoulder: 5, radius: 9)
        ZStack(alignment: .top) {
            NC.desktop
            ZStack(alignment: .top) {
                if motion == .lively {
                    IslandShape(shoulder: 5, radius: 9).fill(.black.opacity(0.35)).frame(width: 104, height: 28).offset(y: 4)
                }
                if motion == .calm {
                    IslandShape(shoulder: 5, radius: 10).stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(width: 106, height: 30)
                }
                HStack(spacing: 6) {
                    DemoArt(size: 12)
                    Spacer()
                    Bars(height: 8, count: 4)
                }
                .padding(.horizontal, 13).frame(width: 92, height: 24)
                .background(IslandFill(style: style, accent: accent, shape: shape))
            }
        }
    }
}

/// Controls › "Hover here to try": a tiny island that opens after the hover delay and closes
/// after the close delay, exactly like the real one.
struct HoverTryTarget: View {
    let hoverDelay: Int
    let closeDelay: Int
    let hoverEnabled: Bool
    @State private var open = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NC.desktop)
            IslandShape(shoulder: 6, radius: open ? 16 : 10)
                .fill(.black)
                .frame(width: open ? 150 : 86, height: open ? 52 : 22)
                .overlay {
                    if open {
                        HStack(spacing: 6) { DemoArt(size: 18); Bars(height: 10, count: 4, animated: true) }.transition(.opacity)
                    }
                }
            Text(open ? "Opened" : hoverEnabled ? "Hover here to try" : "Click to try")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10)
        }
        .frame(width: 190, height: 84)
        .contentShape(Rectangle())
        .onHover { inside in
            task?.cancel()
            guard hoverEnabled || !inside else { return }
            let delay = inside ? hoverDelay : closeDelay
            task = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { open = inside }
            }
        }
        .onTapGesture { withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { open.toggle() } }
        .accessibilityLabel("Try the hover delay")
    }
}
