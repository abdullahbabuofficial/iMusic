import Foundation

public enum SourceKind: String, Codable, Sendable { case mediaLibrary, linkedFolder, imported }

/// Tags exactly as the file has them.
public struct TrackTags: Hashable, Codable, Sendable {
    public var title: String
    public var artist, album, albumArtist, genre: String   // "" when the file has none
    public var track, disc, year: Int?
    public var isCompilation: Bool

    public init(
        title: String, artist: String = "", album: String = "", albumArtist: String = "",
        genre: String = "", track: Int? = nil, disc: Int? = nil, year: Int? = nil,
        isCompilation: Bool = false
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.track = track
        self.disc = disc
        self.year = year
        self.isCompilation = isCompilation
    }

    /// What screens, sorting and search use.
    public func applying(_ edits: TagEdits?) -> TrackTags {
        guard let edits else { return self }
        return TrackTags(
            title: edits.title ?? title, artist: edits.artist ?? artist, album: edits.album ?? album,
            albumArtist: edits.albumArtist ?? albumArtist, genre: edits.genre ?? genre,
            track: edits.track.apply(to: track), disc: edits.disc.apply(to: disc),
            year: edits.year.apply(to: year), isCompilation: isCompilation
        )
    }
}

public enum NumberEdit: Hashable, Codable, Sendable {
    case keep, clear, set(Int)

    func apply(to old: Int?) -> Int? {
        switch self {
        case .keep: old
        case .clear: nil
        case .set(let value): value
        }
    }
}

/// For text, `nil` keeps the file's value and "" clears it.
public struct TagEdits: Hashable, Codable, Sendable {
    public var title, artist, album, albumArtist, genre: String?
    public var track, disc, year: NumberEdit

    public init(
        title: String? = nil, artist: String? = nil, album: String? = nil,
        albumArtist: String? = nil, genre: String? = nil,
        track: NumberEdit = .keep, disc: NumberEdit = .keep, year: NumberEdit = .keep
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.track = track
        self.disc = disc
        self.year = year
    }
}

/// A Music app song. It has no file size, no date and no readable file.
public struct MediaSong: Hashable, Sendable {
    public var persistentID: UInt64
    public var title, artist, album: String
    public var duration: Double

    public init(persistentID: UInt64, title: String, artist: String, album: String, duration: Double) {
        self.persistentID = persistentID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }

    /// What stays the same when the Music app gives a song a new ID.
    public var signature: [String] {
        [title, artist, album].map(TextKey.match) + [String(Int(duration.rounded()))]
    }
}

public struct MediaLibraryDiff: Equatable, Sendable {
    public struct Match: Hashable, Sendable {
        public var trackID: UUID
        public var song: MediaSong
    }

    public var added: [MediaSong] = []
    /// The Music app gave the song a new ID: keep the track, update its location key.
    public var renumbered: [Match] = []
    public var missing: [UUID] = []

    public init(known: [UUID: MediaSong], found: [MediaSong]) {
        let foundIDs = Set(found.map(\.persistentID))
        let knownIDs = Set(known.values.map(\.persistentID))
        let gone = Dictionary(grouping: known.filter { !foundIDs.contains($0.value.persistentID) }) { $0.value.signature }
        let fresh = found.filter { !knownIDs.contains($0.persistentID) }
        let new = Dictionary(grouping: fresh) { $0.signature }
        var matched: Set<UUID> = []
        for song in fresh {
            if let old = gone[song.signature], old.count == 1, new[song.signature]?.count == 1 {
                renumbered.append(Match(trackID: old[0].key, song: song))
                matched.insert(old[0].key)
            } else {
                added.append(song)
            }
        }
        missing = gone.values.joined().map(\.key).filter { !matched.contains($0) }.sorted { $0.uuidString < $1.uuidString }
    }
}

/// One line in a list.
public struct TrackRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title, artist, album: String
    public var fileName: String
    public var duration: Double
    public var badge: FormatBadge
    public var artworkKey: String?
    public var availability: Availability
    public var isFavorite: Bool

    public init(
        id: UUID, title: String, artist: String, album: String, fileName: String, duration: Double, badge: FormatBadge,
        artworkKey: String?, availability: Availability, isFavorite: Bool
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.fileName = fileName
        self.duration = duration
        self.badge = badge
        self.artworkKey = artworkKey
        self.availability = availability
        self.isFavorite = isFavorite
    }
}

public enum LibraryChange: Hashable, Sendable {
    case tracks(updated: Set<UUID>, removed: Set<UUID>)
    case playlists(Set<UUID>)
    case sources(Set<UUID>)
    case reloadEverything
}

/// Written to the App Group by the app, read by the widgets.
public struct WidgetSnapshot: Hashable, Codable, Sendable {
    public struct Song: Hashable, Codable, Sendable {
        public var id: UUID
        public var title, artist: String
        public var artworkFile: String?

        public init(id: UUID, title: String, artist: String, artworkFile: String?) {
            self.id = id
            self.title = title
            self.artist = artist
            self.artworkFile = artworkFile
        }
    }

    public var version = 1
    public var nowPlaying: Song?
    public var isPlaying: Bool
    public var elapsed, duration: Double
    public var asOf: Date
    public var recent, favorites: [Song]

    public init(
        nowPlaying: Song?, isPlaying: Bool, elapsed: Double, duration: Double,
        asOf: Date, recent: [Song], favorites: [Song]
    ) {
        self.nowPlaying = nowPlaying
        self.isPlaying = isPlaying
        self.elapsed = elapsed
        self.duration = duration
        self.asOf = asOf
        self.recent = recent
        self.favorites = favorites
    }
}
