import Foundation

public enum TagField: String, Sendable, CaseIterable {
    case title, artist, album, albumArtist, genre, track, disc, year
}

/// The tags of one song for Edit Tags: what the file says, and what the user changed.
public struct EditableTags: Hashable, Sendable {
    public var file: TrackTags
    public var edits: TagEdits

    public init(file: TrackTags, edits: TagEdits?) {
        self.file = file
        self.edits = edits ?? TagEdits()
    }

    /// What the app shows.
    public var effective: TrackTags { file.applying(edits) }

    /// The value in the file. Numbers are written as text, and "" means none.
    public func fileValue(_ field: TagField) -> String { file.text(field) }

    /// The user's value. Nil when the field is as in the file.
    public func editedValue(_ field: TagField) -> String? {
        edits.changes(field) ? effective.text(field) : nil
    }
}

extension TagEdits {
    /// Only the fields that differ from the file. Everything else keeps following the file.
    public init(from file: TrackTags, to wanted: TrackTags) {
        func text(_ path: KeyPath<TrackTags, String>) -> String? {
            file[keyPath: path] == wanted[keyPath: path] ? nil : wanted[keyPath: path]
        }
        func number(_ path: KeyPath<TrackTags, Int?>) -> NumberEdit {
            guard file[keyPath: path] != wanted[keyPath: path] else { return .keep }
            return wanted[keyPath: path].map(NumberEdit.set) ?? .clear
        }
        self.init(title: text(\.title), artist: text(\.artist), album: text(\.album),
                  albumArtist: text(\.albumArtist), genre: text(\.genre),
                  track: number(\.track), disc: number(\.disc), year: number(\.year))
    }

    public var isEmpty: Bool { self == TagEdits() }

    public func changes(_ field: TagField) -> Bool { resetting(field) != self }

    /// Puts one field back to the file's value.
    public func resetting(_ field: TagField) -> TagEdits {
        var copy = self
        switch field {
        case .title: copy.title = nil
        case .artist: copy.artist = nil
        case .album: copy.album = nil
        case .albumArtist: copy.albumArtist = nil
        case .genre: copy.genre = nil
        case .track: copy.track = .keep
        case .disc: copy.disc = .keep
        case .year: copy.year = .keep
        }
        return copy
    }
}

extension TrackTags {
    func text(_ field: TagField) -> String {
        func number(_ value: Int?) -> String { value.map(String.init) ?? "" }
        return switch field {
        case .title: title
        case .artist: artist
        case .album: album
        case .albumArtist: albumArtist
        case .genre: genre
        case .track: number(track)
        case .disc: number(disc)
        case .year: number(year)
        }
    }
}

/// Everything the Song Info sheet shows.
public struct SongDetails: Hashable, Sendable {
    public var song: TrackRow
    public var tags: EditableTags
    public var format: AudioFormat
    public var albumID: UUID?
    public var artistID: UUID?
    public var sourceName: String
    public var sourceKind: SourceKind?
    /// Inside its source. Nil for Music app songs.
    public var path: String?
    public var fileSize: Int64?
    public var modifiedAt: Date?
    public var addedAt: Date
    public var playCount: Int
    public var lastPlayedAt: Date?
    public var lyrics: String?
    /// Names of the playlists it is in, for the question before Remove from Library.
    public var playlists: [String]

    public init(
        song: TrackRow, tags: EditableTags, format: AudioFormat, albumID: UUID?, artistID: UUID?,
        sourceName: String, sourceKind: SourceKind?, path: String?, fileSize: Int64?, modifiedAt: Date?,
        addedAt: Date, playCount: Int, lastPlayedAt: Date?, lyrics: String?, playlists: [String]
    ) {
        self.song = song
        self.tags = tags
        self.format = format
        self.albumID = albumID
        self.artistID = artistID
        self.sourceName = sourceName
        self.sourceKind = sourceKind
        self.path = path
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.addedAt = addedAt
        self.playCount = playCount
        self.lastPlayedAt = lastPlayedAt
        self.lyrics = lyrics
        self.playlists = playlists
    }
}
