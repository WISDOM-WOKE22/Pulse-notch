import AppKit

/// The borderless window that holds the island (PRD §8.2).
///
/// - Non-activating: clicking it never makes PulseNotch the active app or steals key focus
///   from the frontmost app (PRD §7 Focus safety).
/// - On every Space and over full-screen apps; not in Cmd-` cycling, Mission Control or the Dock.
/// - Above the menu bar, so it can sit over the notch.
/// - Hidden from screen capture by default (F20); the S05 spike checks this still works.
public final class IslandPanel: NSPanel {
    public init(contentRect: CGRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar + 1 // above the menu bar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true // the controller turns this off only while the pointer is over the shape
        // `-PNAllowCapture YES` (debug launches only) lets screenshots include the island for design checks.
        sharingType = UserDefaults.standard.bool(forKey: "PNAllowCapture") ? .readOnly : .none
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
    }

    /// Only Keyboard Mode (F27) and the reply field (F26) may make the panel key, and they do it
    /// explicitly through `allowKey`.
    public var allowKey = false
    public override var canBecomeKey: Bool { allowKey }
    public override var canBecomeMain: Bool { false }
}
