import Foundation

/// Cleans player titles before a lyrics lookup (MUSIC.md §5.2): `feat.` credits, remaster and
/// edition notes, live / radio edit / explicit tags, square-bracket notes and trailing
/// `- … Version` suffixes. Duration matching (±2 s / ±3 s) protects against over-stripping.
public enum TitleNormalizer {
    /// Words that mark a bracketed group or dash suffix as an edition note, not part of the title.
    static let editionWords = "feat|ft|featuring|with|remaster|remastered|remasterizado|live|radio edit|edit|explicit|clean|version|mono|stereo|deluxe|bonus|bonus track|single|demo|anniversary|edition|mix|re-recorded|recorded|session|sessions|taylor's version|from"

    public static func normalize(title: String) -> String {
        var s = title
        var previous = ""
        while s != previous {
            previous = s
            // Any [square bracket] note.
            s = replace(s, #"\s*\[[^\]]*\]"#)
            // (…) groups that contain an edition word: (feat. X), (Remastered 2011), (Radio Edit), (Live at …).
            s = replace(s, #"\s*\([^\)]*\b("# + editionWords + #")\b[^\)]*\)"#)
            // " - …" suffixes with an edition word: - Remastered 2009, - Live, - Single Version, - From "Film".
            s = replace(s, #"\s+[-–—]\s+[^-–—]*\b("# + editionWords + #")\b.*$"#)
            // Bare 20xx remaster years left behind: "Song - 2011".
            s = replace(s, #"\s+[-–—]\s+(19|20)\d\d\s*$"#)
            // Unbracketed credits: "Song feat. X", "Song ft. X", "Song featuring X".
            s = replace(s, #"\s+(feat\.?|ft\.|featuring)\s+.*$"#)
            s = tidy(s)
        }
        return s.isEmpty ? tidy(title) : s
    }

    /// Main artist for the lookup: drops `feat.` / `ft.` / `featuring` credits.
    public static func normalize(artist: String) -> String {
        var s = replace(artist, #"\s*[\(\[]\s*(feat\.?|ft\.?|featuring|with)\s[^\)\]]*[\)\]]"#)
        s = replace(s, #"\s+(feat\.?|ft\.|featuring)\s+.*$"#)
        s = tidy(s)
        return s.isEmpty ? tidy(artist) : s
    }

    /// Album for the lookup: same edition stripping as titles (`(Deluxe Edition)`, `- Remastered`).
    public static func normalize(album: String) -> String { normalize(title: album) }

    /// Case-, width- and diacritic-insensitive key for caching and comparing.
    public static func matchKey(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func replace(_ s: String, _ pattern: String) -> String {
        s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
    }

    private static func tidy(_ s: String) -> String {
        var out = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = out.last, "-–—,:;/".contains(last) {
            out.removeLast()
            out = out.trimmingCharacters(in: .whitespaces)
        }
        return out
    }
}
