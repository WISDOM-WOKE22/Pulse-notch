import SwiftUI
import PNCore

/// Springs and timing (FEATURES "Global Design Tokens", SETTINGS S02 Animation style).
public struct PNMotion: Sendable, Equatable {
    public var style: MotionStyle
    /// 0.75×–1.5×. Higher is faster.
    public var speed: Double

    public init(style: MotionStyle = .lively, speed: Double = 1) {
        self.style = style
        self.speed = min(1.5, max(0.75, speed))
    }

    /// Resolves the effective motion: Reduce Motion forces Minimal when "Follow macOS" is on.
    public static func resolve(style: MotionStyle, speed: Double, followReduceMotion: Bool,
                               systemReduceMotion: Bool) -> PNMotion {
        PNMotion(style: followReduceMotion && systemReduceMotion ? .minimal : style, speed: speed)
    }

    /// Minimal uses a 150 ms cross-fade, no scale or bounce.
    public var allowsScale: Bool { style != .minimal }

    private func scaled(_ seconds: Double) -> Double { seconds / speed }

    /// Island opens. Lively: response 0.34, damping 0.72.
    public var expand: Animation {
        switch style {
        case .lively: .spring(response: scaled(0.34), dampingFraction: 0.72)
        case .calm: .spring(response: scaled(0.34), dampingFraction: 1.0)
        case .minimal: .easeInOut(duration: scaled(0.15))
        }
    }

    /// Island closes. Response 0.25, damping 0.85.
    public var collapse: Animation {
        switch style {
        case .lively: .spring(response: scaled(0.25), dampingFraction: 0.85)
        case .calm: .spring(response: scaled(0.25), dampingFraction: 1.0)
        case .minimal: .easeInOut(duration: scaled(0.15))
        }
    }

    /// Hover pre-pulse (F23): a soft grow before the full expand.
    public var prePulse: Animation {
        switch style {
        case .lively: .spring(response: scaled(0.22), dampingFraction: 0.6)
        case .calm: .spring(response: scaled(0.22), dampingFraction: 1.0)
        case .minimal: .easeInOut(duration: scaled(0.15))
        }
    }

    /// Inner content appears this long after the shell starts moving.
    public var contentRevealDelay: Double { style == .minimal ? 0 : scaled(0.04) }
    public var contentReveal: Animation { .easeOut(duration: scaled(style == .minimal ? 0.15 : 0.2)) }
    /// Activity line text cross-fade (AGENTS.md §6.2).
    public var textCrossFade: Animation { .easeInOut(duration: scaled(0.15)) }

    // MARK: Island choreography

    /// One activity hands the island (or the bubble) to another: wings swap, glyphs travel.
    public var swap: Animation {
        switch style {
        case .lively: .spring(response: scaled(0.42), dampingFraction: 0.78)
        case .calm: .spring(response: scaled(0.42), dampingFraction: 1.0)
        case .minimal: .easeInOut(duration: scaled(0.15))
        }
    }

    /// Small things popping in and out (dots, badges).
    public var pop: Animation {
        switch style {
        case .lively: .spring(response: scaled(0.3), dampingFraction: 0.6)
        case .calm: .spring(response: scaled(0.3), dampingFraction: 1.0)
        case .minimal: .easeInOut(duration: scaled(0.15))
        }
    }

    /// Wing content slides out from behind the camera (`towardCenter` = the direction it hides in).
    public func wing(towardCenter dx: CGFloat) -> AnyTransition {
        guard allowsScale else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: Reveal(dx: dx, dy: 0, scale: 0.7, blur: 6, opacity: 0), identity: Reveal()),
            removal: .modifier(active: Reveal(dx: dx * 0.6, dy: 0, scale: 0.8, blur: 4, opacity: 0), identity: Reveal()))
    }

    /// A banner unfolds from the notch: drops a little, sharpens, grows from the top edge.
    public var peekContent: AnyTransition {
        guard allowsScale else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: Reveal(dx: 0, dy: -10, scale: 0.9, blur: 8, opacity: 0, anchor: .top), identity: Reveal(anchor: .top)),
            removal: .modifier(active: Reveal(dx: 0, dy: -6, scale: 0.96, blur: 4, opacity: 0, anchor: .top), identity: Reveal(anchor: .top)))
    }

    /// The open island's module content: slides in the direction of the tab change.
    public func moduleContent(direction: CGFloat) -> AnyTransition {
        guard allowsScale else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: Reveal(dx: 28 * direction, dy: 0, scale: 0.98, blur: 6, opacity: 0), identity: Reveal()),
            removal: .modifier(active: Reveal(dx: -20 * direction, dy: 0, scale: 0.98, blur: 4, opacity: 0), identity: Reveal()))
    }

    /// Content inside the island appearing as the shell opens (settles down from the notch).
    public var settle: AnyTransition {
        guard allowsScale else { return .opacity }
        return .modifier(active: Reveal(dx: 0, dy: -8, scale: 0.97, blur: 6, opacity: 0, anchor: .top), identity: Reveal(anchor: .top))
    }

    /// A glyph swapped in place (bubble shows a different activity).
    public var glyphSwap: AnyTransition {
        guard allowsScale else { return .opacity }
        return .modifier(active: Reveal(dx: 0, dy: 0, scale: 0.5, blur: 5, opacity: 0), identity: Reveal())
    }
}

/// Offset + scale + blur + opacity in one modifier, so transitions read as one motion.
public struct Reveal: ViewModifier {
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    var scale: CGFloat = 1
    var blur: CGFloat = 0
    var opacity: Double = 1
    var anchor: UnitPoint = .center

    nonisolated public init(dx: CGFloat = 0, dy: CGFloat = 0, scale: CGFloat = 1, blur: CGFloat = 0, opacity: Double = 1, anchor: UnitPoint = .center) {
        self.dx = dx; self.dy = dy; self.scale = scale; self.blur = blur; self.opacity = opacity; self.anchor = anchor
    }

    public func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: anchor)
            .blur(radius: blur)
            .offset(x: dx, y: dy)
            .opacity(opacity)
    }
}

extension EnvironmentValues {
    @Entry public var pnMotion = PNMotion()
    @Entry public var pnTextScale: CGFloat = 1
    /// Keyboard Mode (F27): controls show their keycaps.
    @Entry public var pnKeyboardMode = false
    /// Asks the island to enter Keyboard Mode (e.g. a text field was clicked).
    @Entry public var pnRequestKeyboard = KeyboardRequest {}
}
