import SwiftUI
import AppKit
import PNCore
import PNDesign

/// The Settings window (Figma › Settings v2): 760 pt wide, always dark like the island, with the
/// notch-style tab bar in the title bar. Resizable taller.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    public let model = SettingsModel()
    public let context: SettingsContext
    private let store: SettingsStore
    private var window: NSWindow?

    public init(store: SettingsStore, context: SettingsContext) {
        self.store = store
        self.context = context
    }

    public var isVisible: Bool { window?.isVisible ?? false }

    /// The window's content, for previews and design checks.
    public static func rootView(store: SettingsStore, model: SettingsModel, context: SettingsContext) -> some View {
        SettingsRootView().environment(store).environment(model).environment(context)
    }

    public func show(_ link: SettingsDeepLink? = nil) {
        if window == nil { makeWindow() }
        if let link { model.open(link) }
        context.refreshAgents()
        context.refreshMusicSources()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        Task { @MainActor [weak self] in self?.window?.makeFirstResponder(nil) }
    }

    private func makeWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 680),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "PulseNotch Settings"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        // Never "move by background": clicks on the tab bar, cards and the search dimmer were taken as
        // window drags. The window moves by its top edge, like any title bar.
        w.isMovableByWindowBackground = false
        w.backgroundColor = NSColor(red: 0.04, green: 0.04, blue: 0.043, alpha: 1)
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentMinSize = NSSize(width: 760, height: 540)
        w.contentMaxSize = NSSize(width: 760, height: 4000)
        w.delegate = self
        w.setFrameAutosaveName("PulseNotchSettingsV2")
        w.contentView = NSHostingView(rootView: Self.rootView(store: store, model: model, context: context))
        if !w.setFrameUsingName("PulseNotchSettingsV2") { w.center() }
        window = w
        placeTrafficLights()
    }

    /// Lowers the traffic lights a little so they sit level with the tab bar (Figma Settings v2).
    /// They stay inside their own title-bar strip, so they keep working. macOS puts them back on
    /// resize, so this runs again then.
    private func placeTrafficLights() {
        guard let w = window else { return }
        let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for (i, kind) in kinds.enumerated() {
            guard let b = w.standardWindowButton(kind), let strip = b.superview else { continue }
            let y = strip.isFlipped ? 8 : strip.bounds.height - 8 - b.frame.height
            b.setFrameOrigin(NSPoint(x: 16 + CGFloat(i) * 20, y: max(0, y)))
        }
    }

    public func windowDidResize(_ notification: Notification) { placeTrafficLights() }
    public func windowDidBecomeKey(_ notification: Notification) { placeTrafficLights() }
    public func windowDidExitFullScreen(_ notification: Notification) { placeTrafficLights() }

    public func windowWillClose(_ notification: Notification) {
        context.setShortcutsSuspended(false)
        model.searchOpen = false
    }
}

// MARK: Root

struct SettingsRootView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(SettingsModel.self) private var model

    var body: some View {
        ZStack(alignment: .top) {
            backdrop
            // The title bar is a top safe-area inset, not a sibling above the page: a SwiftUI ScrollView
            // on macOS stretches its scroll view under the title bar, and a plain sibling there never
            // got the clicks (the tabs looked right but did nothing).
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { TitleBar().frame(height: 46) }
                .blur(radius: model.searchOpen ? 6 : 0)
                .allowsHitTesting(!model.searchOpen)

            if model.searchOpen {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { model.searchOpen = false }
                    .transition(.opacity)
                SearchPalette()
                    .padding(.top, 70)
                    .transition(.scale(scale: 0.97, anchor: .top).combined(with: .opacity))
            }

            ToastView()
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 18)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 760, minHeight: 540)
        .environment(\.settingsAccent, AccentSwatch.color(store[Settings.accent]))
        .tint(AccentSwatch.color(store[Settings.accent]))
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: model.searchOpen)
        .background {
            // Keyboard: ⌘F search, ⌘[ / ⌘] history, ⌘1–⌘6 tabs.
            Button("") { model.searchOpen = true }.keyboardShortcut("f", modifiers: .command).hidden()
            Button("") { model.goBack() }.keyboardShortcut("[", modifiers: .command).hidden()
            Button("") { model.goForward() }.keyboardShortcut("]", modifiers: .command).hidden()
            ForEach(Array(SettingsTab.allCases.enumerated()), id: \.element) { i, t in
                Button("") { model.show(t) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command).hidden()
            }
        }
    }

    private var backdrop: some View {
        NC.window
            .overlay(alignment: .top) {
                // A faint violet glow under the tab bar, like light from the island.
                RadialGradient(colors: [NC.brand.opacity(0.12), .clear], center: .top, startRadius: 0, endRadius: 360)
                    .frame(height: 320)
                    .allowsHitTesting(false)
            }
            .ignoresSafeArea()
    }

    @ViewBuilder private var content: some View {
        Group {
            switch model.tab {
            case .home: HomeTab()
            case .look: LookTab()
            case .activities: ActivitiesTab()
            case .agents: AgentsTab()
            case .controls: ControlsTab()
            case .privacy: PrivacyTab()
            }
        }
        .id(model.tab)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.15), value: model.tab)
    }
}

// MARK: Title bar


/// Traffic lights (drawn by macOS) · notch-style tab bar · search.
struct TitleBar: View {
    @Environment(SettingsModel.self) private var model

    var body: some View {
        ZStack {
            TabBar()
            HStack {
                Spacer()
                Button { model.searchOpen = true } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.08)).overlay(Circle().strokeBorder(NC.hairline)))
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .help("Search settings (⌘F)")
                .accessibilityLabel("Search settings")
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 2)
    }
}

/// The island's tab bar: the selected tab is a lighter pill with its name; the others are icons.
struct TabBar: View {
    @Environment(SettingsModel.self) private var model
    @Namespace private var ns
    @State private var hovered: SettingsTab?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases, id: \.self) { t in
                let on = model.tab == t
                Button { withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { model.show(t) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: t.symbol).font(.system(size: 13, weight: .semibold))
                        if on { Text(t.title).font(.system(size: 12, weight: .semibold)).fixedSize() }
                    }
                    .foregroundStyle(on ? NC.primary : hovered == t ? NC.primary.opacity(0.85) : NC.secondary)
                    .padding(.horizontal, on ? 13 : 10).frame(height: 30)
                    .background {
                        if on { Capsule().fill(Color.white.opacity(0.14)).matchedGeometryEffect(id: "tab", in: ns) }
                        else if hovered == t { Capsule().fill(Color.white.opacity(0.05)) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? t : (hovered == t ? nil : hovered) }
                .help("\(t.title) (⌘\(SettingsTab.allCases.firstIndex(of: t)! + 1))")
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color(white: 0.11)).overlay(Capsule().strokeBorder(Color.white.opacity(0.1))))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

// MARK: Search palette

struct SearchPalette: View {
    @Environment(SettingsModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        let results = model.results
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(NC.secondary)
                TextField("Search settings", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
                    .focused($focused)
                    .onSubmit { model.openFirstResult() }
                Keycap(text: "esc")
            }
            .padding(.horizontal, 16).frame(height: 52)

            if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Rectangle().fill(NC.divider).frame(height: 1)
                if results.isEmpty {
                    Text("No settings match “\(model.query)”").font(.system(size: 12)).foregroundStyle(NC.secondary)
                        .padding(16)
                } else {
                    Text("\(results.count) setting\(results.count == 1 ? "" : "s")")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(NC.secondary)
                        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
                    VStack(spacing: 2) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                            resultRow(r, selected: i == model.selection)
                                .onTapGesture { model.openResult(r) }
                                .onHover { if $0 { model.selection = i } }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                HStack {
                    Text("↑ ↓ to move · ↩ to open").font(.system(size: 11)).foregroundStyle(NC.secondary)
                    Spacer()
                    Text("⌘F").font(.system(size: 11)).foregroundStyle(NC.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .frame(width: 520)
        .background(CardBackground(radius: 18, fill: Color(hex: 0x17171A)))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
        .onAppear { focused = true }
        .onKeyPress(.downArrow) { model.moveSelection(1); return .handled }
        .onKeyPress(.upArrow) { model.moveSelection(-1); return .handled }
        .onKeyPress(.escape) { model.searchOpen = false; return .handled }
    }

    private func resultRow(_ r: SettingsRowInfo, selected: Bool) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: r.tab.symbol, tint: r.tab.tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                highlighted(r.label).font(.system(size: 13, weight: .semibold))
                Text(r.breadcrumb).font(.system(size: 11)).foregroundStyle(NC.secondary)
            }
            Spacer()
            if selected { Keycap(text: "↩") }
        }
        .padding(.horizontal, 8).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white.opacity(0.08) : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// The label with the query's words in the accent colour.
    private func highlighted(_ label: String) -> Text {
        let words = model.query.lowercased().split(separator: " ").map(String.init)
        var out = AttributedString(label)
        out.foregroundColor = NC.primary
        let lower = label.lowercased()
        for w in words where !w.isEmpty {
            var from = lower.startIndex
            while let r = lower.range(of: w, range: from..<lower.endIndex) {
                if let a = Range(NSRange(r, in: label), in: out) { out[a].foregroundColor = NC.brand }
                from = r.upperBound
            }
        }
        return Text(out)
    }
}

// MARK: Toast

/// "✓ Saved · Glass style   Undo" after a change.
struct ToastView: View {
    @Environment(SettingsModel.self) private var model
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        Group {
            if let t = model.toast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(PN.Palette.done)
                    Text("Saved").font(.system(size: 12, weight: .semibold)).foregroundStyle(NC.primary)
                    Text("·").foregroundStyle(NC.secondary)
                    Text(t.text).font(.system(size: 12)).foregroundStyle(NC.secondary).lineLimit(1)
                    if model.canUndo {
                        Button("Undo") { model.undoLast() }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                            .padding(.leading, 4)
                    }
                }
                .padding(.horizontal, 14).frame(height: 36)
                .background(Capsule().fill(Color(hex: 0x1C1C1F)).overlay(Capsule().strokeBorder(Color.white.opacity(0.1))))
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .id(t.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.toast)
    }
}
