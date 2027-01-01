import Foundation
import PNCore

/// Publishes the music activities (LIVE_ACTIVITIES L12/L13, MUSIC.md §6):
/// - `media.nowPlaying` — persistent compact wings (art left, visualiser right) while something
///   is loaded; becomes a slim lyric-line banner when "lyrics in the compact island" is on (M01).
/// - `media.track` — 3 s track-changed peek; changes within 2 s show only the last song.
/// - `media.upnext` — 10 s before the end when the next song is known (M06).
@MainActor
public final class MediaService: NotchService {
    public let id = "media.nowPlaying"
    public let category = ActivityCategory.music
    public static let nowPlayingID = "media.nowPlaying"
    public static let trackID = "media.track"
    public static let upNextID = "media.upnext"

    public let hub: MediaHub
    public var trackChangePeek = true
    public var upNextPeek = true
    public var showInIsland = true { didSet { publish() } }
    /// The current lyric line, when lyrics are on and synced (set by the app from LyricsService).
    public var lyricLine: String? { didSet { if oldValue != lyricLine { publish() } } }
    public var lyricsInCompact = false { didSet { publish() } }
    /// Next song when the source knows it (Up Next provider). Drives the M06 peek and the chip.
    public var nextUp: QueueItem? { didSet { upNextShownFor = nil } }
    public var canPlayNext = false

    private weak var sink: (any ActivitySink)?
    private var lastTrackPeek: Date?
    private var upNextShownFor: String?
    private var ticker: Task<Void, Never>?
    var now: () -> Date = Date.init

    public init(hub: MediaHub) { self.hub = hub }

    public func start(sink: any ActivitySink) async throws {
        self.sink = sink
        hub.onChange = { [weak self] in self?.publish() }
        hub.onTrackChange = { [weak self] s in self?.trackChanged(s) }
        hub.start()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
        publish()
    }

    public func stop() async {
        ticker?.cancel()
        hub.stop()
        for id in [Self.nowPlayingID, Self.trackID, Self.upNextID] { sink?.remove(id: id) }
    }

    // MARK: Activities

    func publish() {
        guard let sink else { return }
        guard showInIsland, let s = hub.owner else {
            sink.remove(id: Self.nowPlayingID)
            return
        }
        let lyricMode = lyricsInCompact && lyricLine != nil && s.isPlaying
        sink.upsert(Activity(
            id: Self.nowPlayingID, kind: .nowPlaying, category: .music, lifetime: .persistent,
            style: lyricMode ? .banner : .wings,
            content: .init(title: s.track.title, subtitle: s.displaySubtitle, symbol: s.source.isVideo ? "play.rectangle" : "music.note",
                           status: s.isPlaying ? .running : .idle,
                           progress: s.track.duration > 0 ? s.elapsed(at: now()) / s.track.duration : nil,
                           meta: ["bundle": s.bundleID, "source": s.source.rawValue, "playing": s.isPlaying ? "1" : "0",
                                  "lyric": lyricMode ? (lyricLine ?? "") : ""]),
            renderer: lyricMode ? "media.lyricLine" : "media.nowPlaying",
            startedAt: s.startedAt))
    }

    func trackChanged(_ s: PlaybackState) {
        upNextShownFor = nil
        guard trackChangePeek, showInIsland, s.isPlaying, let sink else { return }
        // "Safari is playing" (no title yet) isn't news: no peek until there's a title.
        guard s.track.id?.hasPrefix("sound:") != true else { return }
        // Coalesce: within 2 s, update the same peek instead of queueing another.
        let at = now()
        let recent = lastTrackPeek.map { at.timeIntervalSince($0) < 2 } ?? false
        lastTrackPeek = at
        sink.upsert(Activity(
            id: Self.trackID, kind: .nowPlaying, category: .music, lifetime: .transient(seconds: 3), style: .banner,
            content: .init(title: s.track.title, subtitle: s.displaySubtitle, symbol: s.source.isVideo ? "play.rectangle" : "music.note", status: .running,
                           meta: ["bundle": s.bundleID, "source": s.source.rawValue, "coalesced": recent ? "1" : "0"]),
            renderer: "media.track", startedAt: at))
    }

    func tick() {
        guard let s = hub.owner, s.isPlaying else { return }
        // Progress for the compact ring/scrubber is extrapolated by the views; re-publish the
        // lyric line only (cheap) and check the up-next moment.
        guard upNextPeek, showInIsland, let next = nextUp, let remaining = s.remaining(at: now()),
              remaining <= 10, remaining > 1, upNextShownFor != s.track.key, let sink else { return }
        upNextShownFor = s.track.key
        sink.upsert(Activity(
            id: Self.upNextID, kind: .nowPlaying, category: .music, lifetime: .transient(seconds: remaining),
            style: .banner,
            content: .init(title: next.track.title, subtitle: next.track.artist, symbol: "music.note.list", status: .info,
                           trailing: "0:\(String(format: "%02d", Int(remaining)))",
                           meta: ["source": s.source.rawValue, "ends": String(now().addingTimeInterval(remaining).timeIntervalSince1970),
                                  "art": next.artworkURL?.absoluteString ?? ""]),
            actions: canPlayNext ? [ActivityAction(id: "playNow", title: "Play now", symbol: "forward.end", role: .secondary)] : [],
            renderer: "media.upnext", startedAt: now()))
    }
}
