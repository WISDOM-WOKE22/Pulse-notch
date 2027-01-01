import SwiftUI
import AppKit
import PNDesign

/// Official source mark on a graphite tile (MUSIC.md §1.1). Unknown sources show the app's own
/// icon when installed, otherwise the neutral globe — never a made-up glyph.
public struct SourceTile: View {
    let source: MusicSource
    let bundleID: String?
    let size: CGFloat

    public init(_ source: MusicSource, bundleID: String? = nil, size: CGFloat = 28) {
        self.source = source
        self.bundleID = bundleID
        self.size = size
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
            .fill(PN.Palette.graphite)
            .overlay { SourceMark(source, bundleID: bundleID).padding(size * 0.2) }
            .overlay(RoundedRectangle(cornerRadius: size * 0.29, style: .continuous).strokeBorder(PN.Palette.hairline, lineWidth: 0.5))
            .frame(width: size, height: size)
    }
}

/// Just the mark (for chips).
public struct SourceMark: View {
    let source: MusicSource
    let bundleID: String?

    public init(_ source: MusicSource, bundleID: String? = nil) {
        self.source = source
        self.bundleID = bundleID
    }

    public var body: some View {
        if let name = source.logoAsset, let img = NSImage(named: name) {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        } else if let b = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b),
                  !MusicSource.isBrowser(b) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "globe").resizable().aspectRatio(contentMode: .fit).foregroundStyle(PN.Palette.textSecondary)
        }
    }
}

/// "Spotify · MacBook Pro" capsule in the player header (M02).
public struct SourceChip: View {
    let source: MusicSource
    let bundleID: String?
    let output: String?

    public init(_ source: MusicSource, bundleID: String?, output: String? = nil) {
        self.source = source
        self.bundleID = bundleID
        self.output = output
    }

    public var body: some View {
        HStack(spacing: 6) {
            SourceMark(source, bundleID: bundleID).frame(width: 14, height: 14)
            Text(label)
                .font(.system(size: 11, weight: .medium)).foregroundStyle(PN.Palette.textPrimary.opacity(0.85)).lineLimit(1)
        }
        .padding(.horizontal, 10).frame(height: 24)
        .background(Capsule().fill(PN.Palette.glass))
    }

    /// "Spotify · MacBook Pro", "Prime Video · Safari" (a site in a browser), "VLC".
    private var label: String {
        if source == .other { return [appName, output].compactMap { $0 }.joined(separator: " · ") }
        if MusicSource.isBrowser(bundleID), let app = appName { return "\(source.displayName) · \(app)" }
        return [source.displayName, output].compactMap { $0 }.joined(separator: " · ")
    }

    private var appName: String? {
        guard let b = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// Album art, or a neutral placeholder tile (never someone else's cover).
public struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat
    /// Width ÷ height: 16/9 for a video poster (Figma V01/V02).
    let aspect: CGFloat
    /// The app's own icon (no artwork): drawn whole, never clipped or framed.
    let isIcon: Bool

    /// - Parameter size: the height (and width, for square art).
    public init(_ image: NSImage?, size: CGFloat, radius: CGFloat? = nil, aspect: CGFloat = 1, isIcon: Bool = false) {
        self.image = image
        self.size = size
        self.radius = radius ?? size * 0.16
        self.aspect = aspect
        self.isIcon = isIcon
    }

    public var body: some View {
        if isIcon, let image {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: size * aspect, height: size)
                .transition(.opacity)
        } else {
            ZStack {
                if let image {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                        .transition(.opacity)
                } else {
                    LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: aspect > 1 ? "play.rectangle" : "music.note")
                        .font(.system(size: size * 0.38, weight: .medium)).foregroundStyle(PN.Palette.textTertiary)
                }
            }
            .frame(width: size * aspect, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(PN.Palette.hairline, lineWidth: 0.5))
        }
    }
}

/// Live visualiser bars (MUSIC.md §8): a simulated rhythm, never faster than 8 Hz, easing down
/// to 30 % when paused; frozen as a static icon with Reduce Motion.
public struct Visualizer: View {
    let playing: Bool
    let colors: [Color]
    let bars: Int
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(playing: Bool, colors: [Color], bars: Int = 5, height: CGFloat = 16) {
        self.playing = playing
        self.colors = colors
        self.bars = bars
        self.height = height
    }

    public var body: some View {
        let tint = colors.isEmpty ? [PN.Palette.allow, PN.Palette.allow.opacity(0.7)] : colors
        TimelineView(.periodic(from: .now, by: 1.0 / 8)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: max(1.5, height * 0.12)) {
                ForEach(0..<bars, id: \.self) { i in
                    Capsule()
                        .fill(LinearGradient(colors: tint, startPoint: .bottom, endPoint: .top))
                        .frame(width: max(2, height * 0.16), height: height * level(i, t))
                }
            }
            .animation(.easeOut(duration: 0.12), value: t)
        }
        .frame(height: height)
    }

    private func level(_ i: Int, _ t: TimeInterval) -> CGFloat {
        guard playing, !reduceMotion else { return reduceMotion ? [0.5, 0.8, 0.6, 0.9, 0.55][i % 5] : 0.3 }
        let a = sin(t * 5.3 + Double(i) * 1.7), b = sin(t * 3.1 + Double(i) * 0.9)
        return CGFloat(0.35 + 0.65 * abs(a * 0.6 + b * 0.4))
    }
}

/// m:ss / h:mm:ss
enum TimeText {
    static func string(_ t: TimeInterval) -> String {
        let s = Int(max(0, t.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
