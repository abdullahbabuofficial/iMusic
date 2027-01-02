import Foundation

/// A search index over the whole library. Making it takes longer than searching, so keep it
/// until `LibraryCatalog.searchVersion` changes.
public struct CatalogSearch: Sendable {
    public let version: Int
    public let merging: Bool
    private let songs, albums, artists: LibrarySearch

    public init(_ catalog: LibraryCatalog, merging: Bool = true) {
        version = catalog.searchVersion
        self.merging = merging
        let shown = catalog.visible(merging: merging)
        let albums = catalog.albumRows(of: shown), artists = catalog.artistRows(of: shown)
        songs = LibrarySearch(shown.map(\.facts))
        self.albums = LibrarySearch(albums.map { Self.entry($0.id, $0.title, $0.artist) })
        self.artists = LibrarySearch(artists.map { Self.entry($0.id, $0.name) })
    }

    /// - Parameter limit: the most results in each group.
    public func results(for query: String, in catalog: LibraryCatalog, now: Date, limit: Int = 50) -> SearchResults {
        var result = SearchResults()
        guard !TextKey.match(query).isEmpty else { return result }
        result.songs = songs.songs(matching: query, limit: limit).compactMap { catalog.songs[$0]?.row }
        // The index knows names only. A year, length or count can change without a new index, so rows are made now.
        let albumIDs = albums.songs(matching: query, limit: limit), artistIDs = artists.songs(matching: query, limit: limit)
        if !albumIDs.isEmpty || !artistIDs.isEmpty {
            let shown = catalog.visible(merging: merging), wantedAlbums = Set(albumIDs), wantedArtists = Set(artistIDs)
            let albumRows = Dictionary(catalog.albumRows(of: shown.filter { $0.albumID.map(wantedAlbums.contains) == true }).map { ($0.id, $0) },
                                       uniquingKeysWith: { first, _ in first })
            let artistRows = Dictionary(catalog.artistRows(of: shown.filter { song in
                catalog.artists(of: song).contains(where: wantedArtists.contains)
            }).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            result.albums = albumIDs.compactMap { albumRows[$0] }
            result.artists = artistIDs.compactMap { artistRows[$0] }
        }

        let names = catalog.playlists.values.filter { !$0.isRemoved }.map { Self.entry($0.id, $0.name) }
        let found = LibrarySearch(names).songs(matching: query, limit: limit)
        if !found.isEmpty {
            let rows = Dictionary(catalog.playlistRows(now: now, merging: merging).map { ($0.id, $0) },
                                  uniquingKeysWith: { first, _ in first })
            result.playlists = found.compactMap { rows[$0] }
        }
        result.best = Self.best(in: result, for: TextKey.match(query))
        return result
    }

    private static func entry(_ id: UUID, _ name: String, _ artist: String = "") -> TrackFacts {
        TrackFacts(id: id, title: name, artist: artist, duration: 0,
                   format: AudioFormat(codec: .other, sampleRate: 0), addedAt: .distantPast)
    }

    /// The first of the four groups whose name fits best. With equal names an artist wins over an album,
    /// an album over a song. When only other words fit, the best song is the answer.
    private static func best(in result: SearchResults, for key: String) -> SearchResults.Best? {
        func fit(_ name: String) -> Int {
            let name = TextKey.match(name)
            return name == key ? 3 : name.hasPrefix(key) ? 2 : name.contains(" " + key) ? 1 : 0
        }
        var choices: [(fit: Int, best: SearchResults.Best)] = []
        if let song = result.songs.first { choices.append((fit(song.title), .song(song))) }
        if let artist = result.artists.first { choices.append((fit(artist.name), .artist(artist))) }
        if let album = result.albums.first { choices.append((fit(album.title), .album(album))) }
        if let playlist = result.playlists.first { choices.append((fit(playlist.name), .playlist(playlist))) }
        guard let top = choices.map(\.fit).max() else { return nil }
        let fitting = choices.filter { $0.fit == top }.map(\.best)
        guard top > 0 else { return fitting.first }
        return fitting.first { if case .song = $0 { false } else if case .playlist = $0 { false } else { true } } ?? fitting.first
    }
}
