import SwiftUI
import AppKit
import PNDesign

/// Layered device art from the Figma *Device Art* board (case lid, case body, earbud, headphones),
/// shipped as vector assets so every part can move on its own (LIVE_ACTIVITIES.md §4.1, §8).
enum DeviceAsset {
    static func image(_ name: String) -> Image {
        if let img = NSImage(named: name) { return Image(nsImage: img).resizable() }
        return Image(systemName: "questionmark.square.dashed").resizable()
    }
}

/// The AirPods case rig. Geometry follows the Figma *Case Open* component (140 × 140 units):
/// lid 140 × 52 at the top, body 140 × 80 at y 60, buds 32 × 64 lifting out of the body.
public struct AirPodsCaseRig: View {
    public enum Pose: Equatable, Sendable {
        /// Above the notch, invisible (start of the drop).
        case hidden
        /// Case on screen, lid closed.
        case closed
        /// Lid open, buds seated.
        case open
        /// Lid open, buds lifted and tilted, gently floating (the hero pose).
        case lifted
    }

    let pose: Pose
    let size: CGFloat
    /// Which bud is low (shakes and tilts more), if any (L06).
    let lowBud: LowBud?
    /// LED colour after settling: amber while the case charges, else green.
    let ledCharging: Bool
    let ledPulse: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public enum LowBud: Sendable { case left, right }

    public init(pose: Pose, size: CGFloat = 72, lowBud: LowBud? = nil, ledCharging: Bool = false, ledPulse: Bool = false) {
        self.pose = pose
        self.size = size
        self.lowBud = lowBud
        self.ledCharging = ledCharging
        self.ledPulse = ledPulse
    }

    public var body: some View {
        let u = size / 140   // one Figma unit
        let lidOpen = pose == .open || pose == .lifted
        let lifted = pose == .lifted
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !lifted || reduceMotion)) { tl in
            let float = lifted && !reduceMotion ? sin(tl.date.timeIntervalSinceReferenceDate * 2 * .pi / 2.4) * 2 * u : 0
            ZStack(alignment: .top) {
                // Back to front (Figma *Case Open*): lid's inner face, buds, then the body hiding the stems.
                DeviceAsset.image("device-case-lid")
                    .frame(width: 140 * u, height: 52 * u)
                    // Closed: the lid overlaps the body by 24 units (Figma *Case Closed*, 108 tall).
                    .scaleEffect(x: 1, y: lidOpen ? 1 : 0.92, anchor: .bottom)
                    .offset(y: lidOpen ? 0 : 32 * u)
                    .zIndex(lidOpen ? 0 : 3)
                bud(mirrored: true, u: u, lifted: lifted, float: float, low: lowBud == .left, delay: 0)
                    .offset(x: -18 * u).zIndex(1)
                bud(mirrored: false, u: u, lifted: lifted, float: float, low: lowBud == .right, delay: 0.06)
                    .offset(x: 18 * u).zIndex(1)
                DeviceAsset.image("device-case-body")
                    .frame(width: 140 * u, height: 80 * u)
                    .overlay(alignment: .topLeading) { led(u) }
                    .offset(y: 60 * u).zIndex(2)
            }
            .frame(width: 140 * u, height: 140 * u, alignment: .top)
        }
        .scaleEffect(pose == .hidden ? 0.6 : 1)
        .offset(y: pose == .hidden ? -36 : 0)
        .opacity(pose == .hidden ? 0 : 1)
        .accessibilityHidden(true)
    }

    private func bud(mirrored: Bool, u: CGFloat, lifted: Bool, float: Double, low: Bool, delay: Double) -> some View {
        let tilt: Double = (mirrored ? 12 : -12) * (lifted ? 1 : 0) + (low && lifted ? (mirrored ? 6 : -6) : 0)
        return DeviceAsset.image("device-earbud")
            .frame(width: 32 * u, height: 64 * u)
            .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            .rotationEffect(.degrees(tilt), anchor: .bottom)
            .modifier(Shake(active: low && lifted && !reduceMotion))
            .offset(y: (lifted ? 22 * u + float : 72 * u))  // heads just above the body; hidden when seated
            .animation(.spring(response: 0.45, dampingFraction: 0.6).delay(delay), value: lifted)
    }

    @ViewBuilder private func led(_ u: CGFloat) -> some View {
        let tint: Color = ledCharging ? PN.Palette.needsInput : PN.Palette.done
        ZStack {
            Circle().fill(tint.opacity(ledPulse ? 0.35 : 0.22)).frame(width: 13 * u, height: 13 * u)
                .scaleEffect(ledPulse ? 1.8 : 1).opacity(ledPulse ? 0 : 1)
                .animation(ledPulse ? .easeOut(duration: 0.9) : nil, value: ledPulse)
            Circle().fill(tint).frame(width: 5.2 * u, height: 5.2 * u)
        }
        .position(x: 70 * u, y: 38 * u)
    }
}

/// `attention.shake`: rotate ±4°, 3 cycles over 0.36 s (L06).
struct Shake: ViewModifier {
    let active: Bool
    @State private var phase: Double = 0
    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(active ? sin(phase * .pi * 2 * 3) * 4 : 0), anchor: .bottom)
            .onAppear { if active { withAnimation(.linear(duration: 0.36)) { phase = 1 } } }
            .onChange(of: active) { _, on in
                phase = 0
                if on { withAnimation(.linear(duration: 0.36)) { phase = 1 } }
            }
    }
}

/// Over-ear headphones: settle on with a small squash, as if placed on a desk (§4.2).
public struct HeadphonesArt: View {
    let size: CGFloat
    let settled: Bool
    public init(size: CGFloat = 72, settled: Bool) {
        self.size = size
        self.settled = settled
    }
    public var body: some View {
        DeviceAsset.image("device-headphones")
            .aspectRatio(120 / 124, contentMode: .fit)
            .frame(width: size, height: size)
            .scaleEffect(x: 1, y: settled ? 1 : 0.92, anchor: .bottom)
            .offset(y: settled ? 0 : -24)
            .opacity(settled ? 1 : 0)
            .accessibilityHidden(true)
    }
}

/// 32 pt battery ring with the % inside (L01). Green above 20 %, amber ≤ 20, red ≤ 10.
public struct BatteryRing: View {
    let value: Int?
    let label: String?
    let size: CGFloat
    let charging: Bool
    let animateFill: Bool
    @State private var shown: Double = 0

    public init(_ value: Int?, label: String? = nil, size: CGFloat = 32, charging: Bool = false, animateFill: Bool = true) {
        self.value = value
        self.label = label
        self.size = size
        self.charging = charging
        self.animateFill = animateFill
    }

    public static func tint(_ v: Int) -> Color { v <= 10 ? PN.Palette.error : (v <= 20 ? PN.Palette.needsInput : PN.Palette.done) }

    public var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: size * 0.1)
                if let v = value {
                    Circle().trim(from: 0, to: shown)
                        .stroke(Self.tint(v), style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int((shown * 100).rounded()))")
                        .font(.system(size: size * 0.31, weight: .semibold).monospacedDigit())
                        .foregroundStyle(PN.Palette.textPrimary)
                        .contentTransition(.numericText())
                    if charging {
                        Image(systemName: "bolt.fill").font(.system(size: size * 0.22, weight: .bold))
                            .foregroundStyle(PN.Palette.done)
                            .offset(y: -size * 0.62)
                    }
                } else {
                    Text("–").font(.system(size: size * 0.31, weight: .semibold)).foregroundStyle(PN.Palette.textTertiary)
                }
            }
            .frame(width: size, height: size)
            if let label {
                Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(PN.Palette.textTertiary)
            }
        }
        .onAppear { fill() }
        .onChange(of: value) { _, _ in fill() }
        .accessibilityElement()
        .accessibilityLabel(label ?? "Battery")
        .accessibilityValue(value.map { "\($0) percent" } ?? "unknown")
    }

    private func fill() {
        let target = Double(value ?? 0) / 100
        if animateFill { withAnimation(.easeOut(duration: 0.6)) { shown = target } } else { shown = target }
    }
}

/// Glass tile with a large glyph for keyboards, mice, trackpads, controllers and speakers (§4.2).
public struct GenericDeviceTile: View {
    let symbol: String
    let size: CGFloat
    public init(symbol: String, size: CGFloat = 48) {
        self.symbol = symbol
        self.size = size
    }
    public var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(PN.Palette.glassStrong)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(PN.Palette.textPrimary))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Drives the L01 timeline (§4.1): drop 0.12 s → lid 0.45 s → buds 0.60 s → text 0.70 s →
/// rings 0.80 s → LED 1.60 s. Reduce Motion: everything appears at once with a 200 ms fade.
@MainActor
@Observable
public final class ConnectTimeline {
    public var pose: AirPodsCaseRig.Pose = .hidden
    public var textShown = false
    public var ringsShown = false
    public var ledPulse = false
    private var task: Task<Void, Never>?

    public init() {}

    public func run(reduceMotion: Bool) {
        task?.cancel()
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.2)) { pose = .lifted; textShown = true; ringsShown = true }
            return
        }
        pose = .hidden; textShown = false; ringsShown = false; ledPulse = false
        task = Task { @MainActor [weak self] in
            @MainActor func at(_ t: Double, _ body: @escaping @MainActor () -> Void) async {
                try? await Task.sleep(for: .milliseconds(Int(t * 1000)))
                guard !Task.isCancelled else { return }
                body()
            }
            await at(0.12) { withAnimation(.spring(response: 0.5, dampingFraction: 0.68)) { self?.pose = .closed } }
            await at(0.33) { withAnimation(.easeOut(duration: 0.28)) { self?.pose = .open } }
            await at(0.15) { self?.pose = .lifted }
            await at(0.10) { withAnimation(.easeOut(duration: 0.22)) { self?.textShown = true } }
            await at(0.10) { self?.ringsShown = true }
            await at(0.80) { self?.ledPulse = true }
        }
    }

    /// Collapse: buds drop back and the lid closes (reverse, 0.3 s).
    public func close() {
        task?.cancel()
        withAnimation(.easeIn(duration: 0.3)) { pose = .closed; ledPulse = false }
    }
}
