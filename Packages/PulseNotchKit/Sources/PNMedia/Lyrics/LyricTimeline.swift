import Foundation

/// One lyrics model for every format (MUSIC.md §5.3): plain text, LRC and enhanced LRC.
///
/// Times are in track seconds. `offset` follows the LRC `[offset:]` convention: a **positive**
/// offset shows lyrics **earlier** (the lookup time is `elapsed + offset`). The per-song sync
/// nudge in `LyricsService` is applied the same way.
public struct LyricTimeline: Sendable, Equatable {
    public struct Word: Sendable, Equatable {
        public var start: TimeInterval
        public var end: TimeInterval
        /// The segment exactly as written between stamps (keeps its spaces, so syllables join).
        public var text: String

        public init(start: TimeInterval, end: TimeInterval, text: String) {
            self.start = start
            self.end = end
            self.text = text
        }
    }

    public struct Line: Sendable, Equatable {
        public var start: TimeInterval
        public var end: TimeInterval
        /// Empty for a gap / instrumental break.
        public var text: String
        /// Word timing (enhanced LRC), nil when the source has line timing only.
        public var words: [Word]?

        public init(start: TimeInterval, end: TimeInterval, text: String, words: [Word]? = nil) {
            self.start = start
            self.end = end
            self.text = text
            self.words = words
        }

        /// A blank line: an instrumental break in synced lyrics, a stanza break in plain lyrics.
        public var isGap: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    public var lines: [Line]
    public var offset: TimeInterval
    public var isSynced: Bool

    public init(lines: [Line], offset: TimeInterval = 0, isSynced: Bool) {
        self.lines = lines
        self.offset = offset
        self.isSynced = isSynced
    }

    public var hasWordTiming: Bool { lines.contains { $0.words?.isEmpty == false } }

    /// A copy with an extra offset (the user's sync nudge) added.
    public func shifted(by delta: TimeInterval) -> LyricTimeline {
        var copy = self
        copy.offset += delta
        return copy
    }

    /// The line being sung at `elapsed` (binary search, honours `offset`).
    /// nil before the first line, after the last line ends, or for unsynced lyrics.
    public func lineIndex(at elapsed: TimeInterval) -> Int? {
        guard isSynced, !lines.isEmpty else { return nil }
        let t = elapsed + offset
        // Largest i with lines[i].start <= t.
        var lo = 0, hi = lines.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].start <= t { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard found >= 0 else { return nil }
        if found == lines.count - 1, t >= lines[found].end { return nil }
        return found
    }

    /// The word being sung and how far through it the fill is (0…1). nil when the current line
    /// has no word timing. Before the line's first word, returns word 0 with fraction 0.
    public func wordProgress(at elapsed: TimeInterval) -> (line: Int, word: Int, fraction: Double)? {
        guard let li = lineIndex(at: elapsed), let words = lines[li].words, !words.isEmpty else { return nil }
        let t = elapsed + offset
        var lo = 0, hi = words.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if words[mid].start <= t { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard found >= 0 else { return (li, 0, 0) }
        let w = words[found]
        let span = w.end - w.start
        let fraction = span > 0 ? min(1, max(0, (t - w.start) / span)) : 1
        return (li, found, fraction)
    }

    /// For plain (unsynced) lyrics: which line a slow "Not synced" auto-scroll should centre on,
    /// spreading the lines evenly over the track. nil when the duration is unknown.
    public func progressLine(at elapsed: TimeInterval, duration: TimeInterval) -> Int? {
        guard !lines.isEmpty, duration > 0 else { return nil }
        let p = min(1, max(0, elapsed / duration))
        return min(lines.count - 1, Int(p * Double(lines.count)))
    }
}
