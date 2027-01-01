import SwiftUI

/// The island outline: flat top edge flush with the screen, concave "shoulders" where it meets the
/// menu bar (so it reads as part of the hardware), and rounded bottom corners (FEATURES F1, F30).
public struct IslandShape: Shape {
    public var bottomRadius: CGFloat
    public var shoulderRadius: CGFloat

    public init(bottomRadius: CGFloat, shoulderRadius: CGFloat = 8) {
        self.bottomRadius = bottomRadius
        self.shoulderRadius = shoulderRadius
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, shoulderRadius) }
        set { bottomRadius = newValue.first; shoulderRadius = newValue.second }
    }

    public func path(in rect: CGRect) -> Path {
        let s = min(shoulderRadius, rect.width / 4, rect.height / 2)
        let r = min(bottomRadius, (rect.width - 2 * s) / 2, rect.height - s)
        var p = Path()
        // Top-left: the shoulder curves out of the menu bar into the body.
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + s, y: rect.minY + s),
                       control: CGPoint(x: rect.minX + s, y: rect.minY))
        // Left side down to the bottom-left corner.
        p.addLine(to: CGPoint(x: rect.minX + s, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + s + r, y: rect.maxY),
                       control: CGPoint(x: rect.minX + s, y: rect.maxY))
        // Bottom edge.
        p.addLine(to: CGPoint(x: rect.maxX - s - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - s, y: rect.maxY - r),
                       control: CGPoint(x: rect.maxX - s, y: rect.maxY))
        // Right side up to the right shoulder.
        p.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY + s))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - s, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
