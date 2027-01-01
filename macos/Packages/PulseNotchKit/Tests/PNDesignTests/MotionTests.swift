import Testing
@testable import PNDesign
import PNCore

@Suite("Motion tokens")
struct MotionTests {
    @Test("Reduce Motion forces Minimal only when 'Follow macOS' is on")
    func reduceMotion() {
        #expect(PNMotion.resolve(style: .lively, speed: 1, followReduceMotion: true, systemReduceMotion: true).style == .minimal)
        #expect(PNMotion.resolve(style: .lively, speed: 1, followReduceMotion: false, systemReduceMotion: true).style == .lively)
        #expect(PNMotion(style: .minimal).allowsScale == false)
        #expect(PNMotion(style: .minimal).contentRevealDelay == 0)
    }

    @Test("Speed is clamped to 0.75×–1.5×")
    func speedClamp() {
        #expect(PNMotion(speed: 3).speed == 1.5)
        #expect(PNMotion(speed: 0.1).speed == 0.75)
    }
}
