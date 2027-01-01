import Foundation
import Testing
@testable import PNMedia

// MARK: - Helpers

private func fixture(_ name: String) throws -> Data {
    let base = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return try Data(contentsOf: base.appending(path: "lyrics").appending(path: name))
}

/// Records requests and answers from a handler. No network.
private final class StubTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data, [String: String])
    private let lock = NSLock()
    private var handler: Handler
    private var _requests: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { _requests } }

    init(_ handler: @escaping Handler) { self.handler = handler }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let h = lock.withLock { _requests.append(request); return handler }
        let (status, data, headers) = try h(request)
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!)
    }
}

private func query(_ r: URLRequest) -> [String: String] {
    var out: [String: String] = [:]
    for i in URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [] { out[i.name] = i.value }
    return out
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t = Date(timeIntervalSince1970: 1_000_000)
    var now: Date { lock.withLock { t } }
    func advance(_ s: TimeInterval) { lock.withLock { t += s } }
}

private let neon = Track(title: "Neon Harbor", artist: "The Placeholders", album: "Test Signals", duration: 201)

// MARK: - Parser

@Suite("LyricsParser")
struct LyricsParserTests {
    @Test func plainKeepsStanzaGaps() {
        let t = LyricsParser.parse("\nOne\nTwo\n\nThree\n\n")
        #expect(!t.isSynced)
        #expect(t.lines.map(\.text) == ["One", "Two", "", "Three"])
        #expect(t.lines[2].isGap)
        #expect(t.lineIndex(at: 10) == nil)
    }

    @Test func lrcBasicsMetadataAndEnds() throws {
        let lrc = "[ar:Someone]\n[ti:Song]\n[length:03:00]\n[00:01.00]First\n[00:04.50]Second\n[01:02.345]Third"
        let t = try #require(LyricsParser.parseLRC(lrc, duration: 70))
        #expect(t.isSynced)
        #expect(t.lines.map(\.text) == ["First", "Second", "Third"])
        #expect(t.lines[0].end == 4.5)
        #expect(abs(t.lines[2].start - 62.345) < 0.0001)
        #expect(t.lines[2].end == 70) // last line runs to the track duration
        let noDuration = try #require(LyricsParser.parseLRC(lrc))
        #expect(abs(noDuration.lines[2].end - 67.345) < 0.0001) // +5 s fallback
    }

    @Test func timestampFormats() {
        #expect(LyricsParser.timestamp("01:02") == 62)
        #expect(LyricsParser.timestamp("01:02.5") == 62.5)
        #expect(LyricsParser.timestamp("01:02.50") == 62.5)
        #expect(LyricsParser.timestamp("01:02:50") == 62.5)
        #expect(LyricsParser.timestamp("120:00.00") == 7200)
        #expect(LyricsParser.timestamp("ar:Name") == nil)
        #expect(LyricsParser.timestamp("00:75.00") == nil)
    }

    @Test func multipleStampsRepeatTheLineSorted() throws {
        let t = try #require(LyricsParser.parseLRC("[00:30.00][00:10.00]Chorus\n[00:20.00]Verse"))
        #expect(t.lines.map(\.text) == ["Chorus", "Verse", "Chorus"])
        #expect(t.lines.map(\.start) == [10, 20, 30])
    }

    @Test func emptyStampedLinesAreGaps() throws {
        let t = try #require(LyricsParser.parseLRC("[00:01.00]Sing\n[00:05.00]\n[00:20.00]Again"))
        #expect(t.lines.count == 3)
        #expect(t.lines[1].isGap)
        #expect(t.lineIndex(at: 10) == 1)
    }

    @Test func offsetTagShiftsLookup() throws {
        let t = try #require(LyricsParser.parseLRC("[offset:+500]\n[00:10.00]A\n[00:20.00]B"))
        #expect(t.offset == 0.5)
        #expect(t.lineIndex(at: 9.6) == 0)   // 9.6 + 0.5 ≥ 10
        #expect(t.lineIndex(at: 9.4) == nil)
        let neg = try #require(LyricsParser.parseLRC("[offset:-250]\n[00:10.00]A"))
        #expect(neg.offset == -0.25)
    }

    @Test func enhancedWordStamps() throws {
        let lrc = "[00:10.00]<00:10.00>Hel<00:10.50>lo <00:11.00>world<00:12.00>\n[00:15.00]<00:15.00>Next <00:16.00>line"
        let t = try #require(LyricsParser.parseLRC(lrc))
        #expect(t.hasWordTiming)
        let words = try #require(t.lines[0].words)
        #expect(t.lines[0].text == "Hello world")
        #expect(words.map(\.text) == ["Hel", "lo ", "world"])
        #expect(words.map(\.start) == [10, 10.5, 11])
        #expect(words.map(\.end) == [10.5, 11, 12])
        // Open last word ends with the line (+5 s fallback for the last line).
        #expect(t.lines[1].words?.last?.end == 20)

        let p = try #require(t.wordProgress(at: 11.5))
        #expect(p.line == 0 && p.word == 2)
        #expect(abs(p.fraction - 0.5) < 0.0001)
        let filled = try #require(t.wordProgress(at: 13))
        #expect(filled.word == 2 && filled.fraction == 1)
        #expect(t.wordProgress(at: 5) == nil)
    }

    @Test func wordProgressNilWithoutWordTiming() throws {
        let t = try #require(LyricsParser.parseLRC("[00:01.00]Line"))
        #expect(t.wordProgress(at: 2) == nil)
    }

    @Test func lineIndexBinarySearchEdges() throws {
        let lrc = (0..<200).map { String(format: "[%02d:%02d.00]L%d", $0 / 60, $0 % 60, $0) }.joined(separator: "\n")
        let t = try #require(LyricsParser.parseLRC(lrc))
        #expect(t.lineIndex(at: -1) == nil)
        #expect(t.lineIndex(at: 0) == 0)
        #expect(t.lineIndex(at: 99.99) == 99)
        #expect(t.lineIndex(at: 100) == 100)
        #expect(t.lineIndex(at: 199) == 199)
        #expect(t.lineIndex(at: 204) == nil) // past the last line's end
        #expect(t.shifted(by: 1).lineIndex(at: 99.5) == 100)
    }

    @Test func progressLineForPlainLyrics() {
        let t = LyricsParser.parsePlain("a\nb\nc\nd")
        #expect(t.progressLine(at: 0, duration: 100) == 0)
        #expect(t.progressLine(at: 50, duration: 100) == 2)
        #expect(t.progressLine(at: 100, duration: 100) == 3)
        #expect(t.progressLine(at: 10, duration: 0) == nil)
    }

    @Test func parseFallsBackToPlainWithoutStamps() {
        #expect(LyricsParser.parse("[ar:x]\nJust words").isSynced == false)
        #expect(LyricsParser.parse("[00:01.00]x").isSynced)
    }
}

// MARK: - TitleNormalizer

@Suite("TitleNormalizer")
struct TitleNormalizerTests {
    @Test(arguments: [
        ("Song (feat. Someone)", "Song"),
        ("Song feat. Someone Else", "Song"),
        ("Song ft. Someone", "Song"),
        ("Song (featuring A & B)", "Song"),
        ("Song (with Guest)", "Song"),
        ("Song (Remastered 2011)", "Song"),
        ("Song - Remastered 2009", "Song"),
        ("Song - 2011 Remaster", "Song"),
        ("Song - Live", "Song"),
        ("Song - Live at Wembley 1986", "Song"),
        ("Song (Live)", "Song"),
        ("Song (Radio Edit)", "Song"),
        ("Song (Explicit)", "Song"),
        ("Song [Official Audio]", "Song"),
        ("Song [Remastered] (feat. X)", "Song"),
        ("Song - Single Version", "Song"),
        ("Song - Mono Version", "Song"),
        ("Song - From \"Some Film\"", "Song"),
        ("Song (2015 Remaster) - Radio Edit", "Song"),
        ("Twenty-One Song - Acoustic Version", "Twenty-One Song"),
        ("Don't Stop (Me Now)", "Don't Stop (Me Now)"),
        ("Song - Part 2", "Song - Part 2"),
        ("  Spaced   Out  ", "Spaced Out"),
        ("(Live)", "(Live)"),
    ])
    func titles(_ input: String, _ expected: String) {
        #expect(TitleNormalizer.normalize(title: input) == expected)
    }

    @Test func artists() {
        #expect(TitleNormalizer.normalize(artist: "Main Artist feat. Guest") == "Main Artist")
        #expect(TitleNormalizer.normalize(artist: "Main Artist (ft. Guest)") == "Main Artist")
        #expect(TitleNormalizer.normalize(artist: "Simon & Garfunkel") == "Simon & Garfunkel")
    }

    @Test func albumsAndMatchKey() {
        #expect(TitleNormalizer.normalize(album: "Album (Deluxe Edition)") == "Album")
        #expect(TitleNormalizer.matchKey("Beyoncé  Live") == TitleNormalizer.matchKey("beyonce live"))
    }
}

// MARK: - LRCLIBProvider

@Suite("LRCLIBProvider")
struct LRCLIBProviderTests {
    @Test func getAcceptsCloseDurationAndSendsUserAgent() async throws {
        let body = try fixture("get-synced.json")
        let stub = StubTransport { _ in (200, body, [:]) }
        let p = LRCLIBProvider(version: "1.2.3", transport: stub)
        let track = Track(title: "Neon Harbor (feat. Guest) - Remastered 2020", artist: "The Placeholders",
                          album: "Test Signals", duration: 200.6)
        let result = try await p.lookup(track)
        guard case .synced(let t) = result else { Issue.record("expected synced, got \(result)"); return }
        #expect(t.lines.count == 5)
        #expect(t.lines[2].isGap)
        #expect(t.lines.last?.end == 200.6)
        #expect(p.attribution == "LRCLIB")

        let req = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(req.url?.path == "/api/get")
        #expect(req.value(forHTTPHeaderField: "User-Agent") == "PulseNotch/1.2.3 (https://pulsenotch.app)")
        let q = query(req)
        #expect(q["track_name"] == "Neon Harbor")
        #expect(q["artist_name"] == "The Placeholders")
        #expect(q["album_name"] == "Test Signals")
        #expect(q["duration"] == "201")
    }

    @Test func durationMismatchFallsBackToSearchClosestWithin3s() async throws {
        let get = try fixture("get-duration-mismatch.json")
        let search = try fixture("search-results.json")
        let stub = StubTransport { r in r.url!.path == "/api/get" ? (200, get, [:]) : (200, search, [:]) }
        let result = try await LRCLIBProvider(version: "1", transport: stub).lookup(neon)
        guard case .synced(let t) = result else { Issue.record("expected synced"); return }
        #expect(t.lines.first?.text == "Closest match")
        #expect(stub.requests.map(\.url!.path) == ["/api/get", "/api/search"])
        #expect(query(stub.requests[1])["track_name"] == "Neon Harbor")
    }

    @Test func notFoundOn404AndNoCloseSearchMatch() async throws {
        let far = try fixture("search-no-close-match.json")
        let stub = StubTransport { r in r.url!.path == "/api/get" ? (404, Data(#"{"code":404}"#.utf8), [:]) : (200, far, [:]) }
        #expect(try await LRCLIBProvider(version: "1", transport: stub).lookup(neon) == .notFound)

        let all404 = StubTransport { _ in (404, Data(), [:]) }
        #expect(try await LRCLIBProvider(version: "1", transport: all404).lookup(neon) == .notFound)
    }

    @Test func instrumentalAndPlain() async throws {
        let inst = try fixture("get-instrumental.json")
        let s1 = StubTransport { _ in (200, inst, [:]) }
        #expect(try await LRCLIBProvider(version: "1", transport: s1)
            .lookup(Track(title: "Interlude (Static)", artist: "The Placeholders", duration: 95)) == .instrumental)

        let plain = try fixture("get-plain-only.json")
        let s2 = StubTransport { _ in (200, plain, [:]) }
        let r = try await LRCLIBProvider(version: "1", transport: s2)
            .lookup(Track(title: "Paper Kites", artist: "The Placeholders", duration: 181))
        guard case .plain(let t) = r else { Issue.record("expected plain"); return }
        #expect(!t.isSynced && t.lines.count == 2)
    }

    @Test func unknownDurationSkipsGet() async throws {
        let search = try fixture("search-results.json")
        let stub = StubTransport { _ in (200, search, [:]) }
        let r = try await LRCLIBProvider(version: "1", transport: stub).lookup(Track(title: "Neon Harbor", artist: "The Placeholders"))
        #expect(stub.requests.map(\.url!.path) == ["/api/search"])
        guard case .synced = r else { Issue.record("expected synced"); return }
    }

    @Test func errorsAreTyped() async throws {
        let s429 = StubTransport { _ in (429, Data(), ["Retry-After": "30"]) }
        await #expect(throws: LyricsProviderError.rateLimited(retryAfter: 30)) {
            try await LRCLIBProvider(version: "1", transport: s429).lookup(neon)
        }
        let s503 = StubTransport { _ in (503, Data(), [:]) }
        await #expect(throws: LyricsProviderError.server(status: 503)) {
            try await LRCLIBProvider(version: "1", transport: s503).lookup(neon)
        }
        let junk = StubTransport { _ in (200, Data("nope".utf8), [:]) }
        await #expect(throws: LyricsProviderError.invalidResponse) {
            try await LRCLIBProvider(version: "1", transport: junk).lookup(neon)
        }
    }

    @Test func clientSideTokenBucket() async throws {
        let clock = TestClock()
        let bucket = TokenBucket(capacity: 2, perMinute: 60, now: { clock.now })
        let body = try fixture("get-synced.json")
        let stub = StubTransport { _ in (200, body, [:]) }
        let p = LRCLIBProvider(version: "1", transport: stub, rateLimiter: bucket)
        _ = try await p.lookup(neon)
        _ = try await p.lookup(neon)
        await #expect(throws: LyricsProviderError.clientRateLimited) { try await p.lookup(neon) }
        clock.advance(1) // 1 token/s
        _ = try await p.lookup(neon)
        #expect(stub.requests.count == 3)
    }

    @Test func defaultBucketAllows90PerMinute() async {
        let clock = TestClock()
        let bucket = TokenBucket(now: { clock.now })
        var ok = 0
        for _ in 0..<100 where await bucket.take() { ok += 1 }
        #expect(ok == 90)
    }
}

// MARK: - LyricsCache

@Suite("LyricsCache")
struct LyricsCacheTests {
    @Test func keyRoundsDurationAndNormalises() {
        var c = LyricsCache()
        c.put(.instrumental, for: Track(title: "Song (Remastered 2011)", artist: "A", album: "B", duration: 200.4))
        #expect(c.get(Track(title: "song", artist: "a", album: "b", duration: 200.9)) == .instrumental)
        #expect(c.get(Track(title: "song", artist: "a", album: "b", duration: 205)) == nil)
    }

    @Test func lruEvictsOldest() {
        var c = LyricsCache(capacity: 30)
        let tracks = (0..<31).map { Track(title: "T\($0)", artist: "A", duration: 100) }
        let synced = LyricsResult.synced(LyricsParser.parse("[00:01.00]x"))
        for t in tracks.prefix(30) { c.put(synced, for: t) }
        _ = c.get(tracks[0]) // touch: T1 is now the oldest
        c.put(synced, for: tracks[30])
        #expect(c.count == 30)
        #expect(c.get(tracks[0]) != nil)
        #expect(c.get(tracks[1]) == nil)
    }

    @Test func missesExpireAfterAnHourHitsDoNot() {
        let clock = TestClock()
        var c = LyricsCache(now: { clock.now })
        let a = Track(title: "A", artist: "x", duration: 100)
        let b = Track(title: "B", artist: "x", duration: 100)
        let d = Track(title: "D", artist: "x", duration: 100)
        c.put(.notFound, for: a)
        c.put(.instrumental, for: b)
        c.put(.plain(LyricsParser.parsePlain("x")), for: d)
        clock.advance(3599)
        #expect(c.get(a) == .notFound)
        clock.advance(2)
        #expect(c.get(a) == nil)
        #expect(c.get(b) == nil)
        #expect(c.get(d) != nil)
        c.clear()
        #expect(c.count == 0)
    }
}

// MARK: - LyricsService

/// Provider whose answers the test releases one by one.
private actor ControlledProvider: LyricsProvider {
    nonisolated var attribution: String { "LRCLIB" }
    private var waiting: [String: CheckedContinuation<LyricsResult, any Error>] = [:]
    private(set) var calls: [String] = []
    var immediate: [String: LyricsResult] = [:]

    func setImmediate(_ title: String, _ r: LyricsResult) { immediate[title] = r }

    func lookup(_ track: Track) async throws -> LyricsResult {
        calls.append(track.title)
        if let r = immediate[track.title] { return r }
        return try await withCheckedThrowingContinuation { waiting[track.title] = $0 }
    }

    func resolve(_ title: String, _ r: LyricsResult) { waiting.removeValue(forKey: title)?.resume(returning: r) }
    func fail(_ title: String, _ e: any Error) { waiting.removeValue(forKey: title)?.resume(throwing: e) }
    func isWaiting(_ title: String) -> Bool { waiting[title] != nil }
}

@MainActor
private func waitUntil(_ cond: @escaping () async -> Bool) async {
    for _ in 0..<500 where !(await cond()) { try? await Task.sleep(for: .milliseconds(2)) }
}

@Suite("LyricsService") @MainActor
struct LyricsServiceTests {
    let synced = LyricsResult.synced(LyricsParser.parse("[00:01.00]One\n[00:05.00]Two"))

    @Test func offByDefaultAndSkipsNonMusic() async {
        let p = ControlledProvider()
        await p.setImmediate("Neon Harbor", synced)
        let s = LyricsService(provider: p)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        #expect(s.state == .off)
        s.enabled = true
        // Enabling picks up the song that is already playing.
        #expect(s.state == .loading)
        let podcast = Track(title: "Episode 1", artist: "Show", duration: 3600)
        s.load(for: podcast, source: .applePodcastsApp, spotifyWebAPIConnected: false)
        #expect(s.state == .off)
        s.load(for: Track(title: "Video", artist: "", duration: 200), source: .youTube, spotifyWebAPIConnected: false)
        #expect(s.state == .off)
        let calls = await p.calls
        #expect(!calls.contains("Episode 1") && !calls.contains("Video"))
    }

    @Test func spotifyPolicyBlocksOnlyWhenWebAPIConnected() async {
        let p = ControlledProvider()
        await p.setImmediate("Neon Harbor", synced)
        let s = LyricsService(provider: p, enabled: true)
        s.load(for: neon, source: .spotify, spotifyWebAPIConnected: true)
        #expect(s.state == .blockedByPolicy)
        #expect(await p.calls.isEmpty)
        s.load(for: neon, source: .spotify, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        #expect(s.state == synced.asState)
        #expect(s.attribution == "LRCLIB")
    }

    @Test func cacheHitAvoidsSecondLookup() async {
        let p = ControlledProvider()
        await p.setImmediate("Neon Harbor", synced)
        await p.setImmediate("Other", .notFound)
        let s = LyricsService(provider: p, enabled: true)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        s.load(for: Track(title: "Other", artist: "X", duration: 100), source: .appleMusic, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        #expect(s.state == .notFound)
        #expect(s.attribution == nil)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        #expect(s.state == synced.asState) // synchronously from cache
        #expect(await p.calls == ["Neon Harbor", "Other"])
    }

    @Test func staleResultNeverLands() async {
        let p = ControlledProvider()
        let s = LyricsService(provider: p, enabled: true)
        let second = Track(title: "Second", artist: "X", duration: 100)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        let firstLoad = s.currentLoad
        await waitUntil { await p.isWaiting("Neon Harbor") }
        s.load(for: second, source: .appleMusic, spotifyWebAPIConnected: false)
        await waitUntil { await p.isWaiting("Second") }
        // The first song answers late.
        await p.resolve("Neon Harbor", synced)
        await firstLoad?.value
        #expect(s.state == .loading)
        #expect(s.currentTrack == second)
        await p.resolve("Second", .instrumental)
        await s.currentLoad?.value
        #expect(s.state == .instrumental)
    }

    @Test func failureIsReportedAndRetryable() async {
        let p = ControlledProvider()
        let s = LyricsService(provider: p, enabled: true)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        await waitUntil { await p.isWaiting("Neon Harbor") }
        await p.fail("Neon Harbor", LyricsProviderError.rateLimited(retryAfter: 10))
        await s.currentLoad?.value
        guard case .failed(let msg) = s.state else { Issue.record("expected failed"); return }
        #expect(msg.contains("Too many"))
        await p.setImmediate("Neon Harbor", synced)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false) // same song after failure → retried
        await s.currentLoad?.value
        #expect(s.state == synced.asState)
    }

    @Test func sameSongIsNoOpWhileLoaded() async {
        let p = ControlledProvider()
        await p.setImmediate("Neon Harbor", synced)
        let s = LyricsService(provider: p, enabled: true, cache: LyricsCache(capacity: 0))
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        #expect(await p.calls.count == 1)
    }

    @Test func disablingClearsCacheAndState() async {
        let p = ControlledProvider()
        await p.setImmediate("Neon Harbor", synced)
        let s = LyricsService(provider: p, enabled: true)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        s.enabled = false
        #expect(s.state == .off)
        #expect(s.attribution == nil)
        s.enabled = true // reloads the current song; cache was cleared → second lookup
        await s.currentLoad?.value
        #expect(await p.calls.count == 2)
        #expect(s.state == synced.asState)
    }

    @Test func nudgeIsPerSongAndAppliedToTimeline() async throws {
        let p = ControlledProvider()
        await p.setImmediate("Neon Harbor", synced)
        await p.setImmediate("Other", synced)
        let s = LyricsService(provider: p, enabled: true)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        s.nudge(by: 1)
        s.nudge(by: 1)
        #expect(s.nudge == 1.0)
        let t = try #require(s.timeline)
        #expect(t.lineIndex(at: 4.0) == 1) // 4.0 + 1.0 ≥ 5
        let other = Track(title: "Other", artist: "X", duration: 100)
        s.load(for: other, source: .appleMusic, spotifyWebAPIConnected: false)
        await s.currentLoad?.value
        #expect(s.nudge == 0)
        s.nudge(by: -1)
        #expect(s.nudge == -0.5)
        s.load(for: neon, source: .appleMusic, spotifyWebAPIConnected: false)
        #expect(s.nudge == 1.0) // remembered for the session
        s.resetNudge()
        #expect(s.nudge == 0)
    }
}

private extension LyricsResult {
    var asState: LyricsState {
        switch self {
        case .synced(let t): .synced(t)
        case .plain(let t): .plain(t)
        case .instrumental: .instrumental
        case .notFound: .notFound
        }
    }
}
