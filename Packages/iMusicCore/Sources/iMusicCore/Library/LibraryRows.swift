import Foundation

// What the library screens show. All are plain values: they can cross between actors and never
// change behind a screen's back. Texts for the user ("Unknown Artist", "Various Artists",
// "No genre") are left to the screens, because they must be translated.

// MARK: Albums

public enum AlbumSort: String, Codable, Sendable, CaseIterable { case title, artist, year, recentlyAdded }

public struct AlbumRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    /// Empty for a compilation without an album artist. Show "Various Artists".
    public var artist: String
    public var artistID: UUID?
    public var year: Int?
    public var artworkKey: String?
    public var songCount: Int
    public var duration: Double
    /// When its newest song was added.
    public var addedAt: Date
    public var isCompilation: Bool
    /// A to Z header for the title.
    public var section: String

    public init(
        id: UUID, title: String, artist: String, artistID: UUID?, year: Int?, artworkKey: String?, songCount: Int,
        duration: Double, addedAt: Date, isCompilation: Bool, section: String
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artistID = artistID
        self.year = year
        self.artworkKey = artworkKey
        self.songCount = songCount
        self.duration = duration
        self.addedAt = addedAt
        self.isCompilation = isCompilation
        self.section = section
    }
}

public struct AlbumDetail: Hashable, Sendable {
    public struct Song: Identifiable, Hashable, Sendable {
        /// Track number. Nil when the file has none.
        public var number: Int?
        public var row: TrackRow
        public var id: UUID { row.id }

        public init(number: Int?, row: TrackRow) {
            self.number = number
            self.row = row
        }
    }

    public struct Disc: Identifiable, Hashable, Sendable {
        public var number: Int
        public var songs: [Song]
        public var id: Int { number }

        public init(number: Int, songs: [Song]) {
            self.number = number
            self.songs = songs
        }
    }

    public var album: AlbumRow
    public var genre: String
    /// Show disc headers only when there is more than one.
    public var discs: [Disc]
    /// Every song in playing order.
    public var songIDs: [UUID] { discs.flatMap { $0.songs.map(\.id) } }

    public init(album: AlbumRow, genre: String, discs: [Disc]) {
        self.album = album
        self.genre = genre
        self.discs = discs
    }
}

// MARK: Artists and genres

public struct ArtistRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Albums by this artist. An album they only appear on does not count.
    public var albumCount: Int
    public var songCount: Int
    public var artworkKey: String?
    public var section: String

    public init(id: UUID, name: String, albumCount: Int, songCount: Int, artworkKey: String?, section: String) {
        self.id = id
        self.name = name
        self.albumCount = albumCount
        self.songCount = songCount
        self.artworkKey = artworkKey
        self.section = section
    }
}

public struct ArtistDetail: Hashable, Sendable {
    public var artist: ArtistRow
    /// Newest first.
    public var albums: [AlbumRow]
    /// Compilations and albums by others.
    public var appearsOn: [AlbumRow]
    /// Songs without an album.
    public var looseSongs: [TrackRow]
    /// At most ten, and only songs that were played.
    public var mostPlayed: [TrackRow]
    /// Every song, album by album, for Play and Shuffle.
    public var songIDs: [UUID]

    public init(
        artist: ArtistRow, albums: [AlbumRow], appearsOn: [AlbumRow], looseSongs: [TrackRow],
        mostPlayed: [TrackRow], songIDs: [UUID]
    ) {
        self.artist = artist
        self.albums = albums
        self.appearsOn = appearsOn
        self.looseSongs = looseSongs
        self.mostPlayed = mostPlayed
        self.songIDs = songIDs
    }
}

public struct GenreRow: Identifiable, Hashable, Sendable {
    /// The same for "Hip Hop" and "hip hop".
    public var id: String
    /// Empty for songs without a genre. Show "No genre".
    public var name: String
    public var songCount: Int
    public var albumCount: Int
    public var artistCount: Int
    public var artworkKey: String?

    public init(id: String, name: String, songCount: Int, albumCount: Int, artistCount: Int, artworkKey: String?) {
        self.id = id
        self.name = name
        self.songCount = songCount
        self.albumCount = albumCount
        self.artistCount = artistCount
        self.artworkKey = artworkKey
    }
}

public struct GenreDetail: Hashable, Sendable {
    public var genre: GenreRow
    public var albums: [AlbumRow]
    public var artists: [ArtistRow]
    public var mostPlayed: [TrackRow]
    /// By title.
    public var songs: [TrackRow]
    public var duration: Double

    public init(
        genre: GenreRow, albums: [AlbumRow], artists: [ArtistRow], mostPlayed: [TrackRow], songs: [TrackRow],
        duration: Double
    ) {
        self.genre = genre
        self.albums = albums
        self.artists = artists
        self.mostPlayed = mostPlayed
        self.songs = songs
        self.duration = duration
    }
}

// MARK: Playlists

public enum PlaylistSort: String, Codable, Sendable, CaseIterable { case name, recentlyAdded }

public struct PlaylistRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isSmart: Bool
    public var isPinned: Bool
    public var songCount: Int
    public var duration: Double
    /// Covers of the first four albums. Fewer when there are fewer.
    public var coverKeys: [String]
    public var createdAt: Date

    public init(
        id: UUID, name: String, isSmart: Bool, isPinned: Bool, songCount: Int, duration: Double,
        coverKeys: [String], createdAt: Date
    ) {
        self.id = id
        self.name = name
        self.isSmart = isSmart
        self.isPinned = isPinned
        self.songCount = songCount
        self.duration = duration
        self.coverKeys = coverKeys
        self.createdAt = createdAt
    }
}

/// One line in a playlist. The same song can be in it twice, so the line has its own ID.
public struct PlaylistItem: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var song: TrackRow

    public init(id: UUID, song: TrackRow) {
        self.id = id
        self.song = song
    }
}

public struct PlaylistDetail: Equatable, Sendable {
    public var playlist: PlaylistRow
    /// Nil for a normal playlist.
    public var rules: SmartRules?
    public var items: [PlaylistItem]

    public init(playlist: PlaylistRow, rules: SmartRules?, items: [PlaylistItem]) {
        self.playlist = playlist
        self.rules = rules
        self.items = items
    }
}

/// What happened after Add to Playlist.
public struct PlaylistAddition: Equatable, Sendable {
    public var added: Int
    public var alreadyThere: Int

    public init(added: Int, alreadyThere: Int) {
        self.added = added
        self.alreadyThere = alreadyThere
    }
}

public enum PlaylistProblem: Error, Equatable, Sendable {
    case notFound
    /// Its rules choose the songs, so none can be added, removed or moved by hand.
    case isSmart
}

// MARK: Smart collections and stations

public struct SmartCollectionRow: Identifiable, Hashable, Sendable {
    public var collection: SmartCollection
    public var songCount: Int
    public var coverKeys: [String]
    public var id: SmartCollection { collection }

    public init(collection: SmartCollection, songCount: Int, coverKeys: [String]) {
        self.collection = collection
        self.songCount = songCount
        self.coverKeys = coverKeys
    }
}

public struct StationRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var seed: StationBuilder.Seed
    public var name: String
    /// Songs it can choose from.
    public var songCount: Int
    public var coverKeys: [String]

    public init(id: String, seed: StationBuilder.Seed, name: String, songCount: Int, coverKeys: [String]) {
        self.id = id
        self.seed = seed
        self.name = name
        self.songCount = songCount
        self.coverKeys = coverKeys
    }
}

public enum StationSongs: Equatable, Sendable {
    case ready([TrackRow])
    /// Shown as "Not enough music".
    case notEnough(have: Int, need: Int)
}

/// One line in On Repeat.
public struct PlayedSong: Identifiable, Hashable, Sendable {
    public var song: TrackRow
    /// Plays in the chosen time, not all plays ever.
    public var plays: Int
    public var id: UUID { song.id }

    public init(song: TrackRow, plays: Int) {
        self.song = song
        self.plays = plays
    }
}

// MARK: Search

public struct SearchResults: Equatable, Sendable {
    public enum Best: Hashable, Sendable {
        case song(TrackRow), album(AlbumRow), artist(ArtistRow), playlist(PlaylistRow)
    }

    public var best: Best?
    public var songs: [TrackRow] = []
    public var albums: [AlbumRow] = []
    public var artists: [ArtistRow] = []
    public var playlists: [PlaylistRow] = []

    public init() {}
    public var isEmpty: Bool { songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
}

// MARK: Folders, formats and storage

public struct FolderRow: Identifiable, Hashable, Sendable {
    /// Inside its source, for example "Jazz/Live".
    public var path: String
    public var name: String
    /// With the songs in the folders inside it.
    public var songCount: Int
    public var id: String { path }

    public init(path: String, name: String, songCount: Int) {
        self.path = path
        self.name = name
        self.songCount = songCount
    }
}

public struct FolderListing: Hashable, Sendable {
    public var sourceID: UUID
    /// Empty for the linked folder itself.
    public var path: String
    public var folders: [FolderRow]
    /// Songs directly in this folder, by file name.
    public var songs: [TrackRow]
    /// With the songs in the folders inside it.
    public var songCount: Int

    public init(sourceID: UUID, path: String, folders: [FolderRow], songs: [TrackRow], songCount: Int) {
        self.sourceID = sourceID
        self.path = path
        self.folders = folders
        self.songs = songs
        self.songCount = songCount
    }
}

public struct FormatRow: Identifiable, Hashable, Sendable {
    public var codec: TrackCodec
    public var songCount: Int
    public var hiResCount: Int
    public var size: Int64
    public var id: TrackCodec { codec }

    public init(codec: TrackCodec, songCount: Int, hiResCount: Int, size: Int64) {
        self.codec = codec
        self.songCount = songCount
        self.hiResCount = hiResCount
        self.size = size
    }
}

public struct SourceUsage: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: SourceKind
    public var name: String
    public var isConnected: Bool
    public var lastScanAt: Date?
    public var songCount = 0
    /// Bytes. Music app songs have no known size.
    public var size: Int64 = 0
    public var missingCount = 0
    /// Damaged, unsupported or copy protected.
    public var problemCount = 0

    public init(id: UUID, kind: SourceKind, name: String, isConnected: Bool, lastScanAt: Date?) {
        self.id = id
        self.kind = kind
        self.name = name
        self.isConnected = isConnected
        self.lastScanAt = lastScanAt
    }
}

public struct LibraryTotals: Equatable, Sendable {
    public var songs = 0, albums = 0, artists = 0, genres = 0, playlists = 0, formats = 0
    public var favorites = 0, lossless = 0, hiRes = 0
    public var duration: Double = 0
    /// Bytes, with every copy of a song.
    public var size: Int64 = 0

    public init() {}
}

// MARK: Removed songs

public struct RemovedSong: Identifiable, Hashable, Sendable {
    /// The song's ID. It has the same one after Restore.
    public var id: UUID
    public var title: String
    public var artist: String
    public var artworkKey: String?
    public var sourceName: String
    public var removedAt: Date

    public init(id: UUID, title: String, artist: String, artworkKey: String?, sourceName: String, removedAt: Date) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artworkKey = artworkKey
        self.sourceName = sourceName
        self.removedAt = removedAt
    }
}
