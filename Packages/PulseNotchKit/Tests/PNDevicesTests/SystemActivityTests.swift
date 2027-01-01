import Foundation
import Testing
import PNCore
@testable import PNDevices

@Suite("AirPlay route (L15)")
struct AudioRouteTests {
    let speakers = AudioOutputInfo(deviceID: 1, name: "MacBook Pro Speakers", transport: .builtIn)
    let tv = AudioOutputInfo(deviceID: 2, name: "Living Room", transport: .airPlay)

    @Test("AirPlay output: 3 s peek + wings; leaving removes both")
    func airplay() throws {
        var l = AudioRouteLogic()
        #expect(l.start(speakers, at: t0).isEmpty)
        let e = l.outputChanged(tv, at: t0 + 1)
        let peek = try #require(e.upserts.first { $0.id == AudioRouteLogic.peekID })
        #expect(peek.content.title == "Playing on Living Room")
        #expect(peek.renderer == "airplay.out" && peek.lifetime == .transient(seconds: 3))
        let wings = try #require(e.upserts.first { $0.id == AudioRouteLogic.activeID })
        #expect(wings.style == .wings && wings.lifetime == .persistent)
        #expect(l.outputChanged(tv, at: t0 + 2).isEmpty)
        #expect(Set(l.outputChanged(speakers, at: t0 + 3).removed) == [AudioRouteLogic.peekID, AudioRouteLogic.activeID])
    }

    @Test("Already on AirPlay at launch: wings, no peek; silent: wings only; off: nothing")
    func modes() {
        var l = AudioRouteLogic()
        #expect(l.start(tv, at: t0).upserts.map(\.id) == [AudioRouteLogic.activeID])
        var s = AudioRouteLogic()
        s.mode = .silent
        _ = s.start(speakers, at: t0)
        #expect(s.outputChanged(tv, at: t0 + 1).upserts.map(\.id) == [AudioRouteLogic.activeID])
        var o = AudioRouteLogic()
        o.mode = .off
        _ = o.start(speakers, at: t0)
        #expect(o.outputChanged(tv, at: t0 + 1).isEmpty)
    }

    @Test("Bluetooth transport mapping")
    func transport() {
        #expect(AudioOutputInfo.transport(fromCoreAudio: 0x626C7565) == .bluetooth) // 'blue'
        #expect(AudioOutputInfo.transport(fromCoreAudio: 0x61697270) == .airPlay)   // 'airp'
        #expect(AudioOutputInfo(deviceID: 3, name: "AirPods Pro", transport: .bluetooth).isBluetooth)
    }
}

@Suite("Camera & mic indicator (L21)")
struct CaptureTests {
    @Test("Start → wings + 2 s peek; camera joining peeks again; stop removes")
    func capture() throws {
        var l = CaptureLogic()
        let e = l.update(CaptureState(mic: true, micApps: ["us.zoom.xos"]), at: t0)
        let dot = try #require(e.upserts.first { $0.id == CaptureLogic.activeID })
        #expect(dot.renderer == "capture.dot" && dot.style == .wings && dot.lifetime == .persistent)
        #expect(dot.content.meta == ["mic": "1", "apps": "us.zoom.xos"])
        let peek = try #require(e.upserts.first { $0.id == CaptureLogic.startedID })
        #expect(peek.lifetime == .transient(seconds: 2) && peek.renderer == "capture.started")
        #expect(l.update(CaptureState(mic: true, micApps: ["us.zoom.xos"]), at: t0 + 1).isEmpty)
        let both = l.update(CaptureState(camera: true, mic: true), at: t0 + 2)
        #expect(both.upserts.contains { $0.id == CaptureLogic.startedID })
        #expect(both.upserts.first { $0.id == CaptureLogic.activeID }?.content.meta["camera"] == "1")
        #expect(both.upserts.first { $0.id == CaptureLogic.activeID }?.startedAt == t0)
        let camOff = l.update(CaptureState(mic: true), at: t0 + 3)
        #expect(!camOff.upserts.contains { $0.id == CaptureLogic.startedID }, "stopping one doesn't peek")
        #expect(Set(l.update(CaptureState(), at: t0 + 4).removed) == [CaptureLogic.activeID, CaptureLogic.startedID])
    }
}

@Suite("AirDrop (L17)")
struct AirDropTests {
    @Test("Quarantine parsing")
    func quarantine() throws {
        let q = try #require(AirDropDetector.parseQuarantine("0083;67741f2a;sharingd;5B0E1C1E-0000-4000-8000-000000000001"))
        #expect(q.flags == 0x83 && q.agent == "sharingd")
        #expect(q.date == Date(timeIntervalSince1970: TimeInterval(0x67741f2a)))
        #expect(AirDropDetector.parseQuarantine("garbage") == nil)
    }

    @Test("Detector: sharingd / AirDrop agents count; browsers and whereFroms alone don't")
    func detector() {
        #expect(AirDropDetector.origin(quarantine: "0083;67741f2a;sharingd;UUID", whereFroms: nil) == .init(source: nil))
        #expect(AirDropDetector.origin(quarantine: "0083;67741f2a;AirDrop;UUID", whereFroms: nil) != nil)
        #expect(AirDropDetector.origin(quarantine: "0083;67741f2a;sharingd;UUID", whereFroms: ["Ana’s iPhone"])
            == .init(source: "Ana’s iPhone"))
        #expect(AirDropDetector.origin(quarantine: "0083;67741f2a;sharingd;UUID", whereFroms: ["https://x.test/a"])
            == .init(source: nil))
        #expect(AirDropDetector.origin(quarantine: "0081;67741f2a;Safari;UUID", whereFroms: ["Ana’s iPhone"]) == nil)
        #expect(AirDropDetector.origin(quarantine: nil, whereFroms: ["Ana’s iPhone"]) == nil)
    }

    @Test("Real xattrs on a temp file")
    func xattr() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pn-airdrop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("IMG_2041.heic")
        try Data("x".utf8).write(to: file)
        #expect(AirDropDetector.origin(ofFileAt: file) == nil)
        try setXattr(file, AirDropDetector.quarantineAttribute, Data("0083;67741f2a;sharingd;5B0E1C1E-0000-4000-8000-000000000001".utf8))
        let plist = try PropertyListSerialization.data(fromPropertyList: ["Ana’s iPhone"], format: .binary, options: 0)
        try setXattr(file, AirDropDetector.whereFromsAttribute, plist)
        #expect(AirDropDetector.origin(ofFileAt: file) == .init(source: "Ana’s iPhone"))
    }

    @Test("Bursts within 2 s share one peek with a count and actions")
    func burst() throws {
        var l = AirDropLogic()
        let a = try #require(l.received(path: "/d/IMG_1.heic", source: "Ana’s iPhone", at: t0).upserts.first)
        #expect(a.id == "devices.airdrop" && a.renderer == "airdrop.received")
        #expect(a.content.title == "IMG_1.heic from Ana’s iPhone")
        #expect(a.lifetime == .transient(seconds: 5))
        #expect(a.actions.map(\.id) == ["open", "reveal"])
        #expect(a.content.meta["path"] == "/d/IMG_1.heic" && a.content.meta["count"] == "1")
        let b = try #require(l.received(path: "/d/IMG_2.heic", source: nil, at: t0 + 1.5).upserts.first)
        #expect(b.content.title == "2 files from Ana’s iPhone")
        #expect(b.content.meta["count"] == "2" && b.startedAt == t0)
        let c = try #require(l.received(path: "/d/doc.pdf", source: nil, at: t0 + 10).upserts.first)
        #expect(c.content.title == "doc.pdf from AirDrop")
        var off = AirDropLogic()
        off.mode = .off
        #expect(off.received(path: "/d/x", source: nil, at: t0).isEmpty)
    }

    @Test("Watcher scan picks up only new AirDrop files in its folder")
    @MainActor
    func watcher() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pn-dl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("old".utf8).write(to: dir.appendingPathComponent("old.txt"))
        let w = AirDropWatcher(folder: dir)
        let sink = FakeSink()
        try await w.start(sink: sink)
        let browser = dir.appendingPathComponent("web.zip")
        try Data("w".utf8).write(to: browser)
        try setXattr(browser, AirDropDetector.quarantineAttribute, Data("0081;67741f2a;Safari;U".utf8))
        let dropped = dir.appendingPathComponent("photo.heic")
        try Data("p".utf8).write(to: dropped)
        try setXattr(dropped, AirDropDetector.quarantineAttribute, Data("0083;67741f2a;sharingd;U".utf8))
        w.scan()
        let a = try #require(sink.activities[AirDropLogic.activityID])
        #expect(a.content.meta["count"] == "1")
        #expect(a.content.meta["path"]?.hasSuffix("photo.heic") == true)
        await w.stop()
    }
}

@Suite("Focus (L19) & Low Power (L11)")
struct FocusLowPowerTests {
    @Test("Focus: baseline then on/off peeks; unknown ignored")
    func focus() throws {
        var l = FocusLogic()
        l.mode = .peek
        #expect(l.update(nil, at: t0).isEmpty)
        #expect(l.update(false, at: t0).isEmpty)
        let on = try #require(l.update(true, at: t0 + 1).upserts.first)
        #expect(on.id == "devices.focus" && on.renderer == "focus.changed" && on.content.title == "Focus on")
        #expect(on.lifetime == .transient(seconds: 2) && on.showsInPeek)
        #expect(l.update(true, at: t0 + 2).isEmpty)
        #expect(l.update(false, at: t0 + 3).upserts.first?.content.title == "Focus off")
        var silent = FocusLogic()
        _ = silent.update(false, at: t0)
        #expect(silent.update(true, at: t0 + 1).upserts.first?.showsInPeek == false, "default mode is silent")
    }

    @Test("Low Power Mode on/off")
    func lowPower() throws {
        var l = LowPowerLogic()
        #expect(l.update(false, at: t0).isEmpty)
        let on = try #require(l.update(true, at: t0 + 1).upserts.first)
        #expect(on.id == "system.lowPower" && on.renderer == "lowpower" && on.content.title == "Low Power Mode on")
        #expect(on.lifetime == .transient(seconds: 2))
        #expect(l.update(false, at: t0 + 2).upserts.first?.content.title == "Low Power Mode off")
    }

    @Test("Focus service reports unavailable outside an app bundle")
    @MainActor
    func focusUnavailable() async throws {
        let f = FocusService()
        try await f.start(sink: FakeSink())
        if Bundle.main.object(forInfoDictionaryKey: "NSFocusStatusUsageDescription") == nil {
            #expect(f.availability != .available && f.isFocused == nil)
        }
        await f.stop()
    }
}

func setXattr(_ url: URL, _ name: String, _ data: Data) throws {
    let r = url.withUnsafeFileSystemRepresentation { path in
        data.withUnsafeBytes { setxattr(path!, name, $0.baseAddress, data.count, 0, 0) }
    }
    if r != 0 { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
}
