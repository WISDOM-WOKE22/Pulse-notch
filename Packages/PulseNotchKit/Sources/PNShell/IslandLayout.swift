import CoreGraphics
import PNCore

/// How big the island is in each state. Pure, so the sizes can be unit-tested
/// (FEATURES F1, F30; LIVE_ACTIVITIES.md §2).
public struct IslandLayout: Equatable, Sendable {
    public var notchSize: CGSize
    public var kind: NotchGeometry.Kind
    public var expandedWidth: CGFloat
    /// Height of the expanded island; follows the open module (220–420 pt).
    public var expandedHeight: CGFloat
    /// Compact wings (LIVE_ACTIVITIES.md §2): left 36–44 pt, right 36–64 pt. The right one is wider:
    /// it holds a percentage, a level, a device name or the second activity's glyph.
    public var leadingWing: CGFloat
    public var trailingWing: CGFloat
    public var shoulder: CGFloat
    public var peekWidth: CGFloat
    /// Banner content height below the notch.
    public var peekContentHeight: CGFloat

    public static let tabBarGap: CGFloat = 12
    public static let tabBarHeight: CGFloat = 36
    public static let maxExpandedHeight: CGFloat = 420
    /// The pill sits this far below the top edge on displays without a notch.
    public static let pillTopInset: CGFloat = 6

    public init(notchSize: CGSize, kind: NotchGeometry.Kind, expandedWidth: CGFloat = 632,
                expandedHeight: CGFloat = 260, leadingWing: CGFloat = 40, trailingWing: CGFloat = 56, shoulder: CGFloat = 8,
                peekWidth: CGFloat = 440, peekContentHeight: CGFloat = 54) {
        self.notchSize = notchSize
        self.kind = kind
        self.expandedWidth = expandedWidth
        self.expandedHeight = min(Self.maxExpandedHeight, max(120, expandedHeight))
        self.leadingWing = min(44, max(36, leadingWing))
        self.trailingWing = min(64, max(36, trailingWing))
        self.shoulder = kind == .notch ? shoulder : 0
        self.peekWidth = kind == .notch ? peekWidth : 360
        self.peekContentHeight = peekContentHeight
    }

    /// The wider of the two wings (how far a wing slides when it comes out from behind the camera).
    public var wing: CGFloat { max(leadingWing, trailingWing) }

    /// The compact island's width without shoulders: notch plus both wings.
    var compactBodyWidth: CGFloat { notchSize.width + leadingWing + trailingWing }

    /// The compact island isn't centred on the notch when its wings differ: it moves this far right,
    /// so the notch stays exactly behind the gap between the wings.
    public func horizontalShift(for presentation: IslandPresentation) -> CGFloat {
        presentation == .compact ? (trailingWing - leadingWing) / 2 : 0
    }

    /// Height of the band the hardware notch occupies (0 for the pill: it has no camera housing).
    public var notchBand: CGFloat { kind == .notch ? notchSize.height : 0 }

    /// The outline size, shoulders included.
    public func shapeSize(for presentation: IslandPresentation, prePulse: Bool = false) -> CGSize {
        var size: CGSize
        switch presentation {
        case .idle:
            size = notchSize
        case .compact:
            size = CGSize(width: compactBodyWidth, height: notchSize.height)
        case .peek:
            size = CGSize(width: max(peekWidth, compactBodyWidth),
                          height: notchBand + peekContentHeight + (kind == .pill ? 4 : 0))
        case .expanded:
            size = CGSize(width: max(expandedWidth, compactBodyWidth), height: expandedHeight)
        }
        if prePulse && presentation != .expanded {
            size.width += 2 * 6 // F23: ~6 pt sideways…
            size.height += 4    // …and ~4 pt down
        }
        size.width += 2 * shoulder
        return size
    }

    /// The compact island's right wing in global coordinates. With a second activity in it, a click
    /// there opens that activity's module.
    public func trailingWingRect(prePulse: Bool, in g: NotchGeometry) -> CGRect {
        let island = interactiveRect(for: .compact, prePulse: prePulse, in: g)
        let width = trailingWing + (prePulse ? 6 : 0)
        return CGRect(x: island.maxX - width, y: island.minY, width: width, height: island.height)
    }

    /// The largest size the panel ever needs: expanded island + tab bar + room for the shadow.
    public var panelSize: CGSize {
        // The compact island sits off-centre: leave room for its wider side on both sides.
        let compact = notchSize.width + 2 * wing + 2 * 6
        let w = max(expandedWidth, peekWidth, compact) + 2 * shoulder
        return CGSize(width: w + 80, height: Self.maxExpandedHeight + Self.tabBarGap + Self.tabBarHeight + 40)
    }

    public func bottomRadius(for presentation: IslandPresentation) -> CGFloat {
        switch presentation {
        case .idle: kind == .pill ? notchSize.height / 2 : 10
        case .compact: kind == .pill ? notchSize.height / 2 : 14
        case .peek: 24
        case .expanded: 40
        }
    }

    /// Top of the island in global coordinates.
    func top(in g: NotchGeometry) -> CGFloat {
        g.kind == .pill ? g.screenFrame.maxY - Self.pillTopInset : g.screenFrame.maxY
    }

    /// The part of the screen that should receive the mouse, in global coordinates: the visible
    /// shape (and the tab bar when expanded) only, so menu bar items beside the notch stay clickable (F1).
    public func interactiveRect(for presentation: IslandPresentation, prePulse: Bool, in g: NotchGeometry) -> CGRect {
        let size = shapeSize(for: presentation, prePulse: prePulse)
        let width = size.width - 2 * shoulder
        var height = size.height
        if presentation == .expanded { height += Self.tabBarGap + Self.tabBarHeight }
        return CGRect(x: g.notchRect.midX + horizontalShift(for: presentation) - width / 2, y: top(in: g) - height,
                      width: width, height: height)
    }
}
