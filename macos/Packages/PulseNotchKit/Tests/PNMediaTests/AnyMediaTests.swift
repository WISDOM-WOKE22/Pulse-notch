import Foundation
import Testing
@testable import PNMedia

@Suite struct AudioOutputTrackerTests {
    let t0 = Date(timeIntervalSince1970: 1000)

    @Test func shortSoundsNeverShow() {
        var tr = AudioOutputTracker()
        #expect(tr.update(outputting: ["com.apple.Safari"], at: t0) == nil) // nothing changed yet (empty)
        // A 1 s blip, then silence: never counted as playing.
        _ = tr.update(outputting: ["com.apple.Safari"], at: t0 + 1)
        let s = tr.update(outputting: [], at: t0 + 2)
        #expect(s == nil || s?.playing.isEmpty == true)
        #expect(tr.update(outputting: [], at: t0 + 10) == nil)
    }

    @Test func settlesPausesAndExpires() {
        var tr = AudioOutputTracker()
        _ = tr.update(outputting: ["com.apple.Safari"], at: t0)
        _ = tr.update(outputting: ["com.apple.Safari"], at: t0 + 1)
        let playing = tr.update(outputting: ["com.apple.Safari"], at: t0 + 2)
        #expect(playing?.playing == ["com.apple.Safari"])
        // Brief gap (buffering) keeps it playing.
        #expect(tr.update(outputting: [], at: t0 + 3) == nil)
        let paused = tr.update(outputting: [], at: t0 + 5.5)
        #expect(paused?.paused == ["com.apple.Safari"])
        // Sound again: playing at once (already shown), no new 2 s wait.
        #expect(tr.update(outputting: ["com.apple.Safari"], at: t0 + 6)?.playing == ["com.apple.Safari"])
        let gone = tr.update(outputting: [], at: t0 + 6 + 5 * 60)
        #expect(gone == AudioOutputTracker.Snapshot(playing: [], paused: []))
    }
}

@Suite struct PlayerTitleTests {
    let now = Date(timeIntervalSince1970: 0)

    @Test func cleansTitles() {
        #expect(PlayerTitleReader.cleanTitle("(3) Lo-fi beats to study to - YouTube", source: .youTube) == "Lo-fi beats to study to")
        #expect(PlayerTitleReader.cleanTitle("Watch Night Drive | Prime Video", source: .primeVideo) == "Night Drive")
        #expect(PlayerTitleReader.cleanTitle("Netflix: Wednesday", source: .netflix) == "Wednesday")
        #expect(PlayerTitleReader.cleanTitle("Wednesday | Netflix", source: .netflix) == "Wednesday")
        #expect(PlayerTitleReader.cleanTitle("Amazon.com: Watch The Boys | Prime Video", source: .primeVideo).contains("The Boys"))
    }

    @Test func picksTheMediaTab() {
        let rows = [
            "https://mail.example.com/inbox\u{1F}Inbox (4)",
            "https://www.netflix.com/watch/123\u{1F}Netflix",
            "https://www.primevideo.com/detail/abc\u{1F}Watch Night Drive | Prime Video",
        ].joined(separator: "\u{1E}")
        // Netflix's tab title is only "Netflix" → empty after cleaning → the Prime tab wins.
        let s = PlayerTitleReader.parseTabs(rows, bundleID: "com.apple.Safari", now: now)
        #expect(s?.source == .primeVideo)
        #expect(s?.track.title == "Night Drive")
        #expect(s?.capabilities == [])
        #expect(s?.source.isVideo == true)
    }

    @Test func unknownSitesAreIgnored() {
        let rows = "https://news.example.com/video\u{1F}Some clip"
        #expect(PlayerTitleReader.parseTabs(rows, bundleID: "com.google.Chrome", now: now) == nil)
    }

    @Test func amazonVideoPath() {
        let rows = "https://www.amazon.com/gp/video/detail/xyz\u{1F}Watch The Boys | Prime Video"
        #expect(PlayerTitleReader.parseTabs(rows, bundleID: "com.google.Chrome", now: now)?.source == .primeVideo)
    }

    @Test func parsesPlayers() {
        let s = PlayerTitleReader.parsePlayer(["playing", "Movie", "", "5400,5", "61"].joined(separator: AppleScriptBridge.sep),
                                              bundleID: "org.videolan.vlc", now: now)
        #expect(s?.isPlaying == true)
        #expect(s?.track.duration == 5400.5)
        #expect(s?.elapsed == 61)
        #expect(s?.capabilities == [.playPause, .seek])
        #expect(PlayerTitleReader.parsePlayer("", bundleID: "org.videolan.vlc", now: now) == nil)
        #expect(PlayerTitleReader.canRead("com.apple.Safari") && !PlayerTitleReader.canControl("com.apple.Safari"))
        #expect(PlayerTitleReader.commandScript(.seek(30), bundleID: "com.apple.QuickTimePlayerX", elapsed: 0) != nil)
        #expect(PlayerTitleReader.commandScript(.next, bundleID: "com.apple.TV", elapsed: 0) == nil)
    }

    @Test func videoSources() {
        #expect(MusicSource.detect(bundleID: "com.apple.Safari", site: "www.netflix.com") == .netflix)
        #expect(MusicSource.detect(bundleID: "com.colliderli.iina") == .iina)
        #expect(MusicSource.netflix.isVideo && !MusicSource.spotify.isVideo)
    }
}

@MainActor
@Suite struct AnyMediaHubTests {
    @Test func soundOnlyPlayersComeAndGo() {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        let t = Date(timeIntervalSince1970: 1000)
        hub.now = { t }
        hub.applyOutput(.init(playing: ["org.example.player"], paused: []))
        let s = hub.states["org.example.player"]
        #expect(s?.track.id == "sound:org.example.player")
        #expect(s?.isPlaying == true)
        #expect(hub.soundOnly.contains("org.example.player"))
        #expect(!hub.canControl(s!))
        #expect(!hub.hasLyrics(s!))
        // Paused, then gone.
        hub.applyOutput(.init(playing: [], paused: ["org.example.player"]))
        #expect(hub.states["org.example.player"]?.isPlaying == false)
        hub.applyOutput(.init(playing: [], paused: []))
        #expect(hub.states["org.example.player"] == nil)
    }

    @Test func richerReadersWin() {
        let hub = MediaHub(adapter: AdapterReader(location: nil))
        let t = Date(timeIntervalSince1970: 1000)
        hub.now = { t }
        // Music and Spotify are never replaced by the sound reader.
        hub.applyOutput(.init(playing: ["com.spotify.client"], paused: []))
        #expect(hub.states["com.spotify.client"] == nil)
        // A real report replaces the "is playing" placeholder and is kept when the sound stops.
        hub.applyOutput(.init(playing: ["org.example.player"], paused: []))
        hub.apply(PlaybackState(bundleID: "org.example.player", track: Track(title: "Real", artist: "A"), isPlaying: true, timestamp: t))
        #expect(!hub.soundOnly.contains("org.example.player"))
        hub.applyOutput(.init(playing: [], paused: []))
        #expect(hub.states["org.example.player"]?.track.title == "Real")
    }
}
