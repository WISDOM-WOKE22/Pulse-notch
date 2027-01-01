import CoreGraphics
import Testing
import PNCore
@testable import PNShell

@Suite("Island size")
struct SizeTests {
    let base = IslandLayout(notchSize: CGSize(width: 208, height: 37.5), kind: .notch)
    let presets = [IslandSize.minimal, .compact, .standard, .large].map { $0.preset! }

    @Test("Each preset is bigger than the last; Standard is the design unscaled")
    func order() {
        let sizes = presets.map { base.sized($0, moduleHeight: 320).shapeSize(for: .expanded) }
        for (a, b) in zip(sizes, sizes.dropFirst()) { #expect(a.width < b.width && a.height < b.height) }
        #expect(IslandSize.standard.preset!.contentScale == 1)
        #expect(IslandSize.custom.preset == nil)
    }

    @Test("At every slider position the content gets its full natural height and a usable width")
    func contentFits() {
        for w in stride(from: 440.0, through: 760, by: 20) {
            for h in stride(from: 0.8, through: 1.15, by: 0.05) {
                let l = base.sized(IslandDimensions(width: w, height: h), moduleHeight: 360)
                #expect(l.expandedHeight / l.contentScale >= 359, "\(w) × \(h)")
                #expect(l.expandedWidth / l.contentScale >= 559.9)
                let panel = base.panelSize, open = l.shapeSize(for: .expanded)
                #expect(panel.width >= open.width && panel.height >= open.height + IslandLayout.tabBarGap + IslandLayout.tabBarHeight)
            }
        }
    }

    @Test("The closed island never changes size, and the header clears the camera after scaling")
    func closedAndHeader() {
        for d in presets {
            let l = base.sized(d, moduleHeight: 320)
            #expect(l.shapeSize(for: .idle) == base.shapeSize(for: .idle))
            #expect(l.shapeSize(for: .compact) == base.shapeSize(for: .compact))
            #expect(abs(l.unscaledContent.notchBand * l.contentScale - 37.5) < 0.001)
        }
    }

    @Test("Out-of-range values are clamped")
    func clamped() {
        let d = IslandDimensions(width: 10, height: 9)
        #expect(d.width == 440 && d.height == 1.15)
    }
}
