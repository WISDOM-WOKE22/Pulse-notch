import Testing
@testable import PNSystem

@Suite("Battery event logic (F5)")
struct BatteryLogicTests {
    func snap(_ p: Int, plugged: Bool = false, charging: Bool? = nil, charged: Bool = false) -> BatterySnapshot {
        BatterySnapshot(percent: p, isCharging: charging ?? plugged, isPluggedIn: plugged, isCharged: charged)
    }

    @Test("No events on the first reading, even if already low")
    func firstReading() {
        var l = BatteryEventLogic()
        #expect(l.update(snap(15)).isEmpty)
        #expect(l.update(snap(14)).isEmpty, "already past 20 % at launch: no late alert")
        #expect(l.update(snap(10)).map(\.name) == ["critical"])
    }

    @Test("Low fires once per discharge cycle, even when hovering around 20 %")
    func lowOnce() {
        var l = BatteryEventLogic()
        _ = l.update(snap(22))
        #expect(l.update(snap(20)).map(\.name) == ["low"])
        #expect(l.update(snap(21)).isEmpty)
        #expect(l.update(snap(20)).isEmpty)
        #expect(l.update(snap(10)).map(\.name) == ["critical"])
        #expect(l.update(snap(9)).isEmpty)
    }

    @Test("Plugging in clears alerts and resets the cycle")
    func plugResets() {
        var l = BatteryEventLogic()
        _ = l.update(snap(21)); _ = l.update(snap(19))
        #expect(l.update(snap(19, plugged: true)).map(\.name) == ["plugged", "clear"])
        #expect(l.update(snap(19, plugged: false)).map(\.name) == ["unplugged"])
        #expect(l.update(snap(18)).isEmpty, "unplugged below 20 %: no alert until the next crossing")
        #expect(l.update(snap(10)).map(\.name) == ["critical"])
    }

    @Test("Fully charged fires once per plug-in; Optimized Charging limit counts with its real percent")
    func full() {
        var l = BatteryEventLogic()
        _ = l.update(snap(95, plugged: true))
        #expect(l.update(snap(100, plugged: true, charging: false, charged: true)).map(\.name) == ["full"])
        #expect(l.update(snap(100, plugged: true, charging: false, charged: true)).isEmpty)

        var opt = BatteryEventLogic()
        _ = opt.update(snap(79, plugged: true, charging: true))
        let e = opt.update(snap(80, plugged: true, charging: false))
        #expect(e.map(\.name) == ["full"])
        if case .fullyCharged(let s) = e.first { #expect(s.percent == 80) }
    }

    @Test("Full notice can be turned off")
    func fullOff() {
        var l = BatteryEventLogic(fullNotice: false)
        _ = l.update(snap(99, plugged: true))
        #expect(l.update(snap(100, plugged: true, charging: false, charged: true)).isEmpty)
    }

    @Test("Volume steps land on macOS's 16 / 64 levels")
    func volumeSnap() {
        #expect(VolumeService.snap(0.5 + 1 / 16 + 0.001, step: 1 / 16) == 0.5625)
        #expect(VolumeService.snap(1.2, step: 1 / 16) == 1)
        #expect(VolumeService.snap(-0.1, step: 1 / 64) == 0)
        #expect(VolumeService.symbol(level: 0, muted: false) == "speaker.slash.fill")
        #expect(VolumeService.symbol(level: 0.2, muted: false) == "speaker.wave.1.fill")
        #expect(VolumeService.symbol(level: 0.5, muted: false) == "speaker.wave.2.fill")
        #expect(VolumeService.symbol(level: 0.9, muted: true) == "speaker.slash.fill")
    }

    @Test("Media key decoding")
    func decode() {
        let down = (Int(MediaKey.soundUp.rawValue) << 16) | (0xA << 8)
        let k = MediaKeyTapProbe.decode(subtype: 8, data1: down)
        #expect(k?.key == .soundUp && k?.isDown == true)
        let up = (Int(MediaKey.brightnessDown.rawValue) << 16) | (0xB << 8)
        #expect(MediaKeyTapProbe.decode(subtype: 8, data1: up)?.isDown == false)
        #expect(MediaKeyTapProbe.decode(subtype: 7, data1: down) == nil)
    }
}

extension BatteryEvent {
    var name: String {
        switch self {
        case .pluggedIn: "plugged"
        case .unplugged: "unplugged"
        case .fullyCharged: "full"
        case .low: "low"
        case .critical: "critical"
        case .clearAlerts: "clear"
        }
    }
}
