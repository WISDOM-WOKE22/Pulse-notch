import CoreGraphics
import Testing
@testable import PNShell
import PNCore

@Suite("Notch geometry & layout")
struct GeometryTests {
    // Measured on this Mac by pn-diagnose (S05): 1710×1112, safe top 37.5, notch 208 wide at x=751.
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1112)

    var notched: NotchGeometry {
        NotchGeometry.compute(screenFrame: screen, safeAreaTop: 37.5,
                              auxiliaryTopLeft: CGRect(x: 0, y: 1074.5, width: 751, height: 37.5),
                              auxiliaryTopRight: CGRect(x: 959, y: 1074.5, width: 751, height: 37.5),
                              menuBarHeight: 38)
    }

    @Test("Notch rect is the gap between the auxiliary areas, flush with the top")
    func notchRect() {
        let g = notched
        #expect(g.kind == .notch)
        #expect(g.notchRect == CGRect(x: 751, y: 1074.5, width: 208, height: 37.5))
        #expect(g.notchRect.midX == screen.midX)
    }

    @Test("No notch → 180×32 pill, 6 pt below the top, centred")
    func pill() {
        let ext = CGRect(x: 1710, y: 0, width: 2560, height: 1440)
        let g = NotchGeometry.compute(screenFrame: ext, safeAreaTop: 0, auxiliaryTopLeft: nil, auxiliaryTopRight: nil, menuBarHeight: 25)
        #expect(g.kind == .pill)
        #expect(g.notchRect.size == CGSize(width: 180, height: 32))
        #expect(g.notchRect.maxY == ext.maxY - 6)
        #expect(g.notchRect.midX == ext.midX)
    }

    @Test("Idle matches the notch; compact adds a 40 pt left and a 56 pt right wing; expanded is the setting width")
    func sizes() {
        let layout = IslandLayout(notchSize: notched.notchSize, kind: .notch, expandedWidth: 632, shoulder: 8)
        #expect(layout.shapeSize(for: .idle).width - 16 == 208)
        let compactWidth = layout.shapeSize(for: .compact).width
        #expect(compactWidth == 320, "208 notch + 40 + 56 wings + 2×8 shoulders")
        #expect(layout.shapeSize(for: .expanded).width - 16 == 632)
        #expect(layout.shapeSize(for: .idle, prePulse: true).width == layout.shapeSize(for: .idle).width + 12)
        #expect(layout.shapeSize(for: .idle, prePulse: true).height == 37.5 + 4)
    }

    @Test("Interactive rect excludes the menu bar on both sides of the notch")
    func clickThrough() {
        let layout = IslandLayout(notchSize: notched.notchSize, kind: .notch)
        let idle = layout.interactiveRect(for: .idle, prePulse: false, in: notched)
        #expect(idle == notched.notchRect)
        // A menu bar item just left of the notch stays clickable.
        #expect(!idle.contains(CGPoint(x: 740, y: 1100)))
        #expect(idle.contains(CGPoint(x: 855, y: 1100)))
        let compact = layout.interactiveRect(for: .compact, prePulse: false, in: notched)
        #expect(compact.width == 304 && compact.maxY == screen.maxY)
        // The notch sits exactly behind the gap between the wings.
        #expect(notched.notchRect.minX - compact.minX == layout.leadingWing)
        #expect(compact.maxX - notched.notchRect.maxX == layout.trailingWing)
    }

    @Test("Wings stay inside the spec's range")
    func wingRange() {
        let wide = IslandLayout(notchSize: notched.notchSize, kind: .notch, leadingWing: 60, trailingWing: 90)
        #expect(wide.leadingWing == 44 && wide.trailingWing == 64)
    }

    @Test("Panel is top-anchored and centred on the notch")
    func panel() {
        let layout = IslandLayout(notchSize: notched.notchSize, kind: .notch)
        let f = notched.panelFrame(maxSize: layout.panelSize)
        #expect(f.maxY == screen.maxY)
        #expect(f.midX == notched.notchRect.midX)
    }

    @Test("The second activity's bubble sits beside the island, never on it, and fits the panel")
    func companionBubble() {
        for layout in [IslandLayout(notchSize: notched.notchSize, kind: .notch),
                       IslandLayout(notchSize: notched.notchSize, kind: .notch, trailingWing: 64)] {
            let bubble = layout.bubbleRect(in: notched)
            let island = layout.interactiveRect(for: .compact, prePulse: false, in: notched)
            #expect(bubble.minX == island.maxX + layout.shoulder + IslandLayout.bubbleGap)
            #expect(bubble.maxY < screen.maxY && bubble.minY > notched.notchRect.minY, "inside the menu bar band")
            #expect(notched.panelFrame(maxSize: layout.panelSize).contains(bubble))
        }
    }
}
