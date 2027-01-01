import AppKit
import ApplicationServices
import SwiftUI
import PNCore
import PNDesign

/// Puts an island on each chosen display and keeps it there; turns pointer movement and trackpad
/// gestures into hover, pre-pulse, open and close; keeps clicks outside the shape passing through
/// (FEATURES F1, F23, F29, F30).
@MainActor
public final class IslandController {
    public struct Options: Equatable, Sendable {
        public var display: DisplayChoice = .builtIn
        public var noNotch: NoNotchBehavior = .pill
        public var hideInFullScreen = false
        public var openTrigger: OpenTrigger = .hover
        /// A hover shows the strip first (a click opens the rest), or opens the island at once.
        public var hoverShows: HoverShows = .strip
        public var hoverDelay: Duration = .milliseconds(150)
        public var closeDelay: Duration = .milliseconds(400)
        public var prePulse = true
        public var openPeekOnHover = true
        public var swipeToOpenClose = true
        public var swipeSideways = true
        public var twoFingerQuickMenu = true
        /// A mouse wheel (not the trackpad, whose swipes open and close) over the island changes the volume.
        public var scrollForVolume = false
        /// Esc closes the open island even when it doesn't have the keyboard. Needs Accessibility
        /// (macOS only shares other apps' keystrokes with trusted apps); in Keyboard Mode Esc always works.
        public var escCloses = true
        /// Privacy › Keep the island out of screen shares and recordings.
        public var hideFromCaptures = true
        public init() {}
    }

    /// What a sideways swipe on a peek means is up to the module that owns it (F23):
    /// next/previous track on media, next waiting session on agents.
    public static let swipeNextAction = ActivityAction(id: "gesture.next", title: "Next")
    public static let swipePreviousAction = ActivityAction(id: "gesture.previous", title: "Previous")

    public let store: NotchStateStore
    public let shared: IslandShared
    public private(set) var options: Options
    /// Builds the quick menu (F29) on right-click / two-finger click. Set by the app.
    public var quickMenu: (@MainActor () -> NSMenu)?
    /// Mouse-wheel volume: +1 up, -1 down (Controls › More gestures). Set by the app.
    public var onVolumeScroll: (@MainActor (Int) -> Void)?
    private var wheelAccumulator: CGFloat = 0

    struct Island {
        var screen: NSScreen
        var geometry: NotchGeometry
        let panel: IslandPanel
        let model: IslandViewModel
        let sensor: HoverSensor
    }
    /// Reads the pointer ~30×/s while the island shows something (see HoverSensor for why).
    private var pollTask: Task<Void, Never>?
    private var islands: [CGDirectDisplayID: Island] = [:]
    private var activeDisplay: CGDirectDisplayID?
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var hoverTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    /// Keyboard Mode (F27).
    public private(set) var keyboardMode = false
    /// Keys the shell doesn't use (agent approvals, queue navigation); return true when handled.
    public var keyHandler: ((NSEvent) -> Bool)?
    private var keyMonitor: Any?
    private var resignObserver: (any NSObjectProtocol)?
    private var hoveredDisplay: CGDirectDisplayID?
    private var gestures = GestureRecognizer()
    #if DEBUG
    private var debugMoveCount = 0
    #endif

    public init(store: NotchStateStore, shared: IslandShared = IslandShared(), options: Options = .init()) {
        self.store = store
        self.shared = shared
        self.options = options
    }

    // MARK: Lifecycle

    public func start() {
        shared.requestKeyboard = { [weak self] in self?.setKeyboardMode(true) }
        shared.onBubbleTap = { [weak self] activity in self?.bubbleTapped(activity) }
        rebuild()
        observePresentation()
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { $0.rebuild() }
        let ws = NSWorkspace.shared.notificationCenter
        observe(ws, NSWorkspace.activeSpaceDidChangeNotification) { $0.updateFullScreen() }
        observe(ws, NSWorkspace.didActivateApplicationNotification) { $0.updateFullScreen() }
        // Global mouse-moved monitoring needs no permission (only key monitoring does).
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                #if DEBUG
                self?.debugMoveCount += 1
                if let n = self?.debugMoveCount, n % 25 == 1 { Log.shell.debug("global mouse-moved #\(n) at \(NSEvent.mouseLocation.debugDescription, privacy: .public)") }
                #endif
                self?.pointerMoved()
            }
        }) { monitors.append(g) } else { Log.shell.error("Global mouse monitor could not be installed") }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return e
        }) { monitors.append(l) }
    }

    public func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
        pollTask?.cancel()
        islands.values.forEach { $0.panel.orderOut(nil); $0.sensor.orderOut(nil) }
        islands.removeAll()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ run: @escaping @MainActor (IslandController) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { run(self) } }
        }
        observers.append((center, token))
    }

    public func update(_ newOptions: Options) {
        let needsRebuild = newOptions.display != options.display || newOptions.noNotch != options.noNotch
        options = newOptions
        if needsRebuild { rebuild() }
        updateFullScreen()
        updateEscMonitor()
        applySharing()
    }

    // MARK: Displays

    /// Screens to show the island on, for the current display setting (F1 Display selection).
    public func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        let chosen: [NSScreen]
        switch options.display {
        case .builtIn: chosen = [NSScreen.builtIn.flatMap { $0.hasNotch ? $0 : nil } ?? screens.first].compactMap { $0 }
        case .main: chosen = [screens.first].compactMap { $0 } // the screen with the menu bar
        case .all: chosen = screens
        case .withPointer: chosen = [screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? screens.first].compactMap { $0 }
        }
        return chosen.filter { $0.hasNotch || options.noNotch == .pill }
    }

    private func rebuild() {
        var next: [CGDirectDisplayID: Island] = [:]
        for screen in targetScreens() {
            guard let id = screen.displayID else { continue }
            let g = NotchGeometry(screen: screen)
            let layout = IslandLayout(notchSize: g.notchSize, kind: g.kind)
            let frame = g.panelFrame(maxSize: layout.panelSize)
            if var existing = islands[id] {
                existing.screen = screen
                existing.geometry = g
                existing.model.layout = layout
                existing.panel.setFrame(frame, display: true)
                existing.sensor.setFrame(g.notchRect, display: false)
                next[id] = existing
            } else {
                let model = IslandViewModel(layout: layout, shared: shared)
                let panel = IslandPanel(contentRect: frame)
                let host = IslandHostingView(rootView: IslandView(store: store, model: model))
                host.controller = self
                host.displayID = id
                panel.contentView = host
                let sensor = HoverSensor(frame: g.notchRect)
                sensor.onEnter = { [weak self] in MainActor.assumeIsolated { self?.pointerMoved(); self?.startPolling() } }
                sensor.onExit = { [weak self] in MainActor.assumeIsolated { self?.pointerMoved() } }
                sensor.onClick = { [weak self] in MainActor.assumeIsolated { self?.clicked(on: id) } }
                sensor.onScroll = { [weak self] e in MainActor.assumeIsolated { self?.scrolled(e, on: id, overTabBar: false) } }
                sensor.onRightClick = { [weak self] e, v in MainActor.assumeIsolated { self?.rightClicked(e, in: v) } }
                next[id] = Island(screen: screen, geometry: g, panel: panel, model: model, sensor: sensor)
            }
            next[id]?.panel.orderFrontRegardless()
            Log.shell.info("Island on \(screen.localizedName, privacy: .public) kind=\(g.kind.rawValue, privacy: .public)")
        }
        for (id, old) in islands where next[id] == nil { old.panel.orderOut(nil); old.sensor.orderOut(nil) }
        islands = next
        applySharing()
        updateSensors()
        if let a = activeDisplay, islands[a] == nil { activeDisplay = nil }
        refreshActive()
        updateFullScreen()
    }

    /// Screen shares, recordings and screenshots skip the island unless the user lets them in
    /// (`-PNAllowCapture YES` debug launches always let them in).
    private func applySharing() {
        let allow = !options.hideFromCaptures || UserDefaults.standard.bool(forKey: "PNAllowCapture")
        for island in islands.values { island.panel.sharingType = allow ? .readOnly : .none }
    }

    private func updateFullScreen() {
        for island in islands.values {
            let hide = options.hideInFullScreen && FullScreenDetector.isFullScreen(on: island.screen)
            if island.model.hiddenForFullScreen != hide { island.model.hiddenForFullScreen = hide }
        }
        updateSensors()
    }

    /// The sensor is shown only while the island is idle and visible: a hidden idle pill must not
    /// catch clicks meant for the app below it.
    private func updateSensors() {
        for island in islands.values {
            let idle = island.model.presentation(store) == .idle
            let visibleIdle = island.geometry.kind == .notch || shared.showIdlePill || !store.resolution.dots.isEmpty
            if idle && visibleIdle && !island.model.hiddenForFullScreen {
                island.sensor.orderFrontRegardless()
            } else {
                island.sensor.orderOut(nil)
            }
        }
    }

    /// Keeps the hover state right while the island isn't idle, then stops (idle costs nothing).
    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self else { return }
                self.pointerMoved()
                // The song ended and there's no usage left: nothing to show.
                if self.store.isStripShown, self.shared.strip?.isAvailable() != true { self.setStrip(false) }
                let busy = self.hoveredDisplay != nil || self.islands.values.contains { $0.model.presentation(self.store) != .idle }
                if !busy { break }
            }
            self?.pollTask = nil
        }
    }

    /// Re-runs whenever what the island shows changes.
    private func observePresentation() {
        withObservationTracking {
            _ = store.presentation
            _ = store.resolution.dots.count
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.updateSensors()
                if self.store.presentation != .idle { self.startPolling() }
                self.observePresentation()
            }
        }
    }

    private func refreshActive() {
        let active = activeDisplay ?? islands.keys.sorted().first
        for (id, island) in islands { island.model.isActiveDisplay = id == active }
    }

    // MARK: Pointer

    func interactiveRect(_ island: Island) -> CGRect {
        guard !island.model.hiddenForFullScreen else { return .zero }
        return island.model.effectiveLayout.interactiveRect(for: island.model.presentation(store),
                                                            prePulse: island.model.sizePrePulse, in: island.geometry)
    }

    /// The second activity, when the pointer is on its bubble.
    private func companionUnderPointer(on id: CGDirectDisplayID) -> Activity? {
        guard let island = islands[id], let bubble = bubbleRect(island), bubble.contains(NSEvent.mouseLocation) else { return nil }
        return island.model.companion(store)
    }

    /// Where the second activity's bubble is, while it shows.
    private func bubbleRect(_ island: Island) -> CGRect? {
        guard island.model.companion(store) != nil else { return nil }
        return island.model.effectiveLayout.bubbleRect(in: island.geometry).insetBy(dx: -1, dy: -1)
    }

    /// Click on the second activity's bubble: open the island on its own module.
    func bubbleTapped(_ activity: Activity) {
        open(on: activity)
    }

    /// Opens the island on an activity's own module (Claude → Agents on that session, music →
    /// Media…) instead of Home, so hovering what's live shows more of it.
    func open(on activity: Activity, display: CGDirectDisplayID? = nil) {
        setExpanded(true, on: display)
        shared.select(shared.moduleID(for: activity.category))
        shared.onOpenActivity?(activity)
    }

    /// What the island is showing right now (compact wings or a peek), if anything: opening goes to
    /// its module. Nothing live → the usual landing module.
    private func liveActivity(on id: CGDirectDisplayID) -> Activity? {
        guard let island = islands[id], !store.isExpandedByUser, !island.model.hiddenForFullScreen else { return nil }
        switch island.model.presentation(store) {
        case .compact, .peek: return store.resolution.peekOwner
        case .idle, .strip, .expanded: return nil
        }
    }

    private func pointerMoved() {
        let p = NSEvent.mouseLocation
        var over: CGDirectDisplayID?
        for (id, island) in islands {
            let rect = interactiveRect(island)
            // Leaving the expanded island allows an 8 pt margin (F1 Collapse).
            let open = [.expanded, .strip].contains(island.model.presentation(store))
            let margin: CGFloat = open ? 8 : 1
            let onBubble = bubbleRect(island)?.contains(p) ?? false
            let inside = onBubble || rect.insetBy(dx: -margin, dy: -margin).contains(p)
            // Click-through: only the visible shape takes mouse events (F1, PRD §7 Menu bar safety).
            island.panel.ignoresMouseEvents = !(onBubble || rect.insetBy(dx: -1, dy: -1).contains(p))
            if inside { over = id }
        }
        guard over != hoveredDisplay else { return }
        Log.shell.debug("Pointer \(over == nil ? "left" : "entered", privacy: .public) the island at \(p.debugDescription, privacy: .public)")
        let previous = hoveredDisplay
        hoveredDisplay = over

        if let id = over, let island = islands[id] {
            closeTask?.cancel()
            let base = store.basePresentation
            if options.prePulse && ![.expanded, .strip].contains(island.model.presentation(store)) { island.model.prePulse = true }
            guard options.openTrigger == .hover, !(base == .peek && !options.openPeekOnHover) else { return }
            // A peek with buttons (Allow/Deny, Turn on, Open…) stays put under the pointer, so the
            // buttons don't get swapped for the open island just as they're about to be clicked.
            if base == .peek, store.resolution.peekOwner?.actions.isEmpty == false { return }
            hoverTask?.cancel()
            let delay = options.hoverDelay
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.hoveredDisplay == id else { return }
                if self.canShowStrip {
                    self.setStrip(true, on: id)
                    return
                }
                // Over the second activity's bubble: open on its module instead.
                if let companion = self.companionUnderPointer(on: id) {
                    self.open(on: companion, display: id)
                } else if let live = self.liveActivity(on: id) {
                    self.open(on: live, display: id)
                } else {
                    self.setExpanded(true, on: id)
                }
            }
        } else {
            hoverTask?.cancel()
            if let previous { islands[previous]?.model.prePulse = false }
            guard store.isExpandedByUser || store.isStripShown, !keyboardMode else { return }
            let delay = options.closeDelay
            closeTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.hoveredDisplay == nil else { return }
                self.setStrip(false)
                self.setExpanded(false)
            }
        }
    }

    /// A hover shows the strip when it has something to say and nothing more pressing is up: volume,
    /// battery and banners keep opening the way they did.
    private var canShowStrip: Bool {
        guard options.hoverShows == .strip, !store.isExpandedByUser, store.basePresentation != .peek,
              shared.strip?.isAvailable() == true else { return false }
        // Charging sits there for hours, so it mustn't take the strip away.
        if store.resolution.peekOwner?.stepsAside(at: Date()) == true { return true }
        switch store.resolution.peekOwner?.category {
        case nil, .music, .agents, .commands: return true
        case .batteryAndHUDs, .calendar, .devices: return false
        }
    }

    /// Shows or hides the hover strip.
    public func setStrip(_ shown: Bool, on display: CGDirectDisplayID? = nil) {
        guard store.isStripShown != shown, !(shown && store.isExpandedByUser) else { return }
        if shown {
            activeDisplay = display ?? hoveredDisplay ?? activeDisplay
            refreshActive()
            islands.values.forEach { $0.model.prePulse = false }
        }
        store.isStripShown = shown
        hoveredDisplay = nil // the shape changed size; see setExpanded
        pointerMoved()
    }

    /// Opens the island on one module (a click on a part of the strip).
    public func open(module id: String) {
        setExpanded(true)
        shared.select(id)
    }

    /// Opens or closes the island. Opening lands on the most relevant module (F30).
    public func setExpanded(_ expanded: Bool, on display: CGDirectDisplayID? = nil) {
        if expanded {
            activeDisplay = display ?? hoveredDisplay ?? activeDisplay
            refreshActive()
        }
        guard store.isExpandedByUser != expanded else { return }
        islands.values.forEach { $0.model.prePulse = false }
        if expanded { shared.select(shared.landingModule(store: store)) }
        store.isExpandedByUser = expanded
        store.isStripShown = false
        updateEscMonitor()
        // The shape changed size; re-check whether the pointer is still over it.
        hoveredDisplay = nil
        pointerMoved()
    }

    public var isExpanded: Bool { store.isExpandedByUser }

    private var sizePreviewTask: Task<Void, Never>?

    /// Look › Size changed: show the real island at its new size for a moment. Keeps it open while
    /// the slider moves, and leaves it alone if the user had it open or moves the pointer onto it.
    public func previewSize() {
        guard sizePreviewTask != nil || !store.isExpandedByUser else { return }
        setExpanded(true)
        sizePreviewTask?.cancel()
        sizePreviewTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self else { return }
            self.sizePreviewTask = nil
            if self.hoveredDisplay == nil, !self.keyboardMode { self.setExpanded(false) }
        }
    }

    private var escMonitor: Any?

    /// A global Esc watcher, only while the island is open (and only if macOS lets us see keys).
    private func updateEscMonitor() {
        let want = store.isExpandedByUser && options.escCloses && AXIsProcessTrusted()
        if want, escMonitor == nil {
            escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard e.keyCode == 53 else { return }
                MainActor.assumeIsolated {
                    guard let self, !self.keyboardMode else { return }
                    self.setExpanded(false)
                }
            }
        } else if !want, let m = escMonitor {
            NSEvent.removeMonitor(m)
            escMonitor = nil
        }
    }

    // MARK: Keyboard Mode (F27)

    /// Makes the island's panel key so it takes keystrokes, without activating the app (the panel
    /// is non-activating). Esc, or clicking another app, gives the keyboard back.
    private var previousApp: NSRunningApplication?

    public func setKeyboardMode(_ on: Bool) {
        guard on != keyboardMode else { return }
        keyboardMode = on
        shared.keyboardMode = on
        if on {
            setExpanded(true)
            closeTask?.cancel()
            guard let island = islands[activeDisplay ?? 0] ?? islands.values.first else { return }
            // Remember who had the keyboard, to hand it back on exit (F27).
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
            island.panel.allowKey = true
            island.panel.ignoresMouseEvents = false
            island.panel.makeKey()
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                nonisolated(unsafe) let event = e
                let handled = MainActor.assumeIsolated { self?.handleKey(event) == true }
                return handled ? nil : e
            }
            resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: island.panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setKeyboardMode(false) }
            }
        } else {
            if let m = keyMonitor { NSEvent.removeMonitor(m) }
            keyMonitor = nil
            if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
            resignObserver = nil
            var hadKey = false
            for i in islands.values {
                i.panel.allowKey = false
                if i.panel.isKeyWindow { hadKey = true; i.panel.resignKey() }
            }
            setExpanded(false)
            // Esc / an action ended it while the island still had the keys: give them back to the
            // app the user was in. If they clicked another app instead, that app already has them.
            if hadKey, let app = previousApp, !app.isTerminated,
               NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier || NSApp.isActive {
                app.activate()
            }
            previousApp = nil
        }
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        let editing = (islands.values.first { $0.panel.isKeyWindow }?.panel.firstResponder) is NSText
        let cmd = e.modifierFlags.contains(.command)
        switch e.keyCode {
        case 53: setKeyboardMode(false); return true // Esc
        case 123 where !editing: shared.selectAdjacent(-1); return true // ←
        case 124 where !editing: shared.selectAdjacent(1); return true // →
        default: break
        }
        if editing && !cmd { return false }
        if !editing, !cmd, let c = e.charactersIgnoringModifiers, let n = Int(c), (1...5).contains(n), !e.modifierFlags.contains(.control) {
            let tabs = shared.tabModules
            if n <= tabs.count { shared.select(tabs[n - 1].id) }
            return true
        }
        return keyHandler?(e) ?? false
    }

    // MARK: Events from the panel

    var actionSerial: Int { store.actionSerial }

    func clicked(on display: CGDirectDisplayID) {
        if store.isExpandedByUser {
            if options.openTrigger == .click { setExpanded(false) }
        } else if store.presentation == .strip, let strip = shared.strip {
            strip.open()
        } else if let companion = companionUnderPointer(on: display) {
            open(on: companion, display: display)
        } else if let live = liveActivity(on: display) {
            open(on: live, display: display)
        } else {
            setExpanded(true, on: display)
        }
    }

    func scrolled(_ event: NSEvent, on display: CGDirectDisplayID, overTabBar: Bool) {
        // A notched mouse wheel: no phases and no precise deltas. Trackpads and Magic Mouse keep swiping.
        if options.scrollForVolume, !event.hasPreciseScrollingDeltas, event.phase == [], event.momentumPhase == [] {
            wheelAccumulator += event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
            while abs(wheelAccumulator) >= 1 {
                let step = wheelAccumulator > 0 ? 1 : -1
                wheelAccumulator -= CGFloat(step)
                onVolumeScroll?(step)
            }
            return
        }
        let phase: GestureRecognizer.Phase =
            event.momentumPhase != [] ? .momentum :
            event.phase.contains(.began) ? .began :
            event.phase.contains(.changed) ? .changed :
            event.phase.contains(.ended) ? .ended :
            event.phase.contains(.cancelled) ? .cancelled : .none
        guard let action = gestures.feed(phase: phase, dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                         invertedFromDevice: event.isDirectionInvertedFromDevice) else { return }
        handle(action, on: display, overTabBar: overTabBar)
    }

    func handle(_ action: GestureRecognizer.Action, on display: CGDirectDisplayID, overTabBar: Bool) {
        let expanded = store.isExpandedByUser
        switch action {
        case .swipeDown where options.swipeToOpenClose && !expanded:
            setExpanded(true, on: display)
        case .swipeUp where options.swipeToOpenClose:
            if expanded { setExpanded(false) } else if store.presentation == .strip { setStrip(false) } else { store.dismissPeek() }
        case .swipeLeft, .swipeRight:
            let step = action == .swipeRight ? 1 : -1
            if expanded {
                shared.selectAdjacent(step) // tab bar or island: switch modules
            } else if options.swipeSideways, let owner = store.resolution.peekOwner {
                store.perform(step > 0 ? Self.swipeNextAction : Self.swipePreviousAction, on: owner)
            }
        default:
            break
        }
    }

    func rightClicked(_ event: NSEvent, in view: NSView) {
        guard options.twoFingerQuickMenu || event.type == .rightMouseDown, let menu = quickMenu?() else { return }
        // A context menu on a non-activating panel never activates PulseNotch (F29).
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    // MARK: Test hooks

    /// The rects currently accepting the mouse, for the focus/click-through checks.
    public var interactiveRects: [CGRect] { islands.values.map(interactiveRect) }
}

/// Hosts the island and forwards clicks, scrolls and right-clicks to the controller.
final class IslandHostingView: NSHostingView<IslandView> {
    weak var controller: IslandController?
    var displayID: CGDirectDisplayID = 0

    required init(rootView: IslandView) {
        super.init(rootView: rootView)
        sizingOptions = []
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func overTabBar(_ event: NSEvent) -> Bool {
        // The tab bar is the strip below the island when expanded.
        let p = convert(event.locationInWindow, from: nil)
        guard let controller, controller.isExpanded else { return false }
        let fromTop = bounds.height - p.y
        let islandHeight = rootView.model.effectiveLayout.expandedHeight + (rootView.model.layout.kind == .pill ? IslandLayout.pillTopInset : 0)
        return fromTop > islandHeight
    }

    private var serialAtDown = 0

    override func mouseDown(with event: NSEvent) {
        serialAtDown = controller?.actionSerial ?? 0
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        // SwiftUI buttons fire on mouse-up. Opening on mouse-down swapped a peek's buttons out
        // before they could fire, so the island opens here, a tick later, and only if no button
        // inside handled the click.
        let before = serialAtDown
        DispatchQueue.main.async { [weak self] in
            guard let self, let controller = self.controller, !controller.isExpanded,
                  controller.actionSerial == before else { return }
            controller.clicked(on: self.displayID)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        controller?.scrolled(event, on: displayID, overTabBar: overTabBar(event))
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.rightClicked(event, in: self)
    }
}

extension NSScreen {
    public var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
