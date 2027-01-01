import AppKit
import SwiftUI

/// Downscaled artwork plus its two dominant colours (MUSIC.md §6, §10).
public struct Artwork: @unchecked Sendable, Equatable {
    public let large: NSImage   // 256 px
    public let small: NSImage   // 64 px
    /// Two dominant colours (k-means on the 64 px image), contrast-checked against black.
    public let colors: [Color]
    let key: String

    public static func == (a: Artwork, b: Artwork) -> Bool { a.key == b.key }
}

/// LRU of 20 by album/track key; processing runs off the main thread.
@MainActor
public final class ArtworkCache {
    private var items: [String: Artwork] = [:]
    private var order: [String] = []
    private let limit: Int

    public init(limit: Int = 20) { self.limit = limit }

    public func cached(_ key: String) -> Artwork? {
        guard let a = items[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return a
    }

    public func process(_ data: Data, key: String) async -> Artwork? {
        if let a = cached(key) { return a }
        let made = await Task.detached(priority: .utility) { ArtworkCache.make(data, key: key) }.value
        guard let made else { return nil }
        items[key] = made
        order.append(key)
        while order.count > limit { items[order.removeFirst()] = nil }
        return made
    }

    nonisolated static func make(_ data: Data, key: String) -> Artwork? {
        guard let src = NSImage(data: data), let large = resize(src, 256), let small = resize(src, 64) else { return nil }
        let colors = dominantColors(small).map { Color(nsColor: $0) }
        return Artwork(large: large, small: small, colors: colors, key: key)
    }

    nonisolated static func resize(_ image: NSImage, _ side: CGFloat) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let px = Int(side * 2)
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        // Aspect-fill into a square.
        let w = CGFloat(cg.width), h = CGFloat(cg.height), s = max(CGFloat(px) / w, CGFloat(px) / h)
        ctx.draw(cg, in: CGRect(x: (CGFloat(px) - w * s) / 2, y: (CGFloat(px) - h * s) / 2, width: w * s, height: h * s))
        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: NSSize(width: side, height: side))
    }

    /// k-means (k = 3, 8 iterations) over pixels; returns the two biggest clusters that aren't
    /// near-black or near-white, brightened so they read on the black island.
    nonisolated static func dominantColors(_ image: NSImage) -> [NSColor] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let side = 24
        var px = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var points: [SIMD3<Float>] = []
        for i in stride(from: 0, to: px.count, by: 4) {
            let p = SIMD3<Float>(Float(px[i]), Float(px[i + 1]), Float(px[i + 2])) / 255
            let lum = 0.299 * p.x + 0.587 * p.y + 0.114 * p.z
            if lum > 0.08 && lum < 0.95 { points.append(p) }
        }
        return kMeans(points, k: 3).prefix(2).map { c in
            var (h, s, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return NSColor(hue: h, saturation: min(1, s * 1.1), brightness: max(b, 0.62), alpha: 1)
        }
    }

    /// Cluster centres sorted by size, biggest first.
    nonisolated static func kMeans(_ points: [SIMD3<Float>], k: Int, iterations: Int = 8) -> [SIMD3<Float>] {
        guard points.count >= k else { return points }
        var centres = (0..<k).map { points[$0 * points.count / k] }
        var counts = [Int](repeating: 0, count: k)
        for _ in 0..<iterations {
            var sums = [SIMD3<Float>](repeating: .zero, count: k)
            counts = [Int](repeating: 0, count: k)
            for p in points {
                var best = 0, bestD = Float.greatestFiniteMagnitude
                for (i, c) in centres.enumerated() {
                    let d = p - c, dist = (d * d).sum()
                    if dist < bestD { bestD = dist; best = i }
                }
                sums[best] += p
                counts[best] += 1
            }
            for i in 0..<k where counts[i] > 0 { centres[i] = sums[i] / Float(counts[i]) }
        }
        return zip(centres, counts).sorted { $0.1 > $1.1 }.map(\.0)
    }
}
