import SwiftUI
import PNCore
import PNDesign

/// How volume, brightness and battery look in the island (FEATURES F4, F5; LIVE_ACTIVITIES L07–L10).
@MainActor
public enum SystemRenderers {
    public static func register(in registry: RendererRegistry) {
        registry.register("hud", ActivityRenderer(
            leading: { a, _ in AnyView(HUDIcon(activity: a)) },
            trailing: { a, _ in AnyView(HUDLevel(activity: a)) }))
        registry.register("battery", ActivityRenderer(
            leading: { a, _ in AnyView(BatteryGlyph(level: a.content.progress ?? 0, tint: a.content.status.tint,
                                                    charging: a.content.meta["event"] == "plugged").frame(width: 26, height: 12)) },
            trailing: ActivityRenderer.standardTrailing,
            banner: { a, ctx in AnyView(BatteryBanner(activity: a, context: ctx)) },
            bubble: { a, _ in AnyView(BatteryBubble(activity: a)) }))
    }
}

// MARK: - HUD

/// Left wing: speaker / sun symbol that follows the level, with a symbol transition.
struct HUDIcon: View {
    let activity: Activity

    var body: some View {
        let level = activity.content.progress ?? 0
        Group {
            if activity.content.meta["hud"] == "brightness" || activity.content.meta["hud"] == "keyboard" {
                Image(systemName: activity.content.symbol ?? "sun.max.fill")
                    .scaleEffect(0.8 + 0.25 * level) // rays grow with the level
            } else {
                Image(systemName: activity.content.symbol ?? "speaker.wave.2.fill", variableValue: level)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .contentTransition(.symbolEffect(.replace))
    }
}

/// Right wing: bar, ring or number (SETTINGS S09 HUD style). Shows the output device name for
/// 1 s when it changes. Pressing past 0 % or 100 % gives a 6 pt rubber-band nudge.
struct HUDLevel: View {
    let activity: Activity
    @Environment(\.pnMotion) private var motion

    var body: some View {
        let level = activity.content.progress ?? 0
        let nudge = Int(activity.content.meta["nudge"] ?? "0") ?? 0
        Group {
            if let device = activity.content.meta["device"] {
                Text(device).font(.system(size: 10, weight: .semibold)).foregroundStyle(PN.Palette.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            } else {
                switch HUDStyle(rawValue: activity.content.meta["style"] ?? "") ?? .bar {
                case .bar:
                    ProgressBar(value: level).frame(width: 40).animation(.spring(response: 0.25, dampingFraction: 0.8), value: level)
                case .ring:
                    ProgressRing(value: level, tint: .white, lineWidth: 2.5).frame(width: 16, height: 16)
                case .number:
                    Text("\(Int((level * 100).rounded()))").font(PN.Font.numeral(13)).foregroundStyle(.white)
                        .contentTransition(.numericText(value: level))
                }
            }
        }
        .keyframeAnimator(initialValue: CGFloat(0), trigger: nudge) { view, x in
            view.offset(x: motion.allowsScale ? x : 0)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(6, duration: 0.08)
                SpringKeyframe(-3, duration: 0.1)
                SpringKeyframe(0, duration: 0.18)
            }
        }
        .accessibilityLabel(activity.content.title)
        .accessibilityValue(activity.content.trailing ?? "")
    }
}

// MARK: - Battery

/// A battery outline with a liquid fill (F5 "liquid-fill bar").
struct BatteryGlyph: View {
    let level: Double
    let tint: Color
    let charging: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 3
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                    .frame(width: w)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint)
                    .frame(width: max(2, (w - 4) * min(1, max(0, level))))
                    .padding(.leading, 2)
                    .padding(.vertical, 2)
                    .animation(.easeOut(duration: 0.6), value: level) // ring.fill
                RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.45))
                    .frame(width: 2, height: geo.size.height * 0.4)
                    .offset(x: w + 1)
                if charging {
                    Image(systemName: "bolt.fill").font(.system(size: geo.size.height * 0.7, weight: .heavy))
                        .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 1)
                        .frame(width: w)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Split Island bubble: a bolt inside the charge ring, the same size as an agent's.
struct BatteryBubble: View {
    let activity: Activity
    var body: some View {
        let tint = activity.content.status.tint
        ZStack {
            ProgressRing(value: activity.content.progress ?? 0, tint: tint, lineWidth: 2)
            Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
        }
        .frame(width: 26, height: 26)
        .animation(.easeOut(duration: 0.6), value: activity.content.progress)
    }
}

/// Charging / unplugged / full / low / critical banner (LIVE_ACTIVITIES.md §4.3).
struct BatteryBanner: View {
    let activity: Activity
    let context: RenderContext
    @State private var appeared = false
    @Environment(\.pnTextScale) private var scale
    @Environment(\.pnMotion) private var motion

    var body: some View {
        let event = activity.content.meta["event"] ?? ""
        let tint = activity.content.status.tint
        HStack(spacing: PN.Space.md) {
            ZStack {
                ProgressRing(value: appeared ? (activity.content.progress ?? 0) : (motion.allowsScale ? 0 : activity.content.progress ?? 0),
                             tint: tint, lineWidth: 3)
                Image(systemName: event == "plugged" ? "bolt.fill" : (event == "full" ? "checkmark" : "battery.100percent"))
                    .font(.system(size: 13 * scale, weight: .bold))
                    .foregroundStyle(tint)
                    .symbolEffect(.bounce, value: appeared && motion.allowsScale)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.content.title).font(PN.Font.bodyEmphasis(scale)).foregroundStyle(PN.Palette.textPrimary)
                if let sub = activity.content.subtitle {
                    Text(sub).font(PN.Font.caption(scale)).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: PN.Space.sm)
            if activity.actions.isEmpty {
                Text(activity.content.trailing ?? "").font(PN.Font.numeral(20)).foregroundStyle(tint)
                    .contentTransition(.numericText())
            }
            ForEach(activity.actions) { action in
                PillButton(action.title, role: .glass) { context.perform(action) }
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.6)) { appeared = true } }
        .accessibilityElement(children: .combine)
    }
}

/// Home tile: battery level and state.
public struct BatteryHomeTile: View {
    public init() {}

    public var body: some View {
        let s = BatterySnapshot.current()
        HomeTile("Battery", symbol: "battery.75percent", urgent: (s?.percent ?? 100) <= 10 && !(s?.isPluggedIn ?? true)) {
            if let s {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(s.percent)%").font(PN.Font.numeral(24)).foregroundStyle(PN.Palette.textPrimary)
                    BatteryGlyph(level: Double(s.percent) / 100, tint: s.percent <= 20 && !s.isPluggedIn ? PN.Palette.needsInput : PN.Palette.done,
                                 charging: s.isCharging).frame(width: 28, height: 13)
                }
                Text(s.isCharging ? "Charging" : (s.isPluggedIn ? "On power" : "On battery"))
                    .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
            } else {
                Text("No battery").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
            }
        }
    }
}
