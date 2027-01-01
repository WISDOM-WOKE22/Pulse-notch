import Foundation
import Testing
@testable import PNMedia

@Suite struct SourceDetectionTests {
    @Test func bundleIDs() {
        #expect(MusicSource.detect(bundleID: "com.spotify.client") == .spotify)
        #expect(MusicSource.detect(bundleID: "com.apple.Music") == .appleMusic)
        #expect(MusicSource.detect(bundleID: "com.example.unknown") == .other)
    }

    @Test func browserSites() {
        #expect(MusicSource.detect(bundleID: "com.google.Chrome", site: "music.youtube.com") == .youTubeMusic)
        #expect(MusicSource.detect(bundleID: "com.apple.Safari", site: "open.spotify.com") == .spotify)
        #expect(MusicSource.detect(bundleID: "com.apple.Safari", site: "www.youtube.com") == .youTube)
        #expect(MusicSource.detect(bundleID: "com.apple.Safari", site: "example.com") == .other)
        #expect(MusicSource.isBrowser("com.google.Chrome.helper"))
    }

    @Test func noLogoForUnlicensedMarks() {
        #expect(MusicSource.other.logoAsset == nil)
        #expect(MusicSource.soundCloud.logoAsset == nil)
    }
}

@Suite struct PlaybackStateTests {
    @Test func extrapolatesAndClamps() {
        let t0 = Date(timeIntervalSince1970: 1000)
        let s = PlaybackState(bundleID: "com.spotify.client", track: Track(title: "A", artist: "B", duration: 100),
                              isPlaying: true, elapsed: 10, timestamp: t0)
        #expect(s.elapsed(at: t0.addingTimeInterval(5)) == 15)
        #expect(s.elapsed(at: t0.addingTimeInterval(500)) == 100)
        #expect(s.remaining(at: t0.addingTimeInterval(5)) == 85)
        var paused = s
        paused.isPlaying = false
        #expect(paused.elapsed(at: t0.addingTimeInterval(50)) == 10)
    }

    @Test func podcastsSkipLyrics() {
        #expect(Track(title: "Song", artist: "X", duration: 200).looksLikeMusic)
        #expect(!Track(title: "Episode", artist: "", duration: 200).looksLikeMusic)
        #expect(!Track(title: "Long", artist: "X", duration: 3600).looksLikeMusic)
    }
}

@Suite struct NotificationParsingTests {
    @Test func spotify() throws {
        let info: [AnyHashable: Any] = ["Player State": "Playing", "Name": "Midnight Drive", "Artist": "Neon Coast",
                                        "Album": "Afterglow", "Duration": 220_000, "Playback Position": 84.5,
                                        "Track ID": "spotify:track:abc", "Starred": false]
        guard case .state(let s) = PlayerNotifications.parseSpotify(info) else { Issue.record("no state"); return }
        #expect(s.source == .spotify)
        #expect(s.track.duration == 220)
        #expect(s.elapsed == 84.5)
        #expect(s.isPlaying)
        #expect(s.track.key == "spotify:track:abc")
    }

    @Test func stopped() {
        #expect(PlayerNotifications.parseSpotify(["Player State": "Stopped"]) == .stopped(bundleID: "com.spotify.client"))
        #expect(PlayerNotifications.parseMusic(["Player State": "Stopped"]) == .stopped(bundleID: "com.apple.Music"))
    }

    @Test func music() {
        let info: [AnyHashable: Any] = ["Player State": "Paused", "Name": "Quiet Machines", "Artist": "Lumen Field",
                                        "Total Time": 213_000, "PersistentID": 123456]
        guard case .state(let s) = PlayerNotifications.parseMusic(info) else { Issue.record("no state"); return }
        #expect(!s.isPlaying)
        #expect(s.track.duration == 213)
        #expect(s.track.id == "123456")
        #expect(s.capabilities.contains(.like))
    }

    @Test func missingTitleIgnored() {
        #expect(PlayerNotifications.parseSpotify(["Player State": "Playing"]) == nil)
    }
}

@Suite struct AppleScriptParsingTests {
    let sep = "\u{1F}"

    @Test func spotifyReply() throws {
        let text = ["playing", "Midnight Drive", "Neon Coast", "Afterglow", "220000", "12,5", "spotify:track:abc",
                    "https://i.scdn.co/image/x", "true", "false", ""].joined(separator: sep)
        let s = try #require(AppleScriptBridge.parseState(text, bundleID: "com.spotify.client", now: Date()))
        #expect(s.track.duration == 220)
        #expect(s.elapsed == 12.5)
        #expect(s.shuffle == true)
        #expect(s.repeatMode == .off)
        #expect(s.artworkURL?.host == "i.scdn.co")
    }

    @Test func musicReply() throws {
        let text = ["paused", "Quiet Machines", "Lumen Field", "Focus", "213.4", "40.0", "ABCDEF", "", "false", "all", "true"].joined(separator: sep)
        let s = try #require(AppleScriptBridge.parseState(text, bundleID: "com.apple.Music", now: Date()))
        #expect(s.track.duration == 213.4)
        #expect(s.repeatMode == .all)
        #expect(s.liked == true)
        #expect(s.artworkURL == nil)
    }

    @Test func stoppedAndShort() {
        #expect(AppleScriptBridge.parseState("stopped", bundleID: "com.apple.Music", now: Date()) == nil)
        #expect(AppleScriptBridge.parseState("a\u{1F}b", bundleID: "com.apple.Music", now: Date()) == nil)
    }

    @Test func commands() {
        #expect(AppleScriptBridge.commandBody(.previous, bundleID: "com.apple.Music") == "back track")
        #expect(AppleScriptBridge.commandBody(.seek(12.5), bundleID: "com.spotify.client") == "set player position to 12.50")
        #expect(AppleScriptBridge.commandBody(.like(true), bundleID: "com.spotify.client") == nil)
        #expect(AppleScriptBridge.commandBody(.toggle, bundleID: "com.example") == nil)
        #expect(AppleScriptBridge.commandBody(.setRepeat(.one), bundleID: "com.apple.Music") == "set song repeat to one")
    }
}

@MainActor
@Suite struct AdapterIngestTests {
    @Test func fullThenDiff() throws {
        let r = AdapterReader(location: nil)
        let full = #"{"type":"data","diff":false,"payload":{"bundleIdentifier":"com.google.Chrome","title":"Song","artist":"X","duration":200,"elapsedTime":10,"playing":true,"timestamp":1700000000}}"#
        let s1 = try #require(r.ingest(line: Data(full.utf8))?.value)
        #expect(s1.track.title == "Song")
        #expect(s1.isPlaying)
        let diff = #"{"type":"data","diff":true,"payload":{"playing":false,"elapsedTime":42}}"#
        let s2 = try #require(r.ingest(line: Data(diff.utf8))?.value)
        #expect(!s2.isPlaying)
        #expect(s2.elapsed == 42)
        #expect(s2.track.title == "Song")
        let gone = #"{"type":"data","diff":true,"payload":{"title":null}}"#
        let s3 = try #require(r.ingest(line: Data(gone.utf8)))
        #expect(s3.value == nil)
        #expect(r.ingest(line: Data(#"{"type":"other"}"#.utf8)) == nil)
    }

    @Test func safariNotItsWebProcessAndCoverBytes() throws {
        let p: [String: Any] = ["bundleIdentifier": "com.apple.WebKit.GPU", "parentApplicationBundleIdentifier": "com.apple.Safari",
                                "title": "T", "artworkData": Data([1, 2, 3]).base64EncodedString()]
        let s = try #require(AdapterReader.state(from: p, now: Date()))
        #expect(s.bundleID == "com.apple.Safari")
        #expect(s.artwork == Data([1, 2, 3]))
    }

    @Test func browserParentAndMicros() throws {
        let p: [String: Any] = ["bundleIdentifier": "com.google.Chrome.helper", "parentApplicationBundleIdentifier": "com.spotify.client",
                                "title": "T", "durationMicros": 2_000_000.0, "timestampEpochMicros": 1_700_000_000_000_000.0]
        let s = try #require(AdapterReader.state(from: p, now: Date()))
        #expect(s.source == .spotify)
        #expect(s.track.duration == 2)
        #expect(abs(s.timestamp.timeIntervalSince1970 - 1_700_000_000) < 1)
    }
}

@MainActor
@Suite struct HubTests {
    func state(_ b: String, _ title: String, playing: Bool, at t: Date) -> PlaybackState {
        PlaybackState(bundleID: b, track: Track(title: title, artist: "A", duration: 100), isPlaying: playing, elapsed: 0, timestamp: t)
    }

    @Test func newestStartedOwns() {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        var clock = Date(timeIntervalSince1970: 1000)
        hub.now = { clock }
        hub.apply(state("com.apple.Music", "One", playing: true, at: clock))
        clock += 5
        hub.apply(state("com.spotify.client", "Two", playing: true, at: clock))
        #expect(hub.owner?.bundleID == "com.spotify.client")
        // Spotify pauses: Music (still playing) takes over.
        clock += 5
        hub.apply(state("com.spotify.client", "Two", playing: false, at: clock))
        #expect(hub.owner?.bundleID == "com.apple.Music")
        #expect(hub.others.map(\.bundleID) == ["com.spotify.client"])
    }

    @Test func trackChangeFiresOnceAndKeepsArtwork() {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        var changes: [String] = []
        hub.onTrackChange = { changes.append($0.track.title) }
        let t = Date()
        hub.now = { t }
        var s = state("com.spotify.client", "One", playing: true, at: t)
        s.artwork = Data([1, 2, 3])
        hub.apply(s)
        var again = state("com.spotify.client", "One", playing: false, at: t)
        again.artwork = nil
        hub.apply(again)
        #expect(changes == ["One"])
        #expect(hub.states["com.spotify.client"]?.artwork == Data([1, 2, 3]))
        hub.apply(state("com.spotify.client", "Two", playing: true, at: t))
        #expect(changes == ["One", "Two"])
    }

    @Test func musicNotificationKeepsPosition() {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        var clock = Date(timeIntervalSince1970: 1000)
        hub.now = { clock }
        var s = state("com.apple.Music", "One", playing: true, at: clock)
        s.elapsed = 30
        hub.apply(s)
        clock += 10
        hub.apply(state("com.apple.Music", "One", playing: false, at: clock), positionKnown: false)
        #expect(hub.states["com.apple.Music"]?.elapsed == 40)
    }

    @Test func pausedExpiresAndIgnoredApps() {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        var clock = Date(timeIntervalSince1970: 1000)
        hub.now = { clock }
        hub.apply(state("com.apple.Music", "One", playing: false, at: clock))
        #expect(hub.owner != nil)
        clock += MediaHub.pausedRetention + 1
        #expect(hub.owner == nil)
        hub.ignoredApps = ["org.videolan.vlc"]
        hub.apply(state("org.videolan.vlc", "Movie", playing: true, at: clock))
        #expect(hub.states["org.videolan.vlc"] == nil)
    }
}

@Suite struct ArtworkTests {
    @Test func kMeansFindsTwoClusters() {
        let red = SIMD3<Float>(0.9, 0.1, 0.1), blue = SIMD3<Float>(0.1, 0.1, 0.9)
        let pts = Array(repeating: red, count: 60) + Array(repeating: blue, count: 40)
        let c = ArtworkCache.kMeans(pts, k: 2)
        #expect(c.count == 2)
        #expect(abs(c[0].x - 0.9) < 0.01)
        #expect(abs(c[1].z - 0.9) < 0.01)
    }
}
