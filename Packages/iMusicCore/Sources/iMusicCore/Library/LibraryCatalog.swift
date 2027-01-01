import Foundation

/// One song in the catalog.
public struct CatalogSong: Identifiable, Sendable {
    public var facts: TrackFacts
    public var locationKey: String
    public var sourceID: UUID?
    public var albumID: UUID?
    public var artistID: UUID?
    public var isCompilation: Bool
    public var artworkKey: String?
    public var fileSize: Int64?
    /// Made by `TextKey.sort`.
    public var sortTitle: String
    /// The same for every copy of one song. Nil for a song without copies.
    public var duplicateKey: String?
    public var isPreferredCopy: Bool
    /// Hidden while Undo is possible.
    public var isRemoved: Bool

    public var id: UUID { facts.id }

    public init(
        facts: TrackFacts, locationKey: String, sourceID: UUID?, albumID: UUID?, artistID: UUID?,
        isCompilation: Bool, artworkKey: String?, fileSize: Int64?, sortTitle: String,
        duplicateKey: String? = nil, isPreferredCopy: Bool, isRemoved: Bool
    ) {
        self.facts = facts
        self.locationKey = locationKey
        self.sourceID = sourceID
        self.albumID = albumID
        self.artistID = artistID
        self.isCompilation = isCompilation
        self.artworkKey = artworkKey
        self.fileSize = fileSize
        self.sortTitle = sortTitle
        self.duplicateKey = duplicateKey
        self.isPreferredCopy = isPreferredCopy
        self.isRemoved = isRemoved
    }

    public var row: TrackRow {
        TrackRow(id: id, title: facts.title, artist: facts.artist, album: facts.album,
                 fileName: LocationKey.fileName(in: locationKey), duration: facts.duration,
                 badge: facts.format.badge, artworkKey: artworkKey, availability: facts.availability,
                 isFavorite: facts.isFavorite)
    }
}

/// An album or an artist as stored: a stable ID for a name.
public struct CatalogGroup: Identifiable, Sendable {
    public var id: UUID
    /// Made by `TextKey.album` or `TextKey.match`.
    public var matchKey: String
    public var name: String
    public var sortName: String
    /// Albums only: the album artist.
    public var artistID: UUID?

    public init(id: UUID, matchKey: String, name: String, sortName: String, artistID: UUID? = nil) {
        self.id = id
        self.matchKey = matchKey
        self.name = name
        self.sortName = sortName
        self.artistID = artistID
    }
}

public struct CatalogPlaylist: Identifiable, Sendable {
    public struct Link: Identifiable, Hashable, Sendable {
        public var id: UUID
        public var songID: UUID

        public init(id: UUID, songID: UUID) {
            self.id = id
            self.songID = songID
        }
    }

    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var isPinned: Bool
    public var rules: SmartRules?
    /// In order. Empty for a smart playlist.
    public var links: [Link]
    /// Hidden while Undo is possible.
    public var isRemoved: Bool

    public init(id: UUID, name: String, createdAt: Date, isPinned: Bool, rules: SmartRules?, links: [Link], isRemoved: Bool) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.rules = rules
        self.links = links
        self.isRemoved = isRemoved
    }
}

/// The light facts of the whole library in memory, a few megabytes for 10,000 songs.
///
/// The database stays the truth. It fills this once and then changes both together. Lists that need
/// a look at every song (albums, artists, genres, search, folders, smart rules, totals) are made from
/// here, so none of them walks relationships in the database, song by song.
public struct LibraryCatalog: Sendable {
    public private(set) var songs: [UUID: CatalogSong] = [:]
    public private(set) var albums: [UUID: CatalogGroup] = [:]
    public private(set) var artists: [UUID: CatalogGroup] = [:]
    public private(set) var playlists: [UUID: CatalogPlaylist] = [:]
    /// Goes up when a name, or what is visible, changes. A search index with another number is old.
    public private(set) var searchVersion = 0

    private var songByLocation: [String: UUID] = [:]
    private var albumByKey: [String: UUID] = [:]
    private var artistByKey: [String: UUID] = [:]
    private var songsInAlbum: [UUID: Int] = [:]
    private var songsByArtist: [UUID: Int] = [:]

    public init() {}

    public func songID(at locationKey: String) -> UUID? { songByLocation[locationKey] }
    public func album(matching key: String) -> CatalogGroup? { albumByKey[key].flatMap { albums[$0] } }
    public func artist(matching key: String) -> CatalogGroup? { artistByKey[key].flatMap { artists[$0] } }

    /// Albums that no song uses any more.
    public var emptyAlbums: [UUID] { albums.keys.filter { songsInAlbum[$0, default: 0] == 0 } }
    /// Artists with no song and no album.
    public var emptyArtists: [UUID] {
        let owners = Set(albums.values.compactMap(\.artistID))
        return artists.keys.filter { songsByArtist[$0, default: 0] == 0 && !owners.contains($0) }
    }

    // MARK: Keeping it current

    /// Adds a song or replaces it.
    public mutating func set(_ song: CatalogSong) {
        let old = songs.updateValue(song, forKey: song.id)
        if let old {
            forget(old)
            if !Self.looksTheSame(old, song) { searchVersion += 1 }
        } else {
            searchVersion += 1
        }
        songByLocation[song.locationKey] = song.id
        if let album = song.albumID { songsInAlbum[album, default: 0] += 1 }
        if let artist = song.artistID { songsByArtist[artist, default: 0] += 1 }
    }

    /// Also takes it out of every playlist.
    public mutating func removeSong(_ id: UUID) {
        guard let old = songs.removeValue(forKey: id) else { return }
        forget(old)
        searchVersion += 1
        for (key, playlist) in playlists where playlist.links.contains(where: { $0.songID == id }) {
            playlists[key]?.links.removeAll { $0.songID == id }
        }
    }

    public mutating func setAlbum(_ album: CatalogGroup) {
        if let old = albums.updateValue(album, forKey: album.id) { albumByKey[old.matchKey] = nil }
        albumByKey[album.matchKey] = album.id
        searchVersion += 1
    }

    public mutating func setArtist(_ artist: CatalogGroup) {
        if let old = artists.updateValue(artist, forKey: artist.id) { artistByKey[old.matchKey] = nil }
        artistByKey[artist.matchKey] = artist.id
        searchVersion += 1
    }

    public mutating func removeAlbum(_ id: UUID) {
        if let old = albums.removeValue(forKey: id) { albumByKey[old.matchKey] = nil }
        searchVersion += 1
    }

    public mutating func removeArtist(_ id: UUID) {
        if let old = artists.removeValue(forKey: id) { artistByKey[old.matchKey] = nil }
        searchVersion += 1
    }

    public mutating func setPlaylist(_ playlist: CatalogPlaylist) { playlists[playlist.id] = playlist }
    public mutating func removePlaylist(_ id: UUID) { playlists[id] = nil }

    private mutating func forget(_ song: CatalogSong) {
        if songByLocation[song.locationKey] == song.id { songByLocation[song.locationKey] = nil }
        if let album = song.albumID { songsInAlbum[album, default: 0] -= 1 }
        if let artist = song.artistID { songsByArtist[artist, default: 0] -= 1 }
    }

    private static func looksTheSame(_ a: CatalogSong, _ b: CatalogSong) -> Bool {
        a.facts.title == b.facts.title && a.facts.artist == b.facts.artist && a.facts.album == b.facts.album
            && a.facts.albumArtist == b.facts.albumArtist && a.albumID == b.albumID && a.artistID == b.artistID
            && a.artworkKey == b.artworkKey && a.isPreferredCopy == b.isPreferredCopy && a.isRemoved == b.isRemoved
    }

    // MARK: Shared by every list

    /// - Parameter merging: show only the best copy of a song.
    func visible(merging: Bool) -> [CatalogSong] {
        songs.values.filter { !$0.isRemoved && (!merging || $0.isPreferredCopy) }
    }

    /// The covers of the first four albums.
    static func coverKeys(_ songs: some Sequence<CatalogSong>) -> [String] {
        var keys: [String] = []
        var albums: Set<UUID> = []
        for song in songs {
            guard let key = song.artworkKey, !keys.contains(key) else { continue }
            if let album = song.albumID, !albums.insert(album).inserted { continue }
            keys.append(key)
            if keys.count == 4 { break }
        }
        return keys
    }

    static func byTitle(_ a: CatalogSong, _ b: CatalogSong) -> Bool {
        a.sortTitle == b.sortTitle ? a.locationKey < b.locationKey : a.sortTitle < b.sortTitle
    }

    static func byTrackNumber(_ a: CatalogSong, _ b: CatalogSong) -> Bool {
        let left = (a.facts.discNumber ?? 1, a.facts.trackNumber ?? .max)
        let right = (b.facts.discNumber ?? 1, b.facts.trackNumber ?? .max)
        return left == right ? byTitle(a, b) : left < right
    }

    /// Only songs that were played, most plays first.
    static func mostPlayed(_ songs: [CatalogSong], limit: Int) -> [TrackRow] {
        songs.filter { $0.facts.playCount > 0 }
            .sorted { $0.facts.playCount == $1.facts.playCount ? byTitle($0, $1) : $0.facts.playCount > $1.facts.playCount }
            .prefix(limit).map(\.row)
    }
}
