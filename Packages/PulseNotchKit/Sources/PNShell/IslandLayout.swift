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
    /// it holds a percentage, a level or a device name.
    public var leadingWing: CGFloat
    public var trailingWing: CGFloat
    public var shoulder: CGFloat
    public var peekWidth: CGFloat
    /// The open island's content is drawn at this scale (Look › Size).
    public var contentScale: CGFloat = 1
    /// Banner content height below the notch.
    public var peekContentHeight: CGFloat

    /// The hover strip as designed (Figma 27–29), before Look › Size.
    public static let stripDesignWidth: CGFloat = 490
    public static let stripDesignHeight: CGFloat = 60
    /// The strip is drawn at this scale. Its text is small already, so it shrinks less than the open island.
    public var stripScale: CGFloat = 1
    public var stripContentHeight: CGFloat { (Self.stripDesignHeight * stripScale).rounded() }

    public static let tabBarGap: CGFloat = 12
    public static let tabBarHeight: CGFloat = 36
    public static let maxExpandedHeight: CGFloat = 420
    /// The widest the Size setting goes. The panel always has room for it, so changing the size
    /// never has to resize the window and can animate.
    public static let maxExpandedWidth: CGFloat = IslandDimensions.widthRange.upperBound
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

    /// This layout with Look › Size applied. `moduleHeight` is the open module's natural height.
    public func sized(_ d: IslandDimensions, moduleHeight: CGFloat) -> IslandLayout {
        var l = self
        l.expandedWidth = d.width
        l.expandedHeight = min(Self.maxExpandedHeight, (moduleHeight * d.height).rounded())
        l.contentScale = d.contentScale
        l.stripScale = min(1.1, max(0.92, d.contentScale))
        if kind == .notch { l.peekWidth = d.bannerWidth.rounded() }
        return l
    }

    /// The layout as the open content sees it, before it's scaled: everything larger by 1 / scale,
    /// the camera housing too, so the header still clears it after scaling.
    public var unscaledContent: IslandLayout {
        var l = self
        l.notchSize = CGSize(width: notchSize.width / contentScale, height: notchSize.height / contentScale)
        return l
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
        case .strip:
            size = CGSize(width: max((Self.stripDesignWidth * stripScale).rounded(), compactBodyWidth),
                          height: notchBand + stripContentHeight + (kind == .pill ? 4 : 0))
        case .expanded:
            size = CGSize(width: max(expandedWidth, compactBodyWidth), height: expandedHeight)
        }
        if prePulse && presentation != .expanded && presentation != .strip {
            size.width += 2 * 6 // F23: ~6 pt sideways…
            size.height += 4    // …and ~4 pt down
        }
        size.width += 2 * shoulder
        return size
    }

    // MARK: Split Island bubble

    /// Clear space between the island's outline (shoulder included) and the bubble.
    public static let bubbleGap: CGFloat = 8
    public static let bubbleRadius: CGFloat = 13

    /// The second activity's bubble: nearly square, a little shorter than the menu bar band.
    public var bubbleSize: CGSize {
        let height = notchSize.height - 4
        return CGSize(width: height + 2, height: height)
    }

    /// How far right of the notch's centre the bubble's centre sits. It moves with the pre-pulse.
    public func bubbleCenterX(prePulse: Bool) -> CGFloat {
        notchSize.width / 2 + trailingWing + shoulder + (prePulse ? 6 : 0) + Self.bubbleGap + bubbleSize.width / 2
    }

    /// Where the bubble takes the mouse, in global coordinates. Covers both its resting and its
    /// pre-pulsed place, so it can't slide out from under the pointer and flicker.
    public func bubbleRect(in g: NotchGeometry) -> CGRect {
        let size = bubbleSize
        let rest = CGRect(x: g.notchRect.midX + bubbleCenterX(prePulse: false) - size.width / 2,
                          y: top(in: g) - (notchSize.height + size.height) / 2, width: size.width, height: size.height)
        return rest.union(rest.offsetBy(dx: bubbleCenterX(prePulse: true) - bubbleCenterX(prePulse: false), dy: 0))
    }

    /// The largest size the panel ever needs: expanded island + tab bar + room for the shadow.
    public var panelSize: CGSize {
        // The bubble hangs off the right side; the panel is centred, so leave that room on both.
        let compact = 2 * (bubbleCenterX(prePulse: true) + bubbleSize.width / 2)
        let w = max(Self.maxExpandedWidth, peekWidth, compact) + 2 * shoulder
        return CGSize(width: w + 80, height: Self.maxExpandedHeight + Self.tabBarGap + Self.tabBarHeight + 40)
    }

    /// Corner radius with Look › Corner roundness applied to the open shapes (0.62 = as designed).
    /// The closed island keeps its radius so it still lines up with the camera housing.
    public func bottomRadius(for presentation: IslandPresentation, roundness: CGFloat) -> CGFloat {
        let base = bottomRadius(for: presentation)
        guard presentation == .peek || presentation == .strip || presentation == .expanded else { return base }
        return base * (0.35 + 1.05 * min(max(roundness, 0), 1))
    }

    public func bottomRadius(for presentation: IslandPresentation) -> CGFloat {
        switch presentation {
        case .idle: kind == .pill ? notchSize.height / 2 : 10
        case .compact: kind == .pill ? notchSize.height / 2 : 14
        case .peek, .strip: 24
        case .expanded: 40 * min(1, contentScale)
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
