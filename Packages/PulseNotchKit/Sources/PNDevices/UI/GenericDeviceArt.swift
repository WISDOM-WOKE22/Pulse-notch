import SwiftUI
import PNDesign

/// Brand-neutral art for non-Apple devices (Figma *Generic Device Art · non-Apple*, scenes L23–L27).
/// Every piece is a separate vector so it can move on its own; each device has one signature motion
/// that plays once on connect, then settles. Reduce Motion shows the settled frame.
///
/// `active` = the connect timeline reached its hero pose (`.lifted`); `visible` = past `.hidden`.

// MARK: Third-party earbuds — pebble case, lid lifts, round buds pop up and spin into place

public struct GenericCaseRig: View {
    /// Pebble = round "bean" buds in round cradles; stem = upright stem buds in narrow slots.
    public enum Style: Sendable { case pebble, stem }
    var style: Style = .pebble
    let pose: AirPodsCaseRig.Pose
    let size: CGFloat
    var lowBud: AirPodsCaseRig.LowBud? = nil
    var ledCharging = false
    var ledPulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(style: Style = .pebble, pose: AirPodsCaseRig.Pose, size: CGFloat = 72, lowBud: AirPodsCaseRig.LowBud? = nil,
                ledCharging: Bool = false, ledPulse: Bool = false) {
        self.style = style
        self.pose = pose
        self.size = size
        self.lowBud = lowBud
        self.ledCharging = ledCharging
        self.ledPulse = ledPulse
    }

    public var body: some View {
        let u = size / 140
        let open = pose == .open || pose == .lifted
        let lifted = pose == .lifted
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !lifted || reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let float = lifted && !reduceMotion ? sin(t * 2 * .pi / 2.6) * 2.2 * u : 0
            ZStack(alignment: .top) {
                // Lid: tips back (squash from its hinge) when open; sits over the cradles when closed.
                DeviceAsset.image("device-gen-case-lid")
                    .frame(width: 140 * u, height: 56 * u)
                    .scaleEffect(x: 1, y: open ? 0.86 : 1, anchor: .bottom)
                    .offset(y: open ? -2 * u : 12 * u)
                    .zIndex(open ? 0 : 3)
                bud(left: true, u: u, lifted: lifted, float: float, low: lowBud == .left, delay: 0)
                bud(left: false, u: u, lifted: lifted, float: -float, low: lowBud == .right, delay: 0.07)
                DeviceAsset.image(style == .stem ? "device-gen-pill-body" : "device-gen-case-body")
                    .frame(width: 140 * u, height: 72 * u)
                    .overlay(alignment: .top) { led(u).offset(y: 38 * u) }
                    .offset(y: 56 * u)
                    .zIndex(2)
            }
            .frame(width: 140 * u, height: 140 * u, alignment: .top)
            .offset(y: 6 * u)
        }
        .scaleEffect(pose == .hidden ? 0.55 : 1)
        .offset(y: pose == .hidden ? -30 : 0)
        .opacity(pose == .hidden ? 0 : 1)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func bud(left: Bool, u: CGFloat, lifted: Bool, float: Double, low: Bool, delay: Double) -> some View {
        let cx: CGFloat = left ? 48 : 92
        switch style {
        case .pebble:
            // Seated: mostly hidden in the cradle. Lifted: pops up, tilts outward, a little spin.
            let tilt: Double = lifted ? (left ? -18 : 18) + (low ? (left ? -6 : 6) : 0) : 0
            DeviceAsset.image("device-gen-bud")
                .frame(width: 40 * u, height: 40 * u)
                .scaleEffect(x: left ? -1 : 1, y: 1)
                .rotationEffect(.degrees(tilt + (lifted ? 0 : (left ? 40 : -40))))
                .modifier(Shake(active: low && lifted && !reduceMotion))
                .offset(x: (cx - 70) * u, y: (lifted ? 14 * u + float : 46 * u))
                .zIndex(1)
                .animation(.spring(response: 0.5, dampingFraction: 0.58).delay(delay), value: lifted)
        case .stem:
            // Upright stem buds rise out of their slots, lean apart and settle.
            let tilt: Double = lifted ? (left ? -10 : 10) + (low ? (left ? -6 : 6) : 0) : 0
            DeviceAsset.image("device-gen-stem-bud")
                .frame(width: 30 * u, height: 50 * u)
                .scaleEffect(x: left ? -1 : 1, y: 1)
                .rotationEffect(.degrees(tilt), anchor: .bottom)
                .modifier(Shake(active: low && lifted && !reduceMotion))
                .offset(x: (cx - 70) * u, y: (lifted ? 4 * u + float : 40 * u))
                .zIndex(1)
                .animation(.spring(response: 0.5, dampingFraction: 0.62).delay(delay), value: lifted)
        }
    }

    @ViewBuilder private func led(_ u: CGFloat) -> some View {
        let tint: Color = ledCharging ? PN.Palette.needsInput : PN.Palette.done
        ZStack {
            Capsule().fill(tint.opacity(0.25)).frame(width: 18 * u, height: 7 * u)
                .scaleEffect(ledPulse ? 1.9 : 1).opacity(ledPulse ? 0 : 1)
                .animation(ledPulse && !reduceMotion ? .easeOut(duration: 1.2).repeatCount(2, autoreverses: false) : .default, value: ledPulse)
            Capsule().fill(tint).frame(width: 10 * u, height: 3.5 * u)
                .shadow(color: tint.opacity(0.8), radius: 3 * u)
        }
    }
}

// MARK: Round puck case with a sliding lid (oraimo Space family, FreePods 4)

/// Round case seen from the front, slightly above. The lid slides back, the stem buds pop out of
/// their crescent tray and lean apart; a light ring around the lid edge sweeps through colours
/// (these cases have an RGB light) and breathes green/amber for charging. Shapes only, no logo.
public struct RoundSlideCaseRig: View {
    let pose: AirPodsCaseRig.Pose
    let size: CGFloat
    var lowBud: AirPodsCaseRig.LowBud? = nil
    var ledCharging = false
    var ledPulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(pose: AirPodsCaseRig.Pose, size: CGFloat = 72, lowBud: AirPodsCaseRig.LowBud? = nil,
                ledCharging: Bool = false, ledPulse: Bool = false) {
        self.pose = pose
        self.size = size
        self.lowBud = lowBud
        self.ledCharging = ledCharging
        self.ledPulse = ledPulse
    }

    public var body: some View {
        let u = size / 140
        let open = pose == .open || pose == .lifted
        let lifted = pose == .lifted
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !open || reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let float = lifted && !reduceMotion ? sin(t * 2 * .pi / 2.6) * 2 * u : 0
            let hue = reduceMotion ? 0.0 : (t / 4).truncatingRemainder(dividingBy: 1) * 360
            ZStack(alignment: .top) {
                // Lid: slides back (up and a little smaller) when open; covers the tray when closed.
                lid(u, hue: hue, open: open)
                    .offset(y: open ? -30 * u : 0)
                    .scaleEffect(open ? 0.9 : 1, anchor: .bottom)
                    .zIndex(open ? 0 : 3)
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: open)
                DeviceAsset.image("device-gen-round-base")
                    .frame(width: 140 * u, height: 104 * u)
                    .zIndex(1)
                bud(left: true, u: u, lifted: lifted, float: float, low: lowBud == .left, delay: 0.05)
                bud(left: false, u: u, lifted: lifted, float: -float, low: lowBud == .right, delay: 0.12)
            }
            .frame(width: 140 * u, height: 140 * u, alignment: .top)
            .offset(y: 24 * u)
        }
        .scaleEffect(pose == .hidden ? 0.55 : 1)
        .offset(y: pose == .hidden ? -30 : 0)
        .opacity(pose == .hidden ? 0 : 1)
        .accessibilityHidden(true)
    }

    private func lid(_ u: CGFloat, hue: Double, open: Bool) -> some View {
        let status: Color? = ledPulse ? (ledCharging ? PN.Palette.needsInput : PN.Palette.done) : nil
        return DeviceAsset.image("device-gen-round-lid")
            .frame(width: 140 * u, height: 72 * u)
            .overlay(alignment: .top) {
                // Light ring along the front of the lid's lower edge.
                Ellipse()
                    .trim(from: 0, to: 0.5)
                    .stroke(status.map { AnyShapeStyle($0) } ?? AnyShapeStyle(
                        AngularGradient(colors: [.pink, .orange, .yellow, .green, .cyan, .blue, .purple, .pink],
                                        center: .center, angle: .degrees(hue))),
                            style: StrokeStyle(lineWidth: 2.2 * u, lineCap: .round))
                    .frame(width: 128 * u, height: 60 * u)
                    .offset(y: 10 * u)
                    .shadow(color: (status ?? .white).opacity(0.6), radius: 4 * u)
                    .opacity(open || status != nil ? 1 : 0.55)
            }
    }

    private func bud(left: Bool, u: CGFloat, lifted: Bool, float: Double, low: Bool, delay: Double) -> some View {
        let cx: CGFloat = left ? 44 : 96
        let tilt: Double = lifted ? (left ? -22 : 22) + (low ? (left ? -6 : 6) : 0) : (left ? -60 : 60)
        return DeviceAsset.image("device-gen-stem-bud")
            .frame(width: 28 * u, height: 46 * u)
            .scaleEffect(x: left ? -1 : 1, y: 1)
            .rotationEffect(.degrees(tilt))
            .modifier(Shake(active: low && lifted && !reduceMotion))
            .offset(x: (cx - 70) * u, y: lifted ? -8 * u + float : 22 * u)
            .opacity(lifted || pose == .open ? 1 : 0)
            .zIndex(2)
            .animation(.spring(response: 0.5, dampingFraction: 0.6).delay(delay), value: lifted)
    }
}

// MARK: Third-party headphones — drop in, band flexes, cups thump, sound arcs

public struct GenericHeadphonesArt: View {
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 72, visible: Bool, active: Bool) {
        self.size = size
        self.visible = visible
        self.active = active
    }

    public var body: some View {
        ZStack {
            SoundArcs(active: active && !reduceMotion, color: PN.Palette.running, size: size)
            DeviceAsset.image("device-gen-headphones")
                .frame(width: size, height: size)
                .scaleEffect(x: active ? 1 : 1.06, y: active ? 1 : 0.94, anchor: .bottom)   // squash on landing
                .animation(.spring(response: 0.35, dampingFraction: 0.45), value: active)
        }
        .offset(y: visible ? 0 : -26)
        .opacity(visible ? 1 : 0)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: visible)
        .accessibilityHidden(true)
    }
}

// MARK: Speaker — slides up, the driver thumps three times, rings radiate

public struct SpeakerArt: View {
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @State private var beat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 72, visible: Bool, active: Bool) {
        self.size = size
        self.visible = visible
        self.active = active
    }

    public var body: some View {
        let u = size / 140
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle().stroke(PN.Palette.running.opacity(0.7), lineWidth: 2 * u)
                    .frame(width: 56 * u, height: 56 * u)
                    .scaleEffect(beat > i ? 2.2 : 0.9)
                    .opacity(beat > i ? 0 : (active ? 0.8 : 0))
                    .animation(.easeOut(duration: 0.9), value: beat)
                    .offset(y: 0)
            }
            DeviceAsset.image("device-gen-speaker").frame(width: 96 * u, height: 140 * u)
            DeviceAsset.image("device-gen-speaker-cone")
                .frame(width: 52 * u, height: 52 * u)
                .scaleEffect(beat % 2 == 1 ? 1.12 : 1)
                .animation(.spring(response: 0.18, dampingFraction: 0.4), value: beat)
                .offset(y: 0)
        }
        .frame(width: size, height: size)
        .offset(y: visible ? 0 : 24)
        .opacity(visible ? 1 : 0)
        .animation(.spring(response: 0.5, dampingFraction: 0.72), value: visible)
        .task(id: active) {
            guard active, !reduceMotion else { return }
            for i in 1...6 {
                try? await Task.sleep(for: .milliseconds(i == 1 ? 80 : 230))
                beat = i
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Keyboard — keys light up left to right, once

public struct KeyboardArt: View {
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @State private var sweep: CGFloat = -0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 72, visible: Bool, active: Bool) {
        self.size = size
        self.visible = visible
        self.active = active
    }

    public var body: some View {
        let w = size * 1.1, h = w * 64 / 160
        DeviceAsset.image("device-gen-keyboard")
            .frame(width: w, height: h)
            .overlay {
                // A soft band of light passing over the keys (the key caps only, masked by the art).
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: PN.Palette.running.opacity(0.85), location: 0.5),
                                       .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: w * 0.3)
                    .offset(x: (sweep - 0.5) * w)
                    .blendMode(.plusLighter)
                    .mask(DeviceAsset.image("device-gen-keyboard").frame(width: w, height: h))
                    .opacity(active && !reduceMotion ? 1 : 0)
            }
            .rotation3DEffect(.degrees(visible ? 18 : 50), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .frame(width: size * 1.1, height: size)
            .opacity(visible ? 1 : 0)
            .animation(.spring(response: 0.55, dampingFraction: 0.75), value: visible)
            .onChange(of: active, initial: true) { _, on in
                guard on, !reduceMotion else { return }
                sweep = -0.3
                withAnimation(.easeInOut(duration: 0.9).delay(0.1)) { sweep = 1.3 }
            }
            .accessibilityHidden(true)
    }
}

// MARK: Mouse — glides in, wheel ticks, left-click ripple

public struct MouseArt: View {
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @State private var tick = 0
    @State private var click = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 72, visible: Bool, active: Bool) {
        self.size = size
        self.visible = visible
        self.active = active
    }

    public var body: some View {
        let u = size / 112
        ZStack(alignment: .top) {
            DeviceAsset.image("device-gen-mouse").frame(width: 72 * u, height: 112 * u)
            DeviceAsset.image("device-gen-mouse-wheel")
                .frame(width: 10 * u, height: 20 * u)
                .offset(y: 16 * u + CGFloat(tick % 2) * 2 * u)
                .animation(.spring(response: 0.12, dampingFraction: 0.5), value: tick)
            Circle().stroke(PN.Palette.running, lineWidth: 1.5 * u)
                .frame(width: 18 * u, height: 18 * u)
                .scaleEffect(click ? 2.2 : 0.4).opacity(click ? 0 : 0.9)
                .offset(x: -14 * u, y: 20 * u)
                .opacity(active ? 1 : 0)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(visible ? 0 : -14))
        .offset(x: visible ? 0 : -22)
        .opacity(visible ? 1 : 0)
        .animation(.spring(response: 0.5, dampingFraction: 0.72), value: visible)
        .task(id: active) {
            guard active, !reduceMotion else { return }
            for i in 1...3 { try? await Task.sleep(for: .milliseconds(140)); tick = i }
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeOut(duration: 0.6)) { click = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Trackpad — two fingers touch down, ripples

public struct TrackpadArt: View {
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @State private var touched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 72, visible: Bool, active: Bool) {
        self.size = size
        self.visible = visible
        self.active = active
    }

    public var body: some View {
        let w = size, h = w * 108 / 150
        DeviceAsset.image("device-gen-trackpad")
            .frame(width: w, height: h)
            .overlay {
                HStack(spacing: w * 0.12) {
                    ForEach(0..<2, id: \.self) { _ in
                        ZStack {
                            Circle().fill(PN.Palette.textPrimary.opacity(touched ? 0.5 : 0)).frame(width: w * 0.1)
                            Circle().stroke(PN.Palette.running, lineWidth: 1.5)
                                .frame(width: w * 0.1).scaleEffect(touched ? 2.6 : 1).opacity(touched ? 0 : 0.9)
                        }
                    }
                }
                .opacity(active ? 1 : 0)
            }
            .rotation3DEffect(.degrees(visible ? 16 : 45), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .frame(width: size, height: size)
            .opacity(visible ? 1 : 0)
            .animation(.spring(response: 0.55, dampingFraction: 0.75), value: visible)
            .onChange(of: active, initial: true) { _, on in
                guard on, !reduceMotion else { return }
                touched = false
                withAnimation(.easeOut(duration: 0.7).delay(0.15)) { touched = true }
            }
            .accessibilityHidden(true)
    }
}

// MARK: Controller — wobbles in, face buttons light in turn

public struct ControllerArt: View {
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @State private var lit = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(size: CGFloat = 72, visible: Bool, active: Bool) {
        self.size = size
        self.visible = visible
        self.active = active
    }

    /// Face buttons in art units (160 × 104): top, right, bottom, left.
    private static let buttons: [CGPoint] = [.init(x: 124, y: 36), .init(x: 134, y: 46), .init(x: 124, y: 56), .init(x: 114, y: 46)]
    private static let colors: [Color] = [PN.Palette.done, PN.Palette.error, PN.Palette.running, PN.Palette.needsInput]

    public var body: some View {
        let w = size * 1.1, u = w / 160
        ZStack(alignment: .topLeading) {
            DeviceAsset.image("device-gen-controller").frame(width: w, height: 104 * u)
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(Self.colors[i])
                    .frame(width: 9 * u, height: 9 * u)
                    .shadow(color: Self.colors[i], radius: 4 * u)
                    .opacity(lit == i || (reduceMotion && active) ? 1 : 0)
                    .position(x: Self.buttons[i].x * u, y: Self.buttons[i].y * u)
                    .animation(.easeOut(duration: 0.18), value: lit)
            }
        }
        .frame(width: w, height: 104 * u)
        .rotationEffect(.degrees(visible ? 0 : 12))
        .scaleEffect(visible ? 1 : 0.7)
        .opacity(visible ? 1 : 0)
        .animation(.spring(response: 0.45, dampingFraction: 0.5), value: visible)
        .frame(width: size, height: size)
        .task(id: active) {
            guard active, !reduceMotion else { return }
            for i in 0..<4 { try? await Task.sleep(for: .milliseconds(150)); lit = i }
            try? await Task.sleep(for: .milliseconds(200)); lit = -1
        }
        .accessibilityHidden(true)
    }
}

// MARK: Anything else — Bluetooth tile, arcs radiate out once

public struct BluetoothTileArt: View {
    let symbol: String
    let size: CGFloat
    let visible: Bool
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(symbol: String = "dot.radiowaves.left.and.right", size: CGFloat = 72, visible: Bool, active: Bool) {
        self.symbol = symbol
        self.size = size
        self.visible = visible
        self.active = active
    }

    public var body: some View {
        ZStack {
            SoundArcs(active: active && !reduceMotion, color: PN.Palette.running, size: size * 0.9)
            GenericDeviceTile(symbol: symbol, size: size * 0.7)
        }
        .scaleEffect(visible ? 1 : 0.6)
        .opacity(visible ? 1 : 0)
        .animation(.spring(response: 0.45, dampingFraction: 0.62), value: visible)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Three rings expanding once from the centre (sound, signal).
struct SoundArcs: View {
    let active: Bool
    let color: Color
    let size: CGFloat
    @State private var go = false

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle().stroke(color.opacity(0.6), lineWidth: 1.5)
                    .frame(width: size * 0.6, height: size * 0.6)
                    .scaleEffect(go ? 1.6 : 0.7)
                    .opacity(go ? 0 : 0.8)
                    .animation(.easeOut(duration: 1.0).delay(Double(i) * 0.18), value: go)
            }
        }
        .opacity(active ? 1 : 0)
        .onChange(of: active, initial: true) { _, on in
            go = false
            if on { DispatchQueue.main.async { go = true } }
        }
    }
}
