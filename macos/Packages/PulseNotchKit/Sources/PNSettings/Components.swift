import SwiftUI
import AppKit
import PNCore
import PNDesign

// Settings v2 kit (Figma › Settings v2 › Components): notch-dark cards, switch rows, pill
// segmented controls, choice cards and foldable cards. Every control writes through at once and
// shows the "Saved" toast; nothing needs a Save button.

// MARK: Colours

enum NC {
    static let window = Color(hex: 0x0A0A0B)
    static let card = Color(hex: 0x141416)
    static let raised = Color(hex: 0x1C1C1F)
    static let inset = Color.white.opacity(0.04)
    static let hairline = Color.white.opacity(0.07)
    static let divider = Color.white.opacity(0.06)
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.6)
    static let tertiary = Color.white.opacity(0.35)
    static let brand = Color(hex: 0x8B7CFF)
    static let desktop = LinearGradient(colors: [Color(hex: 0x6E6478), Color(hex: 0xA597B4), Color(hex: 0x9C8AA6)],
                                        startPoint: .top, endPoint: .bottom)
}

/// Kept for pages and tests that still say `SColor.hairline`.
enum SColor { static let hairline = NC.hairline }

enum StatusColor {
    static let needsYou = PN.Palette.needsInput
    static let running = PN.Palette.running
    static let done = PN.Palette.done
    static let failed = PN.Palette.error
}

/// The accent the user picked (Look › Accent colour). Multicolour follows macOS.
struct SettingsAccentKey: EnvironmentKey { static let defaultValue = NC.brand }
extension EnvironmentValues {
    var settingsAccent: Color {
        get { self[SettingsAccentKey.self] }
        set { self[SettingsAccentKey.self] = newValue }
    }
}

enum AccentSwatch {
    static let order: [AccentChoice] = [.multicolor, .purple, .blue, .green, .orange, .yellow, .red, .pink, .graphite]
    static func color(_ a: AccentChoice) -> Color {
        switch a {
        case .multicolor: Color(nsColor: .controlAccentColor)
        case .purple: NC.brand
        default: PN.accent(a)
        }
    }
    static func name(_ a: AccentChoice) -> String { a == .multicolor ? "Multicolour" : a == .purple ? "Violet" : a.rawValue.capitalized }
}

// MARK: Store helpers

extension SettingsStore {
    /// A binding that writes through at once.
    func binding<V: SettingValue>(_ key: SettingKey<V>) -> Binding<V> {
        Binding(get: { self[key] }, set: { self[key] = $0 })
    }

    /// Writes through and shows "Saved · <label>" with Undo.
    func saving<V: SettingValue>(_ key: SettingKey<V>, _ model: SettingsModel, _ label: @escaping (V) -> String) -> Binding<V> {
        Binding(get: { self[key] }, set: { new in
            let old = self[key]
            guard old != new else { return }
            self[key] = new
            model.saved(label(new)) { self[key] = old }
        })
    }
}

// MARK: Page

/// One tab's scrolling column (640 pt, centred). Jumps to and flashes a row when asked.
struct SettingsPageScroll<Content: View>: View {
    @Environment(SettingsModel.self) private var model
    @ViewBuilder var content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content }
                    .frame(width: 640)
                    .padding(.top, 6)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic)
            .onChange(of: model.flashToken, initial: true) { _, _ in
                guard let row = model.flashRow else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120)) // let an opened card lay out
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(row, anchor: .center) }
                }
            }
        }
    }
}

// MARK: Card

struct CardBackground: View {
    var radius: CGFloat = 18
    var fill: Color = NC.card
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.11), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

/// A settings card: title, one-line description, then its rows.
struct Card<Content: View>: View {
    var title: String? = nil
    var detail: String? = nil
    var id: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(NC.primary)
                        .accessibilityAddTraits(.isHeader)
                    if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(NC.secondary) }
                }
                .padding(.bottom, 8)
            }
            Rows { content }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
        .modifier(OptionalID(id: id))
    }
}

/// Stacks rows with hairline dividers between them.
struct Rows<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Rectangle().fill(NC.divider).frame(height: 1) }
                    s
                }
            }
        }
    }
}

struct OptionalID: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.id(id) } else { content }
    }
}

// MARK: Rows

/// A row: optional icon tile, label and description (from the catalog when `id` is given), control.
struct SRow<Control: View>: View {
    @Environment(SettingsModel.self) private var model
    let label: String
    var detail: String?
    var id: String?
    var dimmed = false
    var icon: AnyView?
    @ViewBuilder var control: Control

    init(_ id: String, detail: String? = nil, dimmed: Bool = false, icon: AnyView? = nil, @ViewBuilder control: () -> Control) {
        let info = SettingsCatalog.row(id)
        self.label = info?.label ?? id
        self.detail = detail ?? info?.detail
        self.id = id
        self.dimmed = dimmed
        self.icon = icon
        self.control = control()
    }

    init(label: String, detail: String? = nil, id: String? = nil, dimmed: Bool = false, icon: AnyView? = nil, @ViewBuilder control: () -> Control) {
        self.label = label; self.detail = detail; self.id = id; self.dimmed = dimmed; self.icon = icon
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            if let icon { icon }
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(NC.primary)
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(NC.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.vertical, 10)
        .opacity(dimmed ? 0.4 : 1)
        .disabled(dimmed)
        .background(flashing ? RoundedRectangle(cornerRadius: 10).fill(NC.brand.opacity(0.18)).padding(.horizontal, -8) : nil)
        .animation(.easeInOut(duration: 0.25), value: flashing)
        .accessibilityElement(children: .contain)
        .modifier(OptionalID(id: id))
    }

    private var flashing: Bool { id != nil && model.flashRow == id }
}

/// A switch row bound to a setting, with the toast.
struct SToggle: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    let key: SettingKey<Bool>
    var id: String
    var dimmed = false
    var detail: String? = nil
    var icon: AnyView? = nil

    init(_ key: SettingKey<Bool>, id: String? = nil, dimmed: Bool = false, detail: String? = nil, icon: AnyView? = nil) {
        self.key = key; self.id = id ?? key.name; self.dimmed = dimmed; self.detail = detail; self.icon = icon
    }

    var body: some View {
        let label = SettingsCatalog.row(id)?.label ?? id
        SRow(id, detail: detail, dimmed: dimmed, icon: icon) {
            NSwitch(isOn: store.saving(key, model) { "\(label) · \($0 ? "On" : "Off")" }, label: label)
        }
    }
}

/// The capsule switch from the notch kit (accent when on).
struct NSwitch: View {
    @Binding var isOn: Bool
    var label: String = ""
    @Environment(\.settingsAccent) private var accent
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button { withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) { isOn.toggle() } } label: {
            Capsule()
                .fill(isOn ? accent : Color.white.opacity(0.14))
                .frame(width: 38, height: 22)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 18, height: 18).padding(2)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(label, isOn: $isOn) }
    }
}

// MARK: Pill segmented

struct Pill<V: Hashable>: View {
    @Binding var selection: V
    let options: [(V, String)]
    var compact = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = value } } label: {
                    Text(title)
                        .font(.system(size: compact ? 11 : 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? NC.primary : NC.secondary)
                        .padding(.horizontal, compact ? 9 : 12).frame(height: compact ? 24 : 28)
                        .background {
                            if on { Capsule().fill(Color.white.opacity(0.14)).matchedGeometryEffect(id: "sel", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.05)).overlay(Capsule().strokeBorder(NC.hairline)))
        .fixedSize()
    }
}

/// A pill segmented control bound to a setting, with the toast.
struct SPill<V: SettingValue & Hashable>: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    let key: SettingKey<V>
    let options: [(V, String)]
    var noun: String = ""
    var compact = false

    var body: some View {
        Pill(selection: store.saving(key, model) { v in
            let t = options.first { $0.0 == v }?.1 ?? ""
            return noun.isEmpty ? t : "\(noun) · \(t)"
        }, options: options, compact: compact)
    }
}

// MARK: Menu

/// A compact pop-up menu styled as a pill ("Not paused ⌄").
struct SMenu<V: Hashable>: View {
    @Binding var selection: V
    let options: [(V, String)]

    var body: some View {
        Menu {
            ForEach(options, id: \.0) { value, title in
                Button { selection = value } label: {
                    if value == selection { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(options.first { $0.0 == selection }?.1 ?? "—").font(.system(size: 12, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(NC.primary)
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(Color.white.opacity(0.08)).overlay(Capsule().strokeBorder(NC.hairline)))
            .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}

// MARK: Slider

/// The notch-kit slider: accent track, white knob (Figma › Decision timeout). Snaps to `step`.
struct SSlider: View {
    @Environment(\.settingsAccent) private var accent
    @Environment(\.isEnabled) private var enabled
    let value: Binding<Double>
    let range: ClosedRange<Double>
    var step: Double? = nil
    var minLabel: String? = nil
    var maxLabel: String? = nil
    var onEditingEnded: (() -> Void)? = nil
    @State private var dragging = false

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width - 20
                let f = CGFloat((value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1)).frame(height: 4).padding(.horizontal, 10)
                    Capsule().fill(accent).frame(width: max(0, w * f), height: 4).padding(.leading, 10)
                    Circle().fill(.white).frame(width: 20, height: 20)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .scaleEffect(dragging ? 1.12 : 1)
                        .offset(x: w * f)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) { dragging = true }
                        let t = min(max((g.location.x - 10) / max(w, 1), 0), 1)
                        var v = range.lowerBound + Double(t) * (range.upperBound - range.lowerBound)
                        if let step { v = (v / step).rounded() * step }
                        if v != value.wrappedValue { value.wrappedValue = min(max(v, range.lowerBound), range.upperBound) }
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) { dragging = false }
                        onEditingEnded?()
                    })
            }
            .frame(height: 22)
            .accessibilityRepresentation {
                Slider(value: value, in: range) { e in if !e { onEditingEnded?() } }
            }
            if minLabel != nil || maxLabel != nil {
                HStack { Text(minLabel ?? ""); Spacer(); Text(maxLabel ?? "") }
                    .font(.system(size: 10)).foregroundStyle(NC.secondary)
            }
        }
        .opacity(enabled ? 1 : 0.4)
    }
}

/// A slider row: label + readout, then the slider across the card.
struct SliderRow: View {
    let id: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    var step: Double? = nil
    var readout: String
    var minLabel: String? = nil
    var maxLabel: String? = nil
    var dimmed = false
    var onEditingEnded: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SRow(id, dimmed: dimmed) {
                Text(readout).font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(NC.primary)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            .padding(.bottom, -8)
            SSlider(value: value, range: range, step: step, minLabel: minLabel, maxLabel: maxLabel, onEditingEnded: onEditingEnded)
                .opacity(dimmed ? 0.4 : 1).disabled(dimmed)
                .padding(.bottom, 10)
        }
    }
}

extension Binding where Value == Int {
    var double: Binding<Double> {
        Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Int($0.rounded()) })
    }
}

// MARK: Tiles, chips, buttons

/// A coloured rounded tile with a white glyph (Figma › IconTile).
struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28
    var glyph: String? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.78)], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay {
                Group {
                    if let glyph, let img = NSImage(named: glyph) {
                        Image(nsImage: img).renderingMode(.template).resizable().scaledToFit().padding(size * 0.22)
                    } else {
                        Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold))
                    }
                }
                .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

extension IconTile {
    /// A neutral tile (graphite) for rows that aren't a category.
    static func plain(_ symbol: String, size: CGFloat = 28) -> IconTile { IconTile(symbol: symbol, tint: Color(white: 0.24), size: size) }
}

/// Category tiles (the same colours everywhere).
extension ActivityCategory {
    var tile: IconTile {
        switch self {
        case .agents: IconTile(symbol: "sparkles", tint: NC.brand)
        case .music: IconTile(symbol: "music.note", tint: Color(hex: 0xFF453A))
        case .devices: IconTile(symbol: "headphones", tint: Color(hex: 0x0A84FF))
        case .batteryAndHUDs: IconTile(symbol: "battery.75percent", tint: Color(hex: 0x30D158))
        case .calendar: IconTile(symbol: "calendar", tint: Color(hex: 0xF4A264))
        case .commands: IconTile(symbol: "terminal", tint: Color(white: 0.26))
        }
    }
}

/// A brand logo tile (agents, music apps). Logos are shown as they are: never recoloured.
struct LogoTile: View {
    let asset: String?
    var fallback = "sparkles"
    var size: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Color(white: 0.1))
            .frame(width: size, height: size)
            .overlay {
                if let asset, let img = NSImage(named: asset) {
                    Image(nsImage: img).resizable().scaledToFit().padding(size * 0.16)
                } else {
                    Image(systemName: fallback).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(NC.hairline))
            .accessibilityHidden(true)
    }
}

/// A small status chip ("● Allowed", "Coming soon").
struct Chip: View {
    let text: String
    var color: Color? = nil
    var dot = false

    var body: some View {
        HStack(spacing: 5) {
            if dot { Circle().fill(color ?? NC.secondary).frame(width: 6, height: 6) }
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(color ?? NC.secondary)
        .padding(.horizontal, 9).frame(height: 22)
        .background(Capsule().fill((color ?? .white).opacity(color == nil ? 0.08 : 0.16)))
        .fixedSize()
    }
}

struct SoonChip: View {
    var body: some View { Chip(text: "Coming soon") }
}

/// Capsule buttons (Figma › Pill Button).
struct PillButton: View {
    enum Kind { case secondary, primary, accent, danger }
    let title: String
    var symbol: String? = nil
    var kind: Kind = .secondary
    let action: () -> Void
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 13).frame(height: 28)
            .background(background)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .fixedSize()
    }

    private var foreground: Color {
        switch kind {
        case .secondary: NC.primary
        case .primary: .black
        case .accent: .white
        case .danger: PN.Palette.error
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .secondary: Capsule().fill(Color.white.opacity(0.1)).overlay(Capsule().strokeBorder(NC.hairline))
        case .primary: Capsule().fill(.white)
        case .accent: Capsule().fill(accent)
        case .danger: Capsule().strokeBorder(PN.Palette.error.opacity(0.7), lineWidth: 1)
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A keycap label (⌃ ⌥ N).
struct Keycap: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(NC.primary)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NC.hairline))
    }
}

/// A whole shortcut in one keycap (⌃⌥N), as in the Figma shortcut rows.
struct Keycaps: View {
    let caps: [String]
    var body: some View { Keycap(text: caps.joined(separator: caps.contains { $0.count > 1 && $0 != "Space" } ? " " : "")) }
}

/// Destructive confirmation: the destructive button sits on the right of the dialog.
struct ConfirmButton: View {
    let title: String
    var symbol: String? = nil
    var kind: PillButton.Kind = .secondary
    let question: String
    let message: String
    let confirm: String
    let action: () -> Void
    @State private var asking = false

    var body: some View {
        PillButton(title: title, symbol: symbol, kind: kind) { asking = true }
            .confirmationDialog(question, isPresented: $asking) {
                Button("Cancel", role: .cancel) {}
                Button(confirm, role: .destructive, action: action)
            } message: { Text(message) }
    }
}

// MARK: Choice card

/// A picture card with a radio, for Style and Motion (Figma › ChoiceCard).
struct ChoiceCard<Thumb: View>: View {
    let title: String
    let blurb: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var thumb: Thumb
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                thumb
                    .frame(height: 76)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                        Text(blurb).font(.system(size: 11)).foregroundStyle(NC.secondary).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    ZStack {
                        Circle().strokeBorder(selected ? accent : Color.white.opacity(0.3), lineWidth: 1.5)
                        if selected {
                            Circle().fill(accent)
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 18, height: 18)
                }
                .padding(.horizontal, 4)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? accent : NC.hairline, lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: Foldable card

/// A card whose header row opens its options (chevron), with an optional main switch.
struct FoldCard<Trailing: View, Content: View>: View {
    @Environment(SettingsModel.self) private var model
    let card: SettingsCard
    let id: String
    var icon: AnyView?
    var canOpen = true
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        let open = canOpen && model.isExpanded(card)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                SRow(id, icon: icon) {
                    HStack(spacing: 10) {
                        trailing
                        if canOpen {
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NC.secondary)
                                .rotationEffect(.degrees(open ? 90 : 0))
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if canOpen { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { model.toggle(card) } } }
            .accessibilityAction(named: open ? "Close" : "Open") { model.toggle(card) }
            if open {
                Rectangle().fill(NC.divider).frame(height: 1)
                Rows { content }
                    .padding(.leading, icon == nil ? 0 : 40)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
        .clipped()
    }
}

// MARK: Layout

/// Wraps chips onto new lines (Who goes first).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += lineH + spacing; lineH = 0 }
            x += size.width + spacing
            lineH = max(lineH, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(maxX, width), height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += lineH + spacing; lineH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineH = max(lineH, size.height)
        }
    }
}

// MARK: App mark

struct AppMark: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.18), Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) {
                Capsule().fill(.black).frame(width: 18, height: 6).padding(.top, 8)
                    .overlay(alignment: .trailing) { Circle().fill(NC.brand).frame(width: 3.5, height: 3.5).padding(.trailing, 2).padding(.top, 8) }
            }
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(NC.hairline))
    }
}
