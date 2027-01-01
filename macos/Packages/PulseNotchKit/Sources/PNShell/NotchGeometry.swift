import AppKit

/// Where the hardware notch is on a screen, in that screen's coordinates (PRD §8.3, F1, F24).
///
/// Pure value logic lives in `NotchGeometry.compute(...)` so it can be unit-tested with any
/// screen shape; `NotchGeometry(screen:)` reads a real `NSScreen`.
public struct NotchGeometry: Equatable, Sendable {
    public enum Kind: String, Sendable { case notch, pill }

    public var kind: Kind
    /// The screen's full frame, in global AppKit coordinates (origin bottom-left).
    public var screenFrame: CGRect
    /// The notch (or pill) rect, in global coordinates.
    public var notchRect: CGRect
    /// Menu bar height on this screen (for the pill and for click-through tests).
    public var menuBarHeight: CGFloat

    public var notchSize: CGSize { notchRect.size }

    public static func compute(screenFrame: CGRect, safeAreaTop: CGFloat,
                               auxiliaryTopLeft: CGRect?, auxiliaryTopRight: CGRect?,
                               menuBarHeight: CGFloat) -> NotchGeometry {
        if safeAreaTop > 0, let left = auxiliaryTopLeft, let right = auxiliaryTopRight {
            // The notch is the gap between the two auxiliary areas.
            let x = left.maxX
            let width = max(0, right.minX - left.maxX)
            let rect = CGRect(x: x, y: screenFrame.maxY - safeAreaTop, width: width, height: safeAreaTop)
            return NotchGeometry(kind: .notch, screenFrame: screenFrame, notchRect: rect, menuBarHeight: menuBarHeight)
        }
        // No notch: a floating pill, 6 pt below the top edge, centred (F1).
        let size = CGSize(width: 180, height: 32)
        let rect = CGRect(x: screenFrame.midX - size.width / 2,
                          y: screenFrame.maxY - 6 - size.height,
                          width: size.width, height: size.height)
        return NotchGeometry(kind: .pill, screenFrame: screenFrame, notchRect: rect, menuBarHeight: menuBarHeight)
    }

    /// The panel frame that holds the island at its largest (expanded) size, top-anchored to the notch.
    public func panelFrame(maxSize: CGSize) -> CGRect {
        let width = max(maxSize.width, notchRect.width)
        return CGRect(x: notchRect.midX - width / 2, y: screenFrame.maxY - maxSize.height,
                      width: width, height: maxSize.height)
    }
}

extension NotchGeometry {
    @MainActor
    public init(screen: NSScreen) {
        let frame = screen.frame
        let menuBar = frame.maxY - screen.visibleFrame.maxY
        // Auxiliary areas are in screen-local coordinates; convert to global.
        func global(_ r: CGRect?) -> CGRect? { r.map { $0.offsetBy(dx: frame.minX, dy: frame.minY) } }
        self = Self.compute(screenFrame: frame,
                            safeAreaTop: screen.safeAreaInsets.top,
                            auxiliaryTopLeft: global(screen.auxiliaryTopLeftArea),
                            auxiliaryTopRight: global(screen.auxiliaryTopRightArea),
                            menuBarHeight: max(0, menuBar))
    }
}

extension NSScreen {
    /// The built-in display, identified by `CGDisplayIsBuiltin`.
    @MainActor
    public static var builtIn: NSScreen? {
        screens.first { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
    }

    public var hasNotch: Bool { safeAreaInsets.top > 0 }
}
