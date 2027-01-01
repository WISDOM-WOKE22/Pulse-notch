import SwiftUI
import AppKit
import PNCore
import PNDesign

/// The one-time "Set up PulseNotch once" window (Figma › Settings v2 · 10, 10b, 10c).
@MainActor
public final class SetupWindowController: NSObject, NSWindowDelegate {
    public let setup: PermissionSetup
    private(set) var window: NSWindow?

    public init(store: SettingsStore) {
        setup = PermissionSetup(store: store)
    }

    /// Tests: a set-up with fake requests.
    init(setup: PermissionSetup) { self.setup = setup }

    public var isVisible: Bool { window?.isVisible ?? false }

    public func show() {
        setup.refresh()
        if window == nil { makeWindow() }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// The window's content, for previews and design checks.
    /// `idealHeight`: called with the height the content needs without scrolling, whenever it changes.
    public static func rootView(setup: PermissionSetup, idealHeight: @escaping (CGFloat) -> Void = { _ in },
                                close: @escaping () -> Void) -> some View {
        SetupView(setup: setup, close: close, idealHeight: idealHeight)
    }

    private func makeWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Set up PulseNotch"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        // Same rule as Settings: dragging the background would swallow clicks on the buttons.
        w.isMovableByWindowBackground = false
        w.backgroundColor = NSColor(red: 0.04, green: 0.04, blue: 0.043, alpha: 1)
        w.appearance = NSAppearance(named: .darkAqua)
        w.delegate = self
        let host = NSHostingView(rootView: Self.rootView(setup: setup, idealHeight: { [weak self] h in self?.fit(contentHeight: h) }) { [weak w] in w?.close() })
        // The window follows the content (fit), not the other way round.
        host.sizingOptions = []
        w.contentView = host
        w.center()
        window = w
    }

    /// Sizes the window to its content as the rows change (the Accessibility row grows while waiting),
    /// never taller than the screen: past that, the list scrolls and the buttons stay in view.
    func fit(contentHeight: CGFloat) {
        guard let w = window, contentHeight > 0 else { return }
        let visible = (w.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var frame = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 560, height: contentHeight.rounded(.up)))
        frame.size.height = min(frame.height, visible.height - 40)
        // Keep the top edge where it is, then nudge back on screen.
        frame.origin.x = w.frame.minX
        frame.origin.y = w.frame.maxY - frame.height
        if frame.minY < visible.minY + 20 { frame.origin.y = visible.minY + 20 }
        if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        guard abs(frame.height - w.frame.height) > 0.5 || frame.origin != w.frame.origin else { return }
        w.setFrame(frame, display: true, animate: w.isVisible)
    }

    public func windowWillClose(_ notification: Notification) {
        // Closing counts as "Later": it won't open by itself again.
        if setup.phase != .done { setup.finish() }
    }
}

struct SetupView: View {
    let setup: PermissionSetup
    let close: () -> Void
    var idealHeight: (CGFloat) -> Void = { _ in }
    @State private var heights: [String: CGFloat] = [:]

    // Vertical layout: 44 top · header · 18 · list (scrolls if needed) · 18 · footer · 24 bottom.
    private static let chrome: CGFloat = 44 + 18 + 18 + 24

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header.measured("header", into: $heights)
            ScrollView(.vertical) {
                VStack(spacing: 2) {
                    ForEach(setup.kinds) { kind in
                        SetupRow(kind: kind, state: setup.states[kind] ?? .notAsked, active: setup.phase == .running(kind))
                    }
                }
                .padding(6)
                .background(CardBackground())
                .measured("list", into: $heights)
            }
            .scrollIndicators(.automatic)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity, alignment: .top)
            footer.measured("footer", into: $heights)
        }
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(width: 560, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(NC.window)
        // The 44 pt top padding already clears the window buttons; don't add the title bar's inset too.
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: heights) { _, h in
            guard h.count == 3 else { return }
            idealHeight(h.values.reduce(Self.chrome, +))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in setup.refresh() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Capsule().fill(.black).frame(width: 64, height: 20)
                .overlay(Capsule().strokeBorder(NC.hairline))
                .accessibilityHidden(true)
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(NC.primary)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(NC.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var title: String {
        switch setup.phase {
        case .ready: setup.nothingToAsk ? "All set" : "Set up PulseNotch once"
        case .running(.accessibility): "Almost there"
        case .running: "Allowing…"
        case .done: "All set"
        }
    }

    private var subtitle: String {
        switch setup.phase {
        case .ready where !setup.nothingToAsk:
            "Allow these and you're done. macOS asks you to confirm each one, and PulseNotch remembers them from then on, even after updates."
        case .running(.accessibility):
            "Switch on PulseNotch in the System Settings window that just opened. This page moves on by itself."
        case .running:
            "Answer the macOS prompt. The next one follows by itself."
        default:
            "PulseNotch won't ask again. You can change any of these in Settings › Privacy."
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(setup.phase == .done ? "Nothing leaves this Mac." : "Only features that are on are listed. Nothing leaves this Mac.")
                .font(.system(size: 11)).foregroundStyle(NC.secondary.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
            switch setup.phase {
            case .ready where !setup.nothingToAsk:
                PillButton(title: "Later") { setup.finish(); close() }
                SetupPrimaryButton(title: "Allow all") { setup.run() }
            case .running(let kind):
                if kind == .accessibility { PillButton(title: "Skip this one") { setup.skip() } }
                let p = setup.progress
                SetupPrimaryButton(title: "Allowing · \(min(p.done + 1, p.total)) of \(p.total)", busy: true) {}
            default:
                SetupPrimaryButton(title: "Done") { setup.finish(); close() }
            }
        }
    }
}

/// One permission: tile, what it's for, and its state (Figma › PermissionRow).
struct SetupRow: View {
    let kind: PermissionKind
    let state: PermissionState
    let active: Bool

    var body: some View {
        HStack(spacing: 12) {
            tile
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(NC.primary)
                Text(kind.reason).font(.system(size: 11)).foregroundStyle(NC.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if active && kind == .accessibility {
                    Text("System Settings › Privacy & Security › Accessibility › PulseNotch")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(PN.Palette.needsInput)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            chip
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(PN.Palette.needsInput.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PN.Palette.needsInput.opacity(0.45)))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var tile: IconTile {
        switch kind {
        case .accessibility: IconTile(symbol: "accessibility", tint: NC.brand, size: 32)
        case .bluetooth: IconTile(symbol: "dot.radiowaves.left.and.right", tint: Color(hex: 0x0A84FF), size: 32)
        case .downloads: IconTile(symbol: "folder", tint: Color(hex: 0x30D158), size: 32)
        case .calendars: IconTile(symbol: "calendar", tint: Color(hex: 0xFF453A), size: 32)
        case .focus: IconTile(symbol: "moon.fill", tint: NC.brand, size: 32)
        case .automation: IconTile.plain("terminal", size: 32)
        }
    }

    @ViewBuilder private var chip: some View {
        switch state {
        case .allowed: Chip(text: "Allowed", color: PN.Palette.done, dot: true)
        case .waiting: Chip(text: kind == .accessibility ? "Waiting for you" : "Asking…", color: PN.Palette.needsInput, dot: true)
        case .denied: Button { PermissionLinks.open(kind.pane) } label: { Chip(text: "Off · Open", color: PN.Palette.error, dot: true) }
            .buttonStyle(.plain)
        case .whenUsed: Chip(text: "When used", dot: true)
        case .notAsked: Chip(text: "To allow", dot: true)
        }
    }
}

extension PermissionKind {
    var pane: PermissionLinks.Pane {
        switch self {
        case .accessibility: .accessibility
        case .bluetooth: .bluetooth
        case .downloads: .files
        case .calendars: .calendars
        case .focus: .focus
        case .automation: .automation
        }
    }
}

/// The brand-violet button of the set-up window (Figma › Button · Allow all).
struct SetupPrimaryButton: View {
    let title: String
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.mini).tint(.white) }
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).frame(height: 32)
            .background(Capsule().fill(NC.brand))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(busy)
        .fixedSize()
    }
}

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension View {
    /// Records this view's natural height under `key` (for sizing the window to its content).
    func measured(_ key: String, into heights: Binding<[String: CGFloat]>) -> some View {
        fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { Color.clear.preference(key: HeightKey.self, value: $0.size.height) })
            .onPreferenceChange(HeightKey.self) { h in
                MainActor.assumeIsolated { if abs((heights.wrappedValue[key] ?? 0) - h) > 0.5 { heights.wrappedValue[key] = h } }
            }
    }
}
