import Foundation
import PNCore

/// Optional online cover lookup (Settings › Music › "Find missing covers online", off by default).
/// Used only when the player gives no cover: sends the song title and artist to Apple's public
/// iTunes Search API and accepts a result only when both match.
enum CoverLookup {
    /// Songs with a real title and artist; not video, not "Safari is playing".
    static func canLookUp(_ s: PlaybackState, soundOnly: Bool) -> Bool {
        !s.source.isVideo && !s.track.title.isEmpty && !s.track.artist.isEmpty
            && !(soundOnly && s.track.id?.hasPrefix("sound:") == true)
    }

    /// Cover URL (600 px) for a song, or nil when nothing matches closely.
    static func find(title: String, artist: String) async -> URL? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: "\(artist) \(title)"), .init(name: "media", value: "music"),
                        .init(name: "entity", value: "song"), .init(name: "limit", value: "5")]
        guard let url = c.url, let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return pick(data, title: title, artist: artist)
    }

    /// The first result whose title and artist match after normalising; its artwork at 600 px.
    static func pick(_ data: Data, title: String, artist: String) -> URL? {
        struct Response: Decodable { let results: [Item] }
        struct Item: Decodable { let trackName: String?; let artistName: String?; let artworkUrl100: String? }
        guard let r = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let t = TitleNormalizer.matchKey(TitleNormalizer.normalize(title: title))
        let a = TitleNormalizer.matchKey(TitleNormalizer.normalize(artist: artist))
        for item in r.results {
            guard let name = item.trackName, let by = item.artistName, let art = item.artworkUrl100 else { continue }
            let it = TitleNormalizer.matchKey(TitleNormalizer.normalize(title: name))
            let ia = TitleNormalizer.matchKey(TitleNormalizer.normalize(artist: by))
            guard it == t, ia.contains(a) || a.contains(ia) else { continue }
            return URL(string: art.replacingOccurrences(of: "100x100bb", with: "600x600bb"))
        }
        return nil
    }
}
