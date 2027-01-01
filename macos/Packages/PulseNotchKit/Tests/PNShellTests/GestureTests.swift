import CoreGraphics
import Testing
@testable import PNShell
import PNCore

@Suite("Gestures (F23) and peek layout")
struct GestureTests {
    @Test("One action per gesture after 24 pt; momentum never fires")
    func swipeDown() {
        var g = GestureRecognizer()
        #expect(g.feed(phase: .began, dx: 0, dy: 10, invertedFromDevice: true) == nil)
        #expect(g.feed(phase: .changed, dx: 0, dy: 10, invertedFromDevice: true) == nil)
        #expect(g.feed(phase: .changed, dx: 0, dy: 10, invertedFromDevice: true) == .swipeDown)
        #expect(g.feed(phase: .changed, dx: 0, dy: 50, invertedFromDevice: true) == nil, "only once per gesture")
        #expect(g.feed(phase: .ended, dx: 0, dy: 0, invertedFromDevice: true) == nil)
        #expect(g.feed(phase: .momentum, dx: 0, dy: 80, invertedFromDevice: true) == nil)
    }

    @Test("Directions follow the fingers with or without natural scrolling")
    func natural() {
        var a = GestureRecognizer(), b = GestureRecognizer()
        #expect(a.feed(phase: .began, dx: 0, dy: -30, invertedFromDevice: false) == .swipeDown)
        #expect(b.feed(phase: .began, dx: 30, dy: 2, invertedFromDevice: true) == .swipeRight)
    }

    @Test("Mouse wheel (no phase) never triggers")
    func wheel() {
        var g = GestureRecognizer()
        #expect(g.feed(phase: .none, dx: 0, dy: 200, invertedFromDevice: false) == nil)
    }

    @Test("Peek is a 440 pt banner below the notch; pill peek is 360 pt")
    func peek() {
        let notch = IslandLayout(notchSize: CGSize(width: 208, height: 37.5), kind: .notch, shoulder: 8)
        #expect(notch.shapeSize(for: .peek).width == 456)
        #expect(notch.shapeSize(for: .peek).height == 37.5 + 54)
        let pill = IslandLayout(notchSize: CGSize(width: 180, height: 32), kind: .pill)
        #expect(pill.shapeSize(for: .peek).width == 360)
        #expect(pill.notchBand == 0)
    }

    @Test("Expanded interactive rect includes the tab bar")
    func tabBar() {
        let g = NotchGeometry.compute(screenFrame: CGRect(x: 0, y: 0, width: 1710, height: 1112), safeAreaTop: 37.5,
                                      auxiliaryTopLeft: CGRect(x: 0, y: 1074.5, width: 751, height: 37.5),
                                      auxiliaryTopRight: CGRect(x: 959, y: 1074.5, width: 751, height: 37.5), menuBarHeight: 38)
        let l = IslandLayout(notchSize: g.notchSize, kind: .notch, expandedHeight: 260)
        #expect(l.interactiveRect(for: .expanded, prePulse: false, in: g).height == 308, "260 island + 12 gap + 36 tab bar")
        #expect(l.expandedHeight == 260)
        #expect(IslandLayout(notchSize: g.notchSize, kind: .notch, expandedHeight: 900).expandedHeight == 420)
    }

    @Test("Full-screen detection matches a window covering the display")
    func fullScreen() {
        let display = CGRect(x: 0, y: 0, width: 1710, height: 1112)
        let win: [String: Any] = [kCGWindowOwnerPID as String: Int32(42), kCGWindowLayer as String: 0,
                                  kCGWindowBounds as String: ["X": CGFloat(0), "Y": CGFloat(0), "Width": CGFloat(1710), "Height": CGFloat(1112)]]
        let normal: [String: Any] = [kCGWindowOwnerPID as String: Int32(42), kCGWindowLayer as String: 0,
                                     kCGWindowBounds as String: ["X": CGFloat(0), "Y": CGFloat(38), "Width": CGFloat(1710), "Height": CGFloat(1074)]]
        #expect(FullScreenDetector.isFullScreen(displayFrame: display, windows: [win], frontmostPID: 42))
        #expect(!FullScreenDetector.isFullScreen(displayFrame: display, windows: [normal], frontmostPID: 42))
        #expect(!FullScreenDetector.isFullScreen(displayFrame: display, windows: [win], frontmostPID: 7))
    }
}
