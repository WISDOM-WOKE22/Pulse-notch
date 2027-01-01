import SwiftUI
import AppKit
import QuickLookThumbnailing
import PNCore
import PNDesign

/// Peeks and wings for devices and system activities (LIVE_ACTIVITIES L01–L06, L11, L15, L17,
/// L19, L21). Meta keys are documented on each service.
@MainActor
public enum DeviceRenderers {
    public static func register(in registry: RendererRegistry, perform: @escaping @MainActor (Activity, ActivityAction) -> Void = { _, _ in }) {
        registry.register("device.connect", ActivityRenderer(
            leading: { a, _ in AnyView(SmallDeviceGlyph(meta: a.content.meta)) },
            trailing: { a, _ in AnyView(LowestText(meta: a.content.meta)) },
            banner: { a, ctx in AnyView(DeviceConnectPeek(activity: a, redacted: ctx.redacted)) }))
        registry.register("device.consent", ActivityRenderer(
            leading: { a, _ in AnyView(SmallDeviceGlyph(meta: a.content.meta)) },
            banner: { a, ctx in AnyView(DeviceConsentPeek(activity: a, perform: ctx.perform)) }))
        registry.register("device.disconnect", ActivityRenderer(
            leading: { a, _ in AnyView(SmallDeviceGlyph(meta: a.content.meta)) },
            banner: { a, ctx in AnyView(DeviceDisconnectPeek(activity: a, redacted: ctx.redacted)) }))
        registry.register("device.lowBattery", ActivityRenderer(
            leading: { a, _ in AnyView(SmallDeviceGlyph(meta: a.content.meta)) },
            trailing: { a, _ in AnyView(LowestText(meta: a.content.meta)) },
            banner: { a, ctx in AnyView(DeviceLowBatteryPeek(activity: a, redacted: ctx.redacted)) }))
        registry.register("device.compact", ActivityRenderer(
            leading: { a, _ in AnyView(SmallDeviceGlyph(meta: a.content.meta)) },
            trailing: { a, _ in AnyView(LowestText(meta: a.content.meta)) }))
        registry.register("airplay.out", ActivityRenderer(
            leading: { _, _ in AnyView(Image(systemName: "airplayaudio").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)) },
            banner: { a, ctx in AnyView(AirPlayPeek(activity: a, redacted: ctx.redacted)) }))
        registry.register("airplay.compact", ActivityRenderer(
            leading: { _, _ in AnyView(Image(systemName: "airplayaudio").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)) },
            trailing: { a, ctx in AnyView(Text(ctx.redacted ? "AirPlay" : (a.content.meta["device"] ?? "AirPlay"))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(PN.Palette.textSecondary).lineLimit(1).frame(maxWidth: 70)) }))
        registry.register("capture.dot", ActivityRenderer(
            leading: { _, _ in AnyView(EmptyView()) },
            trailing: { a, _ in AnyView(CaptureDots(meta: a.content.meta)) }))
        registry.register("capture.started", ActivityRenderer(
            trailing: { a, _ in AnyView(CaptureDots(meta: a.content.meta)) },
            banner: { a, _ in AnyView(SystemPeek(symbol: a.content.meta["camera"] == "1" ? "video.fill" : "mic.fill",
                                                 tint: a.content.meta["camera"] == "1" ? PN.Palette.done : PN.Palette.needsInput,
                                                 caption: nil, title: a.content.title, subtitle: a.content.subtitle)) }))
        registry.register("airdrop.received", ActivityRenderer(
            banner: { a, ctx in AnyView(AirDropPeek(activity: a, redacted: ctx.redacted, perform: ctx.perform)) }))
        registry.register("focus.changed", ActivityRenderer(
            leading: { a, _ in AnyView(Image(systemName: "moon.fill").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(a.content.meta["focused"] == "1" ? PN.Palette.focus : PN.Palette.textSecondary)) },
            banner: { a, _ in AnyView(SystemPeek(symbol: "moon.fill", tint: a.content.meta["focused"] == "1" ? PN.Palette.focus : PN.Palette.textSecondary,
                                                 caption: nil, title: a.content.title, subtitle: a.content.subtitle)) }))
        registry.register("lowpower", ActivityRenderer(
            leading: { _, _ in AnyView(Image(systemName: "battery.25percent").font(.system(size: 12, weight: .semibold)).foregroundStyle(PN.Palette.needsInput)) },
            banner: { a, _ in AnyView(SystemPeek(symbol: "battery.25percent", tint: a.content.meta["enabled"] == "1" ? PN.Palette.needsInput : PN.Palette.textSecondary,
                                                 caption: nil, title: a.content.title, subtitle: a.content.subtitle)) }))
    }
}

// MARK: Helpers

struct BatteryMeta {
    let meta: [String: String]
    func value(_ k: String) -> Int? { meta[k].flatMap(Int.init) }
    var left: Int? { value("left") }
    var right: Int? { value("right") }
    var `case`: Int? { value("case") }
    var main: Int? { value("main") }
    var charging: Set<String> { Set((meta["charging"] ?? "").split(separator: ",").map(String.init)) }
    var hasAny: Bool { left != nil || right != nil || main != nil }
    var lowest: Int? { [left, right].compactMap { $0 }.min() ?? main }
    var art: String { meta["art"] ?? "glyphTile" }
    var kind: String { meta["kind"] ?? "other" }

    var glyph: String {
        switch kind {
        case "keyboard": "keyboard"
        case "mouse": "computermouse"
        case "trackpad": "rectangle.and.hand.point.up.left"
        case "gameController": "gamecontroller"
        case "speaker": "hifispeaker"
        case "headphones", "airpods.max": "headphones"
        case "earbuds": "earbuds"
        default: "dot.radiowaves.left.and.right"
        }
    }
}

struct SmallDeviceGlyph: View {
    let meta: [String: String]
    var body: some View {
        let b = BatteryMeta(meta: meta)
        Group {
            if b.art == "earbudsWithCase" {
                AirPodsCaseRig(pose: .closed, size: 22)
            } else if b.art == "roundSlideEarbuds" {
                RoundSlideCaseRig(pose: .closed, size: 22)
            } else if b.art == "stemEarbuds" {
                GenericCaseRig(style: .stem, pose: .closed, size: 22)
            } else if b.art == "genericEarbuds" {
                GenericCaseRig(pose: .closed, size: 22)
            } else {
                Image(systemName: b.glyph).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: 22, height: 22)
    }
}

struct LowestText: View {
    let meta: [String: String]
    var body: some View {
        let v = BatteryMeta(meta: meta).lowest
        Text(v.map { "\($0)%" } ?? "").font(PN.Font.numeral(12)).foregroundStyle(v.map(BatteryRing.tint) ?? .clear)
            .contentTransition(.numericText())
            .animation(.easeOut(duration: 0.3), value: v)
    }
}

struct DeviceArtView: View {
    let meta: [String: String]
    let pose: AirPodsCaseRig.Pose
    let ledPulse: Bool
    var lowBud: AirPodsCaseRig.LowBud? = nil
    var size: CGFloat = 64

    var body: some View {
        let b = BatteryMeta(meta: meta)
        ZStack {
            RadialGradient(colors: [Color.white.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: size * 0.7)
            let visible = pose != .hidden
            let active = pose == .lifted
            switch b.art {
            case "earbudsWithCase":
                AirPodsCaseRig(pose: pose, size: size * 0.92, lowBud: lowBud, ledCharging: b.charging.contains("case"), ledPulse: ledPulse)
            case "headphones":
                HeadphonesArt(size: size * 0.86, settled: visible)
            case "roundSlideEarbuds":
                RoundSlideCaseRig(pose: pose, size: size * 0.92, lowBud: lowBud, ledCharging: b.charging.contains("case"), ledPulse: ledPulse)
            case "stemEarbuds":
                GenericCaseRig(style: .stem, pose: pose, size: size * 0.92, lowBud: lowBud, ledCharging: b.charging.contains("case"), ledPulse: ledPulse)
            case "genericEarbuds":
                GenericCaseRig(pose: pose, size: size * 0.92, lowBud: lowBud, ledCharging: b.charging.contains("case"), ledPulse: ledPulse)
            case "genericHeadphones":
                GenericHeadphonesArt(size: size * 0.86, visible: visible, active: active)
            case "speaker":
                SpeakerArt(size: size * 0.92, visible: visible, active: active)
            case "keyboard":
                KeyboardArt(size: size * 0.86, visible: visible, active: active)
            case "mouse":
                MouseArt(size: size * 0.8, visible: visible, active: active)
            case "trackpad":
                TrackpadArt(size: size * 0.86, visible: visible, active: active)
            case "controller":
                ControllerArt(size: size * 0.86, visible: visible, active: active)
            default:
                BluetoothTileArt(symbol: b.glyph, size: size, visible: visible, active: active)
            }
        }
        .frame(width: size, height: size)
    }
}

struct Rings: View {
    let meta: [String: String]
    let show: Bool
    var size: CGFloat = 32
    var hideCase = false

    var body: some View {
        let b = BatteryMeta(meta: meta)
        HStack(spacing: 14) {
            if b.left != nil || b.right != nil {
                ring(b.left, "L", "left", 0)
                ring(b.right, "R", "right", 1)
                if !hideCase, b.case != nil { ring(b.case, "Case", "case", 2) }
            } else if b.main != nil {
                ring(b.main, nil, "main", 0)
            }
        }
    }

    @ViewBuilder private func ring(_ v: Int?, _ label: String?, _ key: String, _ i: Int) -> some View {
        BatteryRing(show ? v : 0, label: label, size: size, charging: BatteryMeta(meta: meta).charging.contains(key))
            .animation(.easeOut(duration: 0.6).delay(Double(i) * 0.08), value: show)
    }
}

// MARK: Peeks

/// L01 / L03 / L04 / L01c.
struct DeviceConnectPeek: View {
    @State private var batteryWaitOver = false
    @State private var ringsOn = false
    private var hasBattery: Bool { BatteryMeta(meta: activity.content.meta).hasAny }
    let activity: Activity
    let redacted: Bool
    @State private var timeline = ConnectTimeline()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let meta = activity.content.meta
        let count = Int(meta["count"] ?? "1") ?? 1
        HStack(spacing: PN.Space.md) {
            DeviceArtView(meta: meta, pose: timeline.pose, ledPulse: timeline.ledPulse)
            VStack(alignment: .leading, spacing: 2) {
                Text(count > 1 ? "\(count) devices connected" : "Connected").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                Text(redacted ? "Device" : activity.content.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                // Reserved even before the route is known, so the name doesn't jump when it arrives.
                Text(redacted ? " " : (meta["route"] ?? " ")).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                    .opacity(meta["route"] == nil || redacted ? 0 : 1)
                    .animation(.easeOut(duration: 0.25), value: meta["route"])
            }
            .opacity(timeline.textShown ? 1 : 0)
            .offset(x: timeline.textShown ? 0 : 8)
            Spacer(minLength: PN.Space.sm)
            ZStack(alignment: .trailing) {
                if hasBattery {
                    // Rings fill from empty when the reading lands, whether that's before or after the peek opens.
                    Rings(meta: meta, show: ringsOn)
                        .transition(.opacity)
                } else if !(meta["kind"] ?? "").hasPrefix("airpods") {
                    // AirPods report battery ~3 s after connecting; others (HFP) a moment after, or never.
                    StatusChip(text: batteryWaitOver ? "Battery not shared" : "Reading battery…",
                               tint: batteryWaitOver ? PN.Palette.done : PN.Palette.textTertiary)
                        .opacity(timeline.ringsShown ? 1 : 0)
                        .transition(.opacity)
                        .task { try? await Task.sleep(for: .seconds(5)); batteryWaitOver = true }
                }
            }
            .frame(minHeight: 44)
            .animation(.easeOut(duration: 0.3), value: hasBattery)
        }
        .onChange(of: hasBattery && timeline.ringsShown, initial: true) { _, ready in
            guard ready, !ringsOn else { return }
            DispatchQueue.main.async { ringsOn = true }
        }
        .onAppear { timeline.run(reduceMotion: reduceMotion) }
        .onDisappear { timeline.close() }
    }
}

/// L05: lid closes, case slides up and dims.
struct DeviceDisconnectPeek: View {
    let activity: Activity
    let redacted: Bool
    @State private var gone = false

    var body: some View {
        HStack(spacing: PN.Space.md) {
            DeviceArtView(meta: activity.content.meta, pose: .closed, ledPulse: false, size: 48)
                .opacity(gone ? 0.45 : 1).offset(y: gone ? -6 : 0)
            VStack(alignment: .leading, spacing: 2) {
                Text("Disconnected").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                Text(redacted ? "Device" : activity.content.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
            }
            Spacer()
        }
        .onAppear { withAnimation(.easeIn(duration: 0.6).delay(0.4)) { gone = true } }
    }
}

/// L06: low bud shakes, ring turns red/amber, "About N min of listening left" only when known.
struct DeviceLowBatteryPeek: View {
    let activity: Activity
    let redacted: Bool
    @State private var timeline = ConnectTimeline()

    var body: some View {
        let meta = activity.content.meta
        let low = meta["low"]
        let level = Int(meta["level"] ?? "") ?? BatteryMeta(meta: meta).lowest ?? 0
        HStack(spacing: PN.Space.md) {
            DeviceArtView(meta: meta, pose: .lifted, ledPulse: false, lowBud: low == "left" ? .left : (low == "right" ? .right : nil))
            VStack(alignment: .leading, spacing: 2) {
                Text("Low battery").font(PN.Font.caption()).foregroundStyle(BatteryRing.tint(level))
                Text(title(low: low, level: level)).font(.system(size: 17, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if let sub = activity.content.subtitle, !redacted {
                    Text(sub).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: PN.Space.sm)
            Rings(meta: meta, show: true, hideCase: true)
        }
    }

    private var apple: Bool { (activity.content.meta["kind"] ?? "").hasPrefix("airpods") }

    private func title(low: String?, level: Int) -> String {
        if redacted { return "Battery \(level)%" }
        switch low {
        case "left": return "\(apple ? "Left AirPod" : "Left earbud") · \(level)%"
        case "right": return "\(apple ? "Right AirPod" : "Right earbud") · \(level)%"
        default: return "\(activity.content.title) · \(level)%"
        }
    }
}

/// L15: AirPlay glyph beams three arcs once; "Playing on Living Room".
struct AirPlayPeek: View {
    let activity: Activity
    let redacted: Bool
    @State private var beam = false

    var body: some View {
        HStack(spacing: PN.Space.md) {
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle().trim(from: 0.6, to: 0.9).stroke(PN.Palette.running.opacity(beam ? 0 : 0.8), lineWidth: 2)
                        .frame(width: 20 + CGFloat(i) * 12, height: 20 + CGFloat(i) * 12)
                        .rotationEffect(.degrees(0))
                        .scaleEffect(beam ? 1.25 : 0.8)
                        .animation(.easeOut(duration: 0.8).delay(Double(i) * 0.12), value: beam)
                }
                Image(systemName: "airplayaudio").font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text("AirPlay").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                Text(redacted ? "Playing on another device" : activity.content.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
            }
            Spacer()
        }
        .onAppear { beam = true }
    }
}

struct CaptureDots: View {
    let meta: [String: String]
    var body: some View {
        HStack(spacing: 4) {
            if meta["camera"] == "1" { Circle().fill(PN.Palette.done).frame(width: 6, height: 6) }
            if meta["mic"] == "1" { Circle().fill(PN.Palette.needsInput).frame(width: 6, height: 6) }
        }
        .help(meta["apps"]?.replacingOccurrences(of: "\n", with: ", ") ?? "")
        .accessibilityLabel([meta["camera"] == "1" ? "Camera in use" : nil, meta["mic"] == "1" ? "Microphone in use" : nil].compactMap { $0 }.joined(separator: ", "))
    }
}

/// L17: the file thumbnail drops in with a small bounce and a landing ripple.
struct AirDropPeek: View {
    let activity: Activity
    let redacted: Bool
    let perform: @MainActor (ActivityAction) -> Void
    @State private var landed = false
    @State private var thumb: NSImage?

    var body: some View {
        let meta = activity.content.meta
        HStack(spacing: PN.Space.md) {
            ZStack {
                Circle().stroke(PN.Palette.running.opacity(landed ? 0 : 0.6), lineWidth: 2)
                    .frame(width: landed ? 70 : 30, height: landed ? 70 : 30)
                    .animation(.easeOut(duration: 0.7).delay(0.25), value: landed)
                Group {
                    if let thumb, !redacted { Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit) }
                    else { Image(systemName: "doc.fill").font(.system(size: 26)).foregroundStyle(PN.Palette.textSecondary) }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .offset(y: landed ? 0 : -36).scaleEffect(landed ? 1 : 0.7).opacity(landed ? 1 : 0)
                .animation(.spring(response: 0.5, dampingFraction: 0.68), value: landed)
                if let c = Int(meta["count"] ?? ""), c > 1 {
                    Text("\(c)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 5).frame(height: 16).background(Capsule().fill(PN.Palette.running))
                        .offset(x: 24, y: -22)
                }
            }
            .frame(width: 56, height: 56)
            .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: meta["path"] ?? "")) ?? NSItemProvider() }
            VStack(alignment: .leading, spacing: 2) {
                Text("AirDrop").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                Text(redacted ? "File received" : activity.content.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if let s = activity.content.subtitle, !redacted { Text(s).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1) }
            }
            Spacer(minLength: PN.Space.sm)
            ForEach(activity.actions) { action in
                PillButton(action.title, role: action.role == .primary ? .allow : .glass) { perform(action) }
            }
        }
        .onAppear { landed = true; loadThumb(meta["path"]) }
    }

    private func loadThumb(_ path: String?) {
        guard let path else { return }
        let req = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: 104, height: 104),
                                               scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
            let img = rep?.nsImage
            Task { @MainActor in thumb = img ?? NSWorkspace.shared.icon(forFile: path) }
        }
    }
}

/// Focus, Low Power Mode, capture started: one glyph, one line.
struct SystemPeek: View {
    let symbol: String
    let tint: Color
    let caption: String?
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: PN.Space.md) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 40, height: 40).background(Circle().fill(tint.opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                if let caption { Text(caption).font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary) }
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if let subtitle { Text(subtitle).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1) }
            }
            Spacer()
        }
    }
}

/// Small status capsule (Figma L23): dot + one short line.
struct StatusChip: View {
    let text: String
    var tint: Color = PN.Palette.done
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(PN.Palette.textSecondary)
        }
        .padding(.leading, 10).padding(.trailing, 12).frame(height: 24)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

/// L27: the first time Bluetooth audio connects, ask before turning on device peeks
/// (macOS then asks for Bluetooth permission, in context).
struct DeviceConsentPeek: View {
    let activity: Activity
    let perform: @MainActor (ActivityAction) -> Void
    @State private var timeline = ConnectTimeline()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: PN.Space.md) {
            DeviceArtView(meta: activity.content.meta, pose: timeline.pose, ledPulse: timeline.ledPulse)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.content.subtitle ?? "Bluetooth device connected").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
                Text(activity.content.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                Text("macOS asks for Bluetooth next.").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
            }
            Spacer(minLength: PN.Space.sm)
            ForEach(activity.actions) { action in
                PillButton(action.title, role: action.role == .primary ? .allow : .glass) { perform(action) }
            }
        }
        .onAppear { timeline.run(reduceMotion: reduceMotion) }
        .onDisappear { timeline.close() }
    }
}
