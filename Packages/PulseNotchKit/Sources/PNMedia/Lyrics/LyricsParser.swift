import Foundation

/// Parses plain lyrics, LRC and enhanced LRC into a `LyricTimeline` (MUSIC.md §5.3).
///
/// LRC rules handled:
/// - `[mm:ss]`, `[mm:ss.x]`, `[mm:ss.xx]`, `[mm:ss.xxx]` and `[mm:ss:xx]` stamps; minutes may exceed 99.
/// - Several stamps on one line (`[00:12.00][00:45.10]Chorus`) repeat the line at each time.
/// - `[offset:+/-ms]` sets `offset` (positive = lyrics earlier); other metadata tags
///   (`[ar:]`, `[ti:]`, `[al:]`, `[by:]`, `[length:]`, `[re:]`, `[ve:]`, `[#:]` …) are ignored.
/// - A stamped empty line is kept as a gap (instrumental break). Unstamped lines are dropped.
/// - Enhanced LRC word stamps `<mm:ss.xx>`; a trailing stamp marks the last word's end.
/// - Line end = next line's start; the last line ends at the track duration when known
///   (and later than its start), otherwise 5 s after it starts.
public enum LyricsParser {
    static let lastLineFallback: TimeInterval = 5

    /// LRC when the text has at least one timed line, plain otherwise.
    public static func parse(_ text: String, duration: TimeInterval = 0) -> LyricTimeline {
        parseLRC(text, duration: duration) ?? parsePlain(text)
    }

    /// Plain lyrics: one line per text line, blank lines kept as stanza gaps, times all zero.
    /// Leading and trailing blank lines are trimmed.
    public static func parsePlain(_ text: String) -> LyricTimeline {
        var rows = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        while rows.first?.isEmpty == true { rows.removeFirst() }
        while rows.last?.isEmpty == true { rows.removeLast() }
        return LyricTimeline(lines: rows.map { .init(start: 0, end: 0, text: $0) }, offset: 0, isSynced: false)
    }

    /// nil when the text contains no timed line.
    public static func parseLRC(_ text: String, duration: TimeInterval = 0) -> LyricTimeline? {
        var offset: TimeInterval = 0
        // (start, order, text, words) — `order` keeps the sort stable for equal stamps.
        var raw: [(start: TimeInterval, order: Int, text: String, words: [LyricTimeline.Word]?)] = []
        var order = 0

        let rows = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        for row in rows {
            var rest = Substring(row.trimmingCharacters(in: .whitespaces))
            var stamps: [TimeInterval] = []
            var isMetadata = false
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let t = timestamp(tag) {
                    stamps.append(t)
                } else if let colon = tag.firstIndex(of: ":") {
                    let key = tag[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    if key == "offset" {
                        let value = tag[tag.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        if let ms = Double(value.replacingOccurrences(of: "+", with: "")) { offset = ms / 1000 }
                    }
                    isMetadata = true
                    break
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            guard !isMetadata, !stamps.isEmpty else { continue }

            let (lineText, words) = parseWords(String(rest))
            let primary = stamps[0]
            for s in stamps {
                // Word stamps are absolute for the first occurrence; shift them for repeats.
                let shifted = words.map { $0.map { LyricTimeline.Word(start: $0.start + s - primary, end: $0.end + s - primary, text: $0.text) } }
                raw.append((s, order, lineText, shifted))
                order += 1
            }
        }
        guard !raw.isEmpty else { return nil }
        raw.sort { $0.start != $1.start ? $0.start < $1.start : $0.order < $1.order }

        var lines: [LyricTimeline.Line] = []
        lines.reserveCapacity(raw.count)
        for (i, r) in raw.enumerated() {
            let end: TimeInterval
            if i + 1 < raw.count {
                end = raw[i + 1].start
            } else if duration > r.start {
                end = duration
            } else {
                end = r.start + lastLineFallback
            }
            var words = r.words
            if var w = words, !w.isEmpty {
                // An open last word ends with the line.
                if w[w.count - 1].end.isNaN { w[w.count - 1].end = max(end, w[w.count - 1].start) }
                words = w
            }
            lines.append(.init(start: r.start, end: end, text: r.text, words: words))
        }
        return LyricTimeline(lines: lines, offset: offset, isSynced: true)
    }

    /// Splits `<00:01.00>Hel<00:01.20>lo <00:01.50>` into words. Returns the stamp-free line text
    /// and the words (nil when the text has no word stamps). The last word's end is NaN when no
    /// trailing stamp closes it; `parseLRC` fills it with the line end.
    static func parseWords(_ text: String) -> (String, [LyricTimeline.Word]?) {
        guard text.contains("<") else { return (text.trimmingCharacters(in: .whitespaces), nil) }
        var segments: [(TimeInterval, String)] = []
        var leading = ""
        var rest = Substring(text)
        var current: (TimeInterval, String)?
        while !rest.isEmpty {
            if rest.first == "<", let close = rest.firstIndex(of: ">"),
               let t = timestamp(rest[rest.index(after: rest.startIndex)..<close]) {
                if let c = current { segments.append(c) }
                current = (t, "")
                rest = rest[rest.index(after: close)...]
            } else {
                let ch = rest.removeFirst()
                if current != nil { current!.1.append(ch) } else { leading.append(ch) }
            }
        }
        if let c = current { segments.append(c) }
        guard !segments.isEmpty else { return (text.trimmingCharacters(in: .whitespaces), nil) }

        var words: [LyricTimeline.Word] = []
        for seg in segments {
            let isTrailingClose = seg.1.trimmingCharacters(in: .whitespaces).isEmpty
            if isTrailingClose {
                // A stamp with no text after it closes the previous word.
                if let last = words.indices.last, words[last].end.isNaN { words[last].end = seg.0 }
                continue
            }
            if let last = words.indices.last, words[last].end.isNaN { words[last].end = seg.0 }
            words.append(.init(start: seg.0, end: .nan, text: seg.1))
        }
        let lineText = (leading + words.map(\.text).joined())
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return (lineText, words.isEmpty ? nil : words)
    }

    /// `mm:ss`, `mm:ss.f…`, `mm:ss:ff` → seconds.
    static func timestamp(_ s: Substring) -> TimeInterval? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              !parts[0].isEmpty, parts[0].allSatisfy(\.isASCII), let minutes = Int(parts[0]), minutes >= 0 else { return nil }
        var secPart = parts[1]
        var fraction: Substring = ""
        if parts.count == 3 {
            fraction = parts[2]
        } else if let dot = secPart.firstIndex(of: ".") {
            fraction = secPart[secPart.index(after: dot)...]
            secPart = secPart[..<dot]
        }
        guard !secPart.isEmpty, secPart.count <= 2, let seconds = Int(secPart), seconds < 60,
              fraction.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let frac = fraction.isEmpty ? 0 : (Double("0." + fraction) ?? 0)
        return Double(minutes * 60 + seconds) + frac
    }
}
