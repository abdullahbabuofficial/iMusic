import Foundation
import SwiftData

// Rules for this file:
// - Each record has its own UUID. That ID is what leaves the database.
// - Only `id` is unique. A clash on a unique value makes SwiftData overwrite the stored record
//   without an error, which would reset favorites and play counts. So `locationKey` and `matchKey`
//   are only indexed, and LibraryDatabase looks them up before it inserts.
// - Enums are stored as text, and structs that will grow are stored as JSON data.
// - Source, album and artist are plain IDs, not relationships. A relationship keeps a list on the
//   other side too, and adding one song to a source with 9,999 songs then touches that whole list.
//   LibraryDatabase removes albums and artists that no song uses.
// - Counts, years and covers of albums and artists are not stored. LibraryCatalog makes them from
//   the songs, so they cannot be out of date.
// - A released version is never edited. Add LibrarySchemaV2 and a migration stage.

enum LibrarySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [MusicSource.self, Track.self, TrackDetail.self, Album.self, Artist.self,
         Playlist.self, PlaylistEntry.self, PlayEvent.self, IgnoredFile.self]
    }
}

enum LibraryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LibrarySchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

typealias MusicSource = LibrarySchemaV1.MusicSource
typealias Track = LibrarySchemaV1.Track
typealias TrackDetail = LibrarySchemaV1.TrackDetail
typealias Album = LibrarySchemaV1.Album
typealias Artist = LibrarySchemaV1.Artist
typealias Playlist = LibrarySchemaV1.Playlist
typealias PlaylistEntry = LibrarySchemaV1.PlaylistEntry
typealias PlayEvent = LibrarySchemaV1.PlayEvent
typealias IgnoredFile = LibrarySchemaV1.IgnoredFile

extension LibrarySchemaV1 {
    @Model final class MusicSource {
        #Unique<MusicSource>([\.id])
        var id: UUID
        var kindRaw: String
        var name: String
        /// Linked folders only. Relinking replaces this and keeps the same source.
        var bookmark: Data?
        var addedAt: Date
        var lastScanAt: Date?
        var isConnected: Bool

        init(id: UUID = UUID(), kindRaw: String, name: String, bookmark: Data?, addedAt: Date) {
            self.id = id
            self.kindRaw = kindRaw
            self.name = name
            self.bookmark = bookmark
            self.addedAt = addedAt
            isConnected = true
        }
    }

    @Model final class Track {
        #Unique<Track>([\.id])
        // Only what a list sorts by or the scanner looks up. Each index makes adding songs slower.
        #Index<Track>([\.locationKey], [\.sourceID], [\.sortTitle], [\.sortArtist], [\.sortAlbum],
                      [\.addedAt], [\.lastPlayedAt], [\.playCount])
        var id: UUID
        /// "<source ID>/<relative path>", or "m:<Music app ID>".
        var locationKey: String
        var sourceID: UUID?
        var albumID: UUID?
        /// The song artist. The album artist belongs to the album.
        var artistID: UUID?

        // Compared by the scanner. Nil for Music app songs, which have no readable file.
        var fileSize: Int64?
        var modifiedAt: Date?
        var fingerprint: String?

        // The truth about the tags: the file's own, and the user's edits on top.
        var fileTagsData: Data
        var editsData: Data?

        // Effective tags, rewritten whenever one of the two above changes, so the database can
        // sort, filter and search them.
        var title: String
        var artistName: String
        var albumTitle: String
        var albumArtistName: String
        var genre: String
        var year: Int?
        var trackNumber: Int?
        var discNumber: Int?
        var isCompilation: Bool
        // Made by `TextKey.sort`, with unknown names last.
        var sortTitle: String
        var sortArtist: String
        var sortAlbum: String

        var duration: Double
        var codecRaw: String
        var sampleRate: Double
        var bitDepth: Int?
        var bitRate: Int?
        /// 0 compressed, 1 lossless, 2 Hi-Res. From the format, so the database can filter by it.
        var quality: Int
        /// Measured in slice b, for Match Song Volume.
        var loudness: Double?
        var truePeak: Double?
        var artworkKey: String?

        // Owned by the user. A scan never changes these.
        var isFavorite: Bool
        var playCount: Int
        var lastPlayedAt: Date?
        var addedAt: Date
        /// Set by Remove from Library. Undo clears it. Hidden from every list while set.
        var removalRequestedAt: Date?

        var availabilityRaw: String
        var duplicateKey: String?
        var isPreferredCopy: Bool

        @Relationship(deleteRule: .cascade, inverse: \TrackDetail.track) var detail: TrackDetail?
        @Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.track) var playlistEntries: [PlaylistEntry]

        init(id: UUID = UUID(), locationKey: String, addedAt: Date) {
            self.id = id
            self.locationKey = locationKey
            self.addedAt = addedAt
            fileTagsData = Data()
            title = ""
            artistName = ""
            albumTitle = ""
            albumArtistName = ""
            genre = ""
            isCompilation = false
            sortTitle = ""
            sortArtist = ""
            sortAlbum = ""
            duration = 0
            codecRaw = ""
            sampleRate = 0
            quality = 0
            isFavorite = false
            playCount = 0
            availabilityRaw = ""
            isPreferredCopy = true
            playlistEntries = []
        }
    }

    /// Kept apart so lists do not load long texts.
    @Model final class TrackDetail {
        var lyrics: String?
        var track: Track?
        init(lyrics: String?) { self.lyrics = lyrics }
    }

    /// A stable ID for an album name and its owner.
    @Model final class Album {
        #Unique<Album>([\.id])
        #Index<Album>([\.matchKey])
        var id: UUID
        var matchKey: String
        var title: String
        var sortTitle: String
        /// The album artist.
        var artistID: UUID?

        init(matchKey: String, title: String, sortTitle: String, artistID: UUID?) {
            id = UUID()
            self.matchKey = matchKey
            self.title = title
            self.sortTitle = sortTitle
            self.artistID = artistID
        }
    }

    /// A stable ID for an artist name.
    @Model final class Artist {
        #Unique<Artist>([\.id])
        #Index<Artist>([\.matchKey])
        var id: UUID
        var matchKey: String
        var name: String
        var sortName: String

        init(matchKey: String, name: String, sortName: String) {
            id = UUID()
            self.matchKey = matchKey
            self.name = name
            self.sortName = sortName
        }
    }

    @Model final class Playlist {
        #Unique<Playlist>([\.id])
        var id: UUID
        var name: String
        var createdAt: Date
        var isPinned: Bool
        /// JSON of SmartRules. Nil for a normal playlist.
        var rulesData: Data?
        /// Set by Delete Playlist. Undo clears it. Hidden from every list while set.
        var removalRequestedAt: Date?
        @Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.playlist) var entries: [PlaylistEntry]

        init(name: String, createdAt: Date, rulesData: Data? = nil) {
            id = UUID()
            self.name = name
            self.createdAt = createdAt
            self.rulesData = rulesData
            isPinned = false
            entries = []
        }
    }

    /// The same song can be in a playlist twice.
    @Model final class PlaylistEntry {
        #Unique<PlaylistEntry>([\.id])
        var id: UUID
        var position: Int
        var track: Track?
        var playlist: Playlist?

        init(position: Int) {
            id = UUID()
            self.position = position
        }
    }

    @Model final class PlayEvent {
        #Index<PlayEvent>([\.playedAt], [\.trackID])
        var trackID: UUID
        var playedAt: Date

        init(trackID: UUID, playedAt: Date) {
            self.trackID = trackID
            self.playedAt = playedAt
        }
    }

    /// A song the user removed. Scans skip its file. Settings can restore it with its history.
    @Model final class IgnoredFile {
        #Index<IgnoredFile>([\.sourceID], [\.locationKey], [\.trackID])
        /// The ID the song had, and gets back with Restore.
        var trackID: UUID
        var locationKey: String
        var sourceID: UUID
        var fingerprint: String?
        var title: String
        var removedAt: Date
        /// JSON of RemovedTrack: favorite, plays, edits and everything else the song had.
        var trackData: Data

        init(trackID: UUID, locationKey: String, sourceID: UUID, fingerprint: String?, title: String,
             removedAt: Date, trackData: Data) {
            self.trackID = trackID
            self.locationKey = locationKey
            self.sourceID = sourceID
            self.fingerprint = fingerprint
            self.title = title
            self.removedAt = removedAt
            self.trackData = trackData
        }
    }
}
