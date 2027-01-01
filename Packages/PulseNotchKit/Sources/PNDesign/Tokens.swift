import SwiftUI
import PNCore

/// Design tokens from FEATURES.md "Global Design Tokens" (v3 glass island) and the Figma
/// *Foundations* page. Names match the Figma variables (`color/surface/island` → `PN.Color.island`).
public enum PN {}

// MARK: - Colour

extension PN {
    public enum Palette {
        /// Status colours are never themed, so their meaning stays stable (SETTINGS S02).
        public static let running = Color(hex: 0x0A84FF)
        public static let needsInput = Color(hex: 0xFF9F0A)
        public static let done = Color(hex: 0x30D158)
        public static let error = Color(hex: 0xFF453A)
        public static let idle = Color.white.opacity(0.35)

        /// Violet: keyboard focus and brand only.
        public static let focus = Color(hex: 0x8B7CFF)
        /// Warm orange for the one action that needs you (Allow, Re-run), with dark text.
        public static let allow = Color(hex: 0xF4A264)
        public static let allowText = Color(hex: 0x1C1206)
        public static let join = Color(hex: 0x30D158)

        // Surfaces
        public static let island = Color.black
        public static let glassStrong = Color.white.opacity(0.14)
        public static let glass = Color.white.opacity(0.08)
        public static let elevated = Color.white.opacity(0.06)
        public static let inset = Color.black.opacity(0.35)
        public static let selected = Color.white.opacity(0.12)
        public static let hairline = Color.white.opacity(0.08)
        public static let topHighlight = Color.white.opacity(0.10)
        /// Graphite the expanded glass fades to at the bottom.
        public static let graphite = Color(hex: 0x1C1C1E)

        // Text on the island
        public static let textPrimary = Color.white
        public static let textSecondary = Color.white.opacity(0.60)
        public static let textTertiary = Color.white.opacity(0.35)
    }

    public static func color(for status: ActivityStatus) -> Color {
        switch status {
        case .running: Palette.running
        case .needsInput: Palette.needsInput
        case .done: Palette.done
        case .error: Palette.error
        case .idle, .info: Palette.idle
        }
    }

    /// Accent colour from settings. `.multicolor` follows macOS.
    public static func accent(_ choice: AccentChoice) -> Color {
        switch choice {
        case .multicolor: .accentColor
        case .blue: Color(hex: 0x0A84FF)
        case .purple: Color(hex: 0xBF5AF2)
        case .pink: Color(hex: 0xFF375F)
        case .red: Color(hex: 0xFF453A)
        case .orange: Color(hex: 0xFF9F0A)
        case .yellow: Color(hex: 0xFFD60A)
        case .green: Color(hex: 0x30D158)
        case .graphite: Color(hex: 0x8E8E93)
        }
    }
}

extension Color {
    /// `Color(hex: 0x0A84FF)`
    public init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Shape & spacing

extension PN {
    /// Concentric radii: island → card → row → button → badge → keycap.
    public enum Radius {
        public static let islandExpanded: CGFloat = 40
        public static let islandCompact: CGFloat = 20
        public static let card: CGFloat = 18
        public static let row: CGFloat = 14
        public static let button: CGFloat = 10
        public static let badge: CGFloat = 6
        public static let keycap: CGFloat = 4
        /// Concave shoulders that merge the island into the hardware notch.
        public static let shoulder: CGFloat = 16
    }

    public enum Space {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 12
        public static let lg: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
    }

    public enum Size {
        public static let expandedWidth: CGFloat = 632
        public static let expandedMaxHeight: CGFloat = 520
        /// Compact wings (LIVE_ACTIVITIES.md §2: left 36–44, right 36–64).
        public static let leadingWing: CGFloat = 40
        public static let trailingWing: CGFloat = 56
        public static let pill = CGSize(width: 180, height: 32)
        public static let pillTopInset: CGFloat = 6
        public static let agentTile: CGFloat = 28
        public static let prePulseGrow = CGSize(width: 6, height: 4)
    }
}

// MARK: - Type

extension PN {
    /// SF Pro on device (the Figma file uses Inter as a stand-in). Scaled by the Text size setting.
    public enum Font {
        public static func moduleTitle(_ scale: CGFloat = 1) -> SwiftUI.Font { .system(size: 17 * scale, weight: .semibold) }
        public static func body(_ scale: CGFloat = 1) -> SwiftUI.Font { .system(size: 13 * scale) }
        public static func bodyEmphasis(_ scale: CGFloat = 1) -> SwiftUI.Font { .system(size: 13 * scale, weight: .medium) }
        public static func caption(_ scale: CGFloat = 1) -> SwiftUI.Font { .system(size: 11 * scale) }
        /// 10 pt uppercase group headers; apply `.tracking(0.8)` and `.textCase(.uppercase)`.
        public static func overline(_ scale: CGFloat = 1) -> SwiftUI.Font { .system(size: 10 * scale, weight: .semibold) }
        /// Commands, model names, elapsed times, counts.
        public static func mono(_ scale: CGFloat = 1) -> SwiftUI.Font { .system(size: 12 * scale, design: .monospaced) }
        public static func numeral(_ size: CGFloat) -> SwiftUI.Font { .system(size: size, weight: .semibold, design: .rounded).monospacedDigit() }
    }
}
