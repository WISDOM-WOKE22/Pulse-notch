import AppKit
import Foundation
import Testing
@testable import PNCore
@testable import PNMedia

@MainActor
@Suite struct ArtworkLoadingTests {
    /// A 40 px red PNG standing in for a real cover.
    static let cover: Data = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 40, height: 40).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }()

    func state(_ art: Data? = nil, url: URL? = nil) -> PlaybackState {
        var s = PlaybackState(bundleID: "com.apple.Music", track: Track(title: "Afterglow", artist: "Neon Coast", album: "Night", duration: 200, id: "1"),
                              isPlaying: true, timestamp: Date(), capabilities: .basic)
        s.artwork = art
        s.artworkURL = url
        return s
    }

    func waitForArtwork(_ hub: MediaHub, icon: Bool) async {
        for _ in 0..<100 where hub.artwork == nil || hub.artworkIsAppIcon != icon { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// The bug: the title arrives first (no cover, so the app icon shows), the cover a moment later.
    @Test func coverArrivingLateReplacesTheAppIcon() async {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        hub.apply(state())
        await waitForArtwork(hub, icon: true)
        #expect(hub.artworkIsAppIcon)
        hub.apply(state(Self.cover))
        await waitForArtwork(hub, icon: false)
        #expect(hub.artwork != nil)
        #expect(!hub.artworkIsAppIcon)
    }

    @Test func coverShowsWhenPresentFromTheStart() async {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        hub.apply(state(Self.cover))
        await waitForArtwork(hub, icon: false)
        #expect(!hub.artworkIsAppIcon)
    }

    @Test func undecodableBytesFallBackToTheIcon() async {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        hub.apply(state(Data("not an image".utf8)))
        await waitForArtwork(hub, icon: true)
        #expect(hub.artworkIsAppIcon)
    }

    @Test func sourcesOnlyCountWhenNew() {
        let a = MediaHub.ArtworkSources(track: "t")
        var b = a; b.url = true
        #expect(b.adds(over: a))
        #expect(!a.adds(over: b))
        #expect(!b.adds(over: b))
        #expect(a.adds(over: nil))
        #expect(a.adds(over: MediaHub.ArtworkSources(track: "other", data: true)))
    }

    @Test func asksForArtOnlyForMusicAppsShowingTheirIcon() async {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        hub.apply(state())
        await waitForArtwork(hub, icon: true)
        #expect(hub.canAskForArtwork(hub.owner!))
        hub.apply(state(Self.cover))
        await waitForArtwork(hub, icon: false)
        #expect(!hub.canAskForArtwork(hub.owner!))
    }

    /// Music's notification, its script and the system helper give one song three different ids.
    @Test func sameSongFromAnotherReaderKeepsItsIdentityAndGetsTheCover() async {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        var changes = 0
        hub.onTrackChange = { _ in changes += 1 }
        hub.apply(state())
        await waitForArtwork(hub, icon: true)
        var fromHelper = state(Self.cover)
        fromHelper.track.id = nil
        hub.apply(fromHelper)
        await waitForArtwork(hub, icon: false)
        #expect(!hub.artworkIsAppIcon)
        #expect(changes == 1)
        #expect(hub.owner?.track.key == "1")
    }

    /// Right after a skip, players may still attach the previous song's cover.
    @Test func correctedCoverReplacesTheWrongOne() async {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        hub.apply(state(Self.cover))
        await waitForArtwork(hub, icon: false)
        let first = hub.artwork?.key
        let blue = NSImage(size: NSSize(width: 30, height: 30), flipped: false) { NSColor.blue.setFill(); $0.fill(); return true }
        hub.apply(state(blue.tiffRepresentation!))
        for _ in 0..<100 where hub.artwork?.key == first { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(hub.artwork?.key != first)
        #expect(!hub.artworkIsAppIcon)
    }

    @Test func webVideoIsNotASong() {
        func web(_ album: String, _ source: MusicSource = .other) -> PlaybackState {
            PlaybackState(bundleID: "company.thebrowser.dia", source: source, track: Track(title: "T", artist: "A", album: album), isPlaying: true)
        }
        #expect(!web("").isSong)
        #expect(web("Album").isSong)
        #expect(web("", .youTubeMusic).isSong)
        #expect(!web("Album", .youTube).isSong)
    }

    @Test func onlineCoversAreOffByDefault() {
        #expect(Settings.onlineCovers.defaultValue == false)
        #expect(MediaHub(adapter: AdapterReader(location: nil)).onlineCovers == false)
    }
}

@Suite struct CoverLookupTests {
    let json = Data("""
    {"resultCount":2,"results":[
      {"trackName":"Afterglow (Live)","artistName":"Someone Else","artworkUrl100":"https://a.example/x/100x100bb.jpg"},
      {"trackName":"Afterglow","artistName":"Neon Coast","artworkUrl100":"https://a.example/y/100x100bb.jpg"}]}
    """.utf8)

    @Test func picksTheMatchingSongAtFullSize() {
        #expect(CoverLookup.pick(json, title: "Afterglow", artist: "Neon Coast")?.absoluteString == "https://a.example/y/600x600bb.jpg")
    }

    @Test func rejectsLooseMatches() {
        #expect(CoverLookup.pick(json, title: "Sunrise", artist: "Neon Coast") == nil)
        #expect(CoverLookup.pick(json, title: "Afterglow", artist: "Nobody") == nil)
    }

    @Test func neverLooksUpVideoOrUntitledSound() {
        var s = PlaybackState(bundleID: "com.apple.Safari", track: Track(title: "Safari is playing", id: "sound:com.apple.Safari"),
                              isPlaying: true, timestamp: Date(), capabilities: [])
        #expect(!CoverLookup.canLookUp(s, soundOnly: true))
        s.track = Track(title: "Afterglow", artist: "Neon Coast", id: "x")
        #expect(CoverLookup.canLookUp(s, soundOnly: true))
    }
}
