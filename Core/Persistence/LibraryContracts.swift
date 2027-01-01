import Foundation
import iMusicCore

/// Facts about one file, from the scanner. It has no field the user owns, so a scan
/// can never overwrite a favorite, a play count or an edited tag.
struct TrackPatch: Sendable {
    var locationKey: String
    /// Set for a changed or moved file.
    var existingID: UUID?
    var fileSize: Int64?
    var modifiedAt: Date?
    var fingerprint: String?
    var tags: TrackTags
    var format: AudioFormat
    var duration: Double
    var lyrics: String?
    var artworkKey: String?
    var availability: Availability
}

struct SourceInfo: Sendable, Equatable, Identifiable {
    var id: UUID
    var kind: SourceKind
    var name: String
    var bookmark: Data?
    var isConnected: Bool
}

struct KnownLibrary: Sendable {
    var files: [KnownFile]
    var fingerprints: [UUID: String]
    var ignoredPaths: Set<String>
    /// In iCloud Drive and not on this iPhone at the last scan.
    var notDownloaded: Set<UUID>
}

/// Which songs a list shows. Every part that is left alone lets all songs through.
struct SongFilter: Sendable, Equatable {
    /// Lossless and Hi-Res.
    var isLossless = false
    var isHiRes = false
    var isFavorite = false
    /// Hides songs that cannot play now.
    var isAvailable = false
    var isNeverPlayed = false
    var sourceID: UUID?
    var codec: TrackCodec?
}

struct SongQuery: Sendable, Equatable {
    /// The two "played" orders show only songs that were played.
    enum Order: Sendable, CaseIterable { case title, recentlyAdded, artist, album, recentlyPlayed, mostPlayed }
    var order: Order = .title
    var mergesDuplicates = true
    var limit: Int?
    var offset = 0
    var filter = SongFilter()
}
