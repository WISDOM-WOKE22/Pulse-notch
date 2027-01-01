import SwiftUI
import AppKit
import ServiceManagement
import PNCore
import PNDesign

// MARK: 01 Home

/// Live preview, the four switches people reach for, and what shows in the island.
struct HomeTab: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    @Environment(SettingsContext.self) private var context

    var body: some View {
        SettingsPageScroll {
            hero

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                QuickTile(id: "general.pausedUntil", tile: IconTile(symbol: "pause.fill", tint: PN.Palette.needsInput)) {
                    SMenu(selection: pauseBinding, options: pauseOptions)
                }
                QuickTile(id: "general.presenting", tile: IconTile(symbol: "rectangle.on.rectangle", tint: PN.Palette.running)) {
                    HStack(spacing: 8) {
                        if let s = store[Settings.shortcuts][ShortcutAction.presenting.rawValue] {
                            Keycaps(caps: ShortcutFormat.caps(s)).scaleEffect(0.9)
                        }
                        NSwitch(isOn: store.saving(Settings.presenting, model) { "Presenting mode · \($0 ? "On" : "Off")" }, label: "Presenting mode")
                    }
                }
                QuickTile(id: "general.launchAtLogin", tile: IconTile(symbol: "power", tint: PN.Palette.done)) {
                    NSwitch(isOn: loginBinding, label: "Launch at login")
                }
                QuickTile(id: "general.hideInFullScreen", tile: .plain("arrow.up.left.and.arrow.down.right")) {
                    NSwitch(isOn: store.saving(Settings.hideInFullScreen, model) { "Hide in full-screen apps · \($0 ? "On" : "Off")" },
                            label: "Hide in full-screen apps")
                }
            }

            HStack {
                Text("In your island").font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Spacer()
                Text("Click a tile to open its settings").font(.system(size: 11)).foregroundStyle(NC.secondary)
            }
            .padding(.horizontal, 4).padding(.top, 6)
            .id("activities.disabledCategories")

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(ActivityCategory.tileOrder, id: \.self) { c in
                    CategoryTileCard(category: c, subtitle: subtitle(c))
                }
            }

            FoldCard(card: .display, id: "general.displayCard", icon: AnyView(IconTile.plain("display"))) {
                EmptyView()
            } content: {
                SRow("general.display", detail: "Which screen the island lives on.") {
                    SMenu(selection: store.saving(Settings.display, model) { "Island on \($0 == .builtIn ? "the built-in display" : "\($0)")" }, options: [
                        (.builtIn, "Built-in display"), (.main, "Main display"), (.all, "All displays"), (.withPointer, "Display with the pointer"),
                    ])
                }
                SRow("general.noNotchBehavior") {
                    SPill(key: Settings.noNotchBehavior, options: [(.pill, "Pill"), (.hide, "Hide")], noun: "No notch", compact: true)
                }
                SToggle(Settings.showMenuBarIcon)
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            LiveIslandPreview()
            HStack(spacing: 8) {
                Circle().fill(paused ? PN.Palette.needsInput : PN.Palette.done).frame(width: 8, height: 8)
                Text(statusLine).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Spacer()
                Text(statusDetail).font(.system(size: 11)).foregroundStyle(NC.secondary)
            }
            .padding(.horizontal, 4).padding(.bottom, 2)
        }
        .padding(8)
        .background(CardBackground())
    }

    private var paused: Bool { (store[Settings.pausedUntil] ?? .distantPast) > Date() }

    private var statusLine: String {
        if let until = store[Settings.pausedUntil], until > Date() { return "Paused until \(until.formatted(date: .omitted, time: .shortened))" }
        let live = ActivityCategory.allCases
        let on = live.filter { !store[Settings.disabledCategories].contains($0) }.count
        return on == live.count ? "On · everything shows" : "On · \(on) of \(live.count) kinds show"
    }

    private var statusDetail: String {
        if store[Settings.presenting] { return "Presenting mode hides names and titles" }
        return "Changes show on the real island at once"
    }

    private func subtitle(_ c: ActivityCategory) -> String {
        switch c {
        case .agents:
            let n = context.agents.filter { $0.installed && $0.mode != .off }.count
            return n == 0 ? "None connected yet" : "\(n) connected"
        case .music: return context.musicSources.isEmpty ? "Any app making sound" : context.musicSources.map(\.name).joined(separator: ", ")
        case .devices: return "AirPods and Bluetooth"
        case .batteryAndHUDs: return "Volume, brightness, power"
        case .calendar: return "Next meeting and join"
        case .commands: return "Long builds and tests"
        }
    }

    /// Login item via SMAppService; the setting only changes if macOS accepts it.
    private var loginBinding: Binding<Bool> {
        Binding(get: { store[Settings.launchAtLogin] }, set: { on in
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                store[Settings.launchAtLogin] = on
                model.saved("Launch at login · \(on ? "On" : "Off")")
            } catch {
                store[Settings.launchAtLogin] = SMAppService.mainApp.status == .enabled
            }
        })
    }

    private enum Pause: Hashable { case none, m15, h1, tomorrow, current }

    private var pauseOptions: [(Pause, String)] {
        var o: [(Pause, String)] = [(.none, "Not paused"), (.m15, "15 minutes"), (.h1, "1 hour"), (.tomorrow, "Until tomorrow")]
        if let until = store[Settings.pausedUntil], until > Date() {
            o.insert((.current, "Until \(until.formatted(date: .omitted, time: .shortened))"), at: 0)
        }
        return o
    }

    private var pauseBinding: Binding<Pause> {
        Binding(get: {
            if let until = store[Settings.pausedUntil], until > Date() { return .current }
            return .none
        }, set: { p in
            let now = Date()
            switch p {
            case .none: store[Settings.pausedUntil] = nil; model.saved("Island resumed")
            case .m15: store[Settings.pausedUntil] = now.addingTimeInterval(15 * 60); model.saved("Paused for 15 minutes")
            case .h1: store[Settings.pausedUntil] = now.addingTimeInterval(3600); model.saved("Paused for 1 hour")
            case .tomorrow:
                store[Settings.pausedUntil] = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 8), matchingPolicy: .nextTime)
                model.saved("Paused until tomorrow")
            case .current: break
            }
        })
    }
}

/// A big quick-switch tile (Figma › ToggleTile): icon and control on top, label below.
struct QuickTile<Control: View>: View {
    @Environment(SettingsModel.self) private var model
    let id: String
    let tile: IconTile
    @ViewBuilder var control: Control

    var body: some View {
        let info = SettingsCatalog.row(id)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                tile
                Spacer()
                control
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(info?.label ?? id).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Text(info?.detail ?? "").font(.system(size: 11)).foregroundStyle(NC.secondary).lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
        .overlay(model.flashRow == id ? RoundedRectangle(cornerRadius: 18).strokeBorder(NC.brand, lineWidth: 2) : nil)
        .id(id)
    }
}

/// "In your island": a category with its switch; clicking the tile opens its card in Activities.
struct CategoryTileCard: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    let category: ActivityCategory
    let subtitle: String
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                category.tile
                Spacer()
                NSwitch(isOn: categoryBinding(category, store: store, model: model), label: category.title)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(NC.secondary).lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground(fill: hover ? NC.raised : NC.card))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onHover { hover = $0 }
        .onTapGesture { model.show(category.tab, row: category.rowID) }
        .help("Open \(category.title) settings")
        .accessibilityAction(named: "Open settings") { model.show(category.tab, row: category.rowID) }
    }
}

extension ActivityCategory {
    /// The order of the Home tiles and Activities cards (Figma › Settings v2).
    static let tileOrder: [ActivityCategory] = [.agents, .music, .devices, .batteryAndHUDs, .calendar, .commands]

    var title: String {
        switch self {
        case .agents: "Agents"
        case .commands: "Commands"
        case .music: "Music"
        case .devices: "Devices"
        case .batteryAndHUDs: "Battery & HUDs"
        case .calendar: "Calendar"
        }
    }
    var tab: SettingsTab { self == .agents ? .agents : .activities }
    var rowID: String {
        switch self {
        case .agents: "agents.modes"
        case .commands: "activities.commands"
        case .music: "activities.music"
        case .devices: "activities.devices"
        case .batteryAndHUDs: "activities.battery"
        case .calendar: "activities.calendar"
        }
    }
}

/// On/off for a category (the same switch as the island's quick menu).
@MainActor
func categoryBinding(_ c: ActivityCategory, store: SettingsStore, model: SettingsModel) -> Binding<Bool> {
    Binding(get: { !store[Settings.disabledCategories].contains(c) }, set: { on in
        let old = store[Settings.disabledCategories]
        var set = Set(old)
        if on { set.remove(c) } else { set.insert(c) }
        store[Settings.disabledCategories] = ActivityCategory.allCases.filter(set.contains)
        model.saved("\(c.title) · \(on ? "On" : "Off")") { store[Settings.disabledCategories] = old }
    })
}

// MARK: 02 Look

struct LookTab: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            // The preview stays put while the choices scroll under it.
            VStack(alignment: .leading, spacing: 8) {
                LiveIslandPreview(height: 132)
                HStack {
                    Text("Live preview · changes apply as you pick").font(.system(size: 11)).foregroundStyle(NC.secondary)
                    Spacer()
                    Button("Reset to default", action: resetLook)
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(NC.brand)
                }
                .padding(.horizontal, 4)
            }
            .padding(8)
            .background(CardBackground())
            .frame(width: 640)
            .padding(.top, 6).padding(.bottom, 8)

            SettingsPageScroll {
                Card(title: "Style", detail: SettingsCatalog.row("appearance.islandStyle")?.detail, id: "appearance.islandStyle") {
                    HStack(spacing: 10) {
                        ForEach(IslandStyle.allCases, id: \.self) { s in
                            ChoiceCard(title: s.title, blurb: s.blurb, selected: store[Settings.islandStyle] == s,
                                       action: { store.saving(Settings.islandStyle, model) { "\($0.title) style" }.wrappedValue = s }) {
                                IslandThumb(style: s)
                            }
                        }
                    }
                    .padding(.top, 4).padding(.bottom, 4)
                }

                SizeCard()

                Card(title: "Accent colour", detail: SettingsCatalog.row("appearance.accent")?.detail, id: "appearance.accent") {
                    HStack(spacing: 10) {
                        ForEach(AccentSwatch.order, id: \.self) { a in AccentDot(choice: a) }
                        Text(AccentSwatch.name(store[Settings.accent])).font(.system(size: 11)).foregroundStyle(NC.secondary).padding(.leading, 4)
                        Spacer()
                    }
                    .padding(.vertical, 8)
                }

                Card(title: "Motion", detail: SettingsCatalog.row("appearance.motionStyle")?.detail, id: "appearance.motionStyle") {
                    HStack(spacing: 10) {
                        ForEach(MotionStyle.allCases, id: \.self) { m in
                            ChoiceCard(title: m.title, blurb: m.blurb, selected: store[Settings.motionStyle] == m,
                                       action: { store.saving(Settings.motionStyle, model) { "\($0.title) motion" }.wrappedValue = m }) {
                                IslandThumb(motion: m)
                            }
                        }
                    }
                    .padding(.top, 4).padding(.bottom, 8)
                    .opacity(reduceMotionForced ? 0.45 : 1)
                    SToggle(Settings.followReduceMotion, detail: reduceMotionForced ? "Reduce Motion is on in macOS, so Minimal is used." : nil,
                            icon: AnyView(IconTile.plain("figure.walk.motion")))
                }

                FoldCard(card: .fineTune, id: "appearance.fineTune", icon: AnyView(IconTile.plain("slider.horizontal.3"))) {
                    EmptyView()
                } content: {
                    SliderRow(id: "appearance.cornerRoundness", value: store.binding(Settings.cornerRoundness), range: 0...1,
                              readout: "\(Int(store[Settings.cornerRoundness] * 100)) %", minLabel: "Square", maxLabel: "Round")
                    SliderRow(id: "appearance.textScale", value: store.binding(Settings.textScale), range: 0.9...1.3, step: 0.05,
                              readout: "\(Int(store[Settings.textScale] * 100)) %", minLabel: "Smaller", maxLabel: "Larger")
                    SliderRow(id: "appearance.animationSpeed", value: store.binding(Settings.animationSpeed), range: 0.75...1.5,
                              readout: String(format: "%.2g×", store[Settings.animationSpeed]), minLabel: "Slower", maxLabel: "Faster",
                              dimmed: store[Settings.motionStyle] == .minimal || reduceMotionForced)
                    SToggle(Settings.albumArtGlow)
                    SToggle(Settings.attentionEdgeGlow)
                    SToggle(Settings.islandShadow, id: "appearance.shadow")
                }
            }
        }
    }

    private var reduceMotionForced: Bool {
        store[Settings.followReduceMotion] && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func resetLook() {
        let keys: [any AnySettingResettable] = [
            Settings.islandStyle, Settings.accent, Settings.islandSize, Settings.islandWidth, Settings.islandHeight, Settings.cornerRoundness, Settings.textScale,
            Settings.albumArtGlow, Settings.attentionEdgeGlow, Settings.islandShadow, Settings.motionStyle,
            Settings.animationSpeed, Settings.followReduceMotion,
        ]
        keys.forEach { $0.reset(in: store) }
        model.saved("Look reset to default")
    }
}

/// Look › Size: four ready-made sizes, and sliders that turn the choice into a custom one.
struct SizeCard: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model

    var body: some View {
        let d = store.islandDimensions
        Card(title: store[Settings.islandSize] == .custom ? "Size · Custom" : "Size",
             detail: SettingsCatalog.row("appearance.size")?.detail, id: "appearance.size") {
            HStack(spacing: 10) {
                ForEach([IslandSize.minimal, .compact, .standard, .large], id: \.self) { s in
                    ChoiceCard(title: s.title, blurb: s.blurb, selected: store[Settings.islandSize] == s,
                               action: { store.saving(Settings.islandSize, model) { "\($0.title) size" }.wrappedValue = s }) {
                        SizeThumb(dimensions: s.preset!)
                    }
                }
            }
            .padding(.top, 4).padding(.bottom, 8)
            SliderRow(id: "appearance.width", value: custom(\.width), range: IslandDimensions.widthRange, step: 10,
                      readout: "\(Int(d.width)) pt", minLabel: "Narrow", maxLabel: "Wide")
            SliderRow(id: "appearance.height", value: custom(\.height), range: IslandDimensions.heightRange, step: 0.01,
                      readout: "\(Int((d.height * 100).rounded())) %", minLabel: "Short", maxLabel: "Tall")
        }
    }

    /// Moving a slider starts from the size on screen, so nothing jumps.
    private func custom(_ part: WritableKeyPath<IslandDimensions, Double>) -> Binding<Double> {
        Binding(get: { store.islandDimensions[keyPath: part] }, set: { new in
            var d = store.islandDimensions
            guard abs(d[keyPath: part] - new) > 0.0001 else { return }
            d[keyPath: part] = new
            store[Settings.islandWidth] = d.width
            store[Settings.islandHeight] = d.height
            store[Settings.islandSize] = .custom
        })
    }
}

/// Lets Look reset a mixed list of keys.
protocol AnySettingResettable { @MainActor func reset(in store: SettingsStore) }
extension SettingKey: AnySettingResettable {
    @MainActor func reset(in store: SettingsStore) { store.reset(self) }
}

struct AccentDot: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model
    let choice: AccentChoice

    var body: some View {
        let selected = store[Settings.accent] == choice
        Button { store.saving(Settings.accent, model) { "\(AccentSwatch.name($0)) accent" }.wrappedValue = choice } label: {
            Circle()
                .fill(choice == .multicolor
                      ? AnyShapeStyle(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center))
                      : AnyShapeStyle(AccentSwatch.color(choice)))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(.white.opacity(selected ? 0.95 : 0), lineWidth: 2).padding(-4))
                .padding(4)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .help(AccentSwatch.name(choice) + (choice == .multicolor ? " (follows macOS)" : ""))
        .accessibilityLabel(AccentSwatch.name(choice))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
