import AppKit

/// A small invisible window exactly over the hardware notch (or the visible pill) that notices the
/// pointer arriving while the island is idle.
///
/// The global mouse-moved monitor stays as the main signal; this sensor makes hover-to-open
/// independent of it (a tracking area also fires for pointer warps and when another app's
/// monitor-less window sits on top). The notch area is the camera housing with no menu items, so
/// catching the pointer there never blocks a click on anything. Clicks, swipes and right-clicks on
/// the idle notch arrive here too.
final class HoverSensor: NSPanel {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onClick: (() -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onRightClick: ((NSEvent, NSView) -> Void)?

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar + 2 // above the island panel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        sharingType = .none
        ignoresMouseEvents = false
        let view = SensorView(frame: CGRect(origin: .zero, size: frame.size))
        view.sensor = self
        view.autoresizingMask = [.width, .height]
        contentView = view
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class SensorView: NSView {
    weak var sensor: HoverSensor?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { sensor?.onEnter?() }
    override func mouseExited(with event: NSEvent) { sensor?.onExit?() }
    override func mouseDown(with event: NSEvent) { sensor?.onClick?() }
    override func scrollWheel(with event: NSEvent) { sensor?.onScroll?(event) }
    override func rightMouseDown(with event: NSEvent) { sensor?.onRightClick?(event, self) }
}
