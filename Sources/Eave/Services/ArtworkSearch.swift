import AppKit

/// Finds album covers in Apple's public iTunes catalog API when the player
/// itself doesn't provide one (many streamed Apple Music tracks don't).
///
/// Tried in order, first in the user's own store country (many local artists
/// are missing from the US store), then in the US store:
/// 1. song search by artist + title: finds most tracks, and avoids albums that
///    merely share a name;
/// 2. album search by artist + album;
/// 3. the artist's full album list (`lookup`): new releases are often in the
///    catalog before the search index picks them up.
///
/// Every candidate must match the artist and the title or album, so a wrong
/// cover is never shown.
enum ArtworkSearch {
    private struct Item: Decodable {
        let wrapperType: String?
        let artistId: Int?
        let artistName: String?
        let trackName: String?
        let collectionName: String?
        let artworkUrl100: String?
    }

    private struct Response: Decodable { let results: [Item] }

    /// Privacy promise: titles from other apps (a browser's video titles, say)
    /// are never sent to Apple.
    static func mayLookUp(_ app: PlayerApp) -> Bool { app.isScriptable }

    static func find(for state: NowPlaying) async -> (NSImage?, String) {
        guard mayLookUp(state.app) else { return (nil, "search skipped: not Music or Spotify") }
        guard !state.artist.isEmpty, !state.title.isEmpty || !state.album.isEmpty else {
            return (nil, "search skipped: no artist or title")
        }
        let home = Locale.current.region?.identifier ?? "US"
        let countries = home == "US" ? ["US"] : [home, "US"]

        for country in countries {
            if !state.title.isEmpty,
               let url = await artwork(searching: "song", "\(state.artist) \(state.title)", country: country, for: state),
               let image = await fetch(url) {
                return (image, "itunes song search (\(country))")
            }
            if !state.album.isEmpty,
               let url = await artwork(searching: "album", "\(state.artist) \(clean(state.album))", country: country, for: state),
               let image = await fetch(url) {
                return (image, "itunes album search (\(country))")
            }
            if !state.album.isEmpty,
               let url = await artworkFromArtistAlbums(country: country, for: state),
               let image = await fetch(url) {
                return (image, "itunes artist lookup (\(country))")
            }
        }
        return (nil, "search: no match")
    }

    // MARK: - Strategies

    private static func artwork(searching entity: String, _ term: String, country: String,
                                for state: NowPlaying) async -> URL? {
        let items = await request("search", [
            // "&" in "A & B" splits the query badly; spaces search the same names.
            "term": term.replacingOccurrences(of: "&", with: " "),
            "media": "music", "entity": entity, "country": country, "limit": "10",
        ])
        let candidates = items.filter { sameArtist($0.artistName, state.artist) }
        let match: Item?
        if entity == "song" {
            let sameTitle = candidates.filter { clean($0.trackName ?? "") == clean(state.title) }
            match = sameTitle.first { clean($0.collectionName ?? "") == clean(state.album) } ?? sameTitle.first
        } else {
            match = candidates.first { clean($0.collectionName ?? "") == clean(state.album) }
        }
        return large(match?.artworkUrl100)
    }

    private static func artworkFromArtistAlbums(country: String, for state: NowPlaying) async -> URL? {
        // Look up each credited artist, main artist first.
        for name in artistNames(state.artist).prefix(2) {
            let artists = await request("search", [
                "term": name, "media": "music", "entity": "musicArtist", "country": country, "limit": "5",
            ])
            let ids = artists.filter { clean($0.artistName ?? "") == clean(name) }.compactMap(\.artistId).prefix(3)
            for id in ids {
                let albums = await request("lookup", [
                    "id": String(id), "entity": "album", "country": country, "limit": "200",
                ])
                if let album = albums.first(where: { $0.wrapperType == "collection"
                    && clean($0.collectionName ?? "") == clean(state.album) }) {
                    return large(album.artworkUrl100)
                }
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func request(_ endpoint: String, _ query: [String: String]) async -> [Item] {
        var components = URLComponents(string: "https://itunes.apple.com/\(endpoint)")!
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { return [] }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return (try? JSONDecoder().decode(Response.self, from: data))?.results ?? []
    }

    private static func fetch(_ url: URL) async -> NSImage? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return NSImage(data: data)
    }

    /// The 100 px artwork URL rewritten to 600 px.
    private static func large(_ small: String?) -> URL? {
        small.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb")) }
    }

    /// "UZI, Motive & F.T. Kings" → ["UZI", "Motive", "F.T. Kings"].
    private static func artistNames(_ artist: String) -> [String] {
        artist.replacingOccurrences(of: " & ", with: ", ")
            .replacingOccurrences(of: " x ", with: ", ")
            .components(separatedBy: ", ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Same artist, or at least one credited name in common (collaborations).
    private static func sameArtist(_ candidate: String?, _ artist: String) -> Bool {
        guard let candidate, !candidate.isEmpty else { return false }
        if clean(candidate) == clean(artist) { return true }
        let ours = Set(artistNames(artist).map(clean))
        return !ours.isDisjoint(with: artistNames(candidate).map(clean))
    }

    /// Lower-cased, accent-insensitive, without "- Single", "(Deluxe)", "[Remastered]"…
    static func clean(_ text: String) -> String {
        var value = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        for suffix in [" - single", " - ep"] where value.hasSuffix(suffix) {
            value.removeLast(suffix.count)
        }
        value = value.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespaces)
    }
}
