import Foundation

/// How big the island is when it opens (SETTINGS S02 Size). Width is in points; height is a factor,
/// because every module has its own natural height (Home is short, Agents is tall).
///
/// The closed island always matches the hardware notch, so it isn't part of this.
public struct IslandDimensions: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public static let widthRange: ClosedRange<Double> = 440...760
    public static let heightRange: ClosedRange<Double> = 0.8...1.15
    /// The narrowest width the modules are laid out for; below it they're drawn smaller instead of
    /// being squeezed.
    static let comfortableWidth: Double = 560

    public init(width: Double, height: Double) {
        self.width = min(Self.widthRange.upperBound, max(Self.widthRange.lowerBound, width))
        self.height = min(Self.heightRange.upperBound, max(Self.heightRange.lowerBound, height))
    }

    /// Everything inside is drawn at this scale, so a smaller island is a smaller copy of the same
    /// design. Never more than the height allows, so nothing is cut off at the bottom.
    public var contentScale: Double { min(height, width / Self.comfortableWidth) }

    /// Width of the banners that drop down by themselves (a connected device, a permission request).
    public var bannerWidth: Double { min(480, max(390, width * 440 / 632)) }
}

extension IslandSize {
    /// The size of a preset; nil for Custom, which the sliders decide.
    public var preset: IslandDimensions? {
        switch self {
        case .minimal: IslandDimensions(width: 470, height: 0.84)
        case .compact: IslandDimensions(width: 560, height: 0.92)
        case .standard: IslandDimensions(width: 632, height: 1)
        case .large: IslandDimensions(width: 720, height: 1.1)
        case .custom: nil
        }
    }
}

extension SettingsStore {
    /// The chosen preset, or the slider values for Custom.
    public var islandDimensions: IslandDimensions {
        self[Settings.islandSize].preset ?? IslandDimensions(width: self[Settings.islandWidth], height: self[Settings.islandHeight])
    }
}
