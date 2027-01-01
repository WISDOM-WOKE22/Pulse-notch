import CoreGraphics

/// Turns two-finger scroll events over the island into one action per gesture (F23).
///
/// - Only phased trackpad scrolls count; momentum never triggers a second action.
/// - A gesture fires once it travels ≥ 24 pt along its dominant axis.
/// - Directions are in *finger* terms, independent of the natural-scrolling setting.
public struct GestureRecognizer: Sendable {
    public enum Action: Equatable, Sendable { case swipeDown, swipeUp, swipeLeft, swipeRight }

    public enum Phase: Sendable { case began, changed, ended, cancelled, momentum, none }

    public var threshold: CGFloat = 24
    private var travel = CGVector.zero
    private var firedThisGesture = false
    private var active = false

    public init(threshold: CGFloat = 24) { self.threshold = threshold }

    /// - Parameters:
    ///   - dx, dy: `scrollingDeltaX/Y` from the event.
    ///   - invertedFromDevice: `isDirectionInvertedFromDevice` (true with natural scrolling).
    public mutating func feed(phase: Phase, dx: CGFloat, dy: CGFloat, invertedFromDevice: Bool) -> Action? {
        switch phase {
        case .began:
            travel = .zero
            firedThisGesture = false
            active = true
            return accumulate(dx, dy, invertedFromDevice)
        case .changed:
            guard active else { return nil }
            return accumulate(dx, dy, invertedFromDevice)
        case .ended, .cancelled:
            active = false
            return nil
        case .momentum, .none:
            // Momentum and mouse-wheel scrolls never trigger island gestures.
            return nil
        }
    }

    private mutating func accumulate(_ dx: CGFloat, _ dy: CGFloat, _ inverted: Bool) -> Action? {
        guard !firedThisGesture else { return nil }
        // With natural scrolling, deltas already follow the fingers; otherwise flip them.
        let sign: CGFloat = inverted ? 1 : -1
        travel.dx += dx * sign
        travel.dy += dy * sign
        let ax = abs(travel.dx), ay = abs(travel.dy)
        guard max(ax, ay) >= threshold else { return nil }
        firedThisGesture = true
        if ay >= ax { return travel.dy > 0 ? .swipeDown : .swipeUp }
        return travel.dx > 0 ? .swipeRight : .swipeLeft
    }
}
