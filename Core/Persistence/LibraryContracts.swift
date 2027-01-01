import Foundation
import iMusicCore

/// Where a song is, as text that is stable across launches.
enum LocationKey {
    static func file(source: UUID, path: String) -> String { source.uuidString + "/" + TextKey.path(path) }
    static func media(_ persistentID: UInt64) -> String { "m:\(persistentID)" }

    /// The path inside its source. Nil for Music app songs.
    static func path(in key: String) -> String? {
        guard !key.hasPrefix("m:"), let slash = key.firstIndex(of: "/") else { return nil }
        return String(key[key.index(after: slash)...])
    }
}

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

struct SongQuery: Sendable, Equatable {
    enum Order: Sendable { case title, recentlyAdded }
    var order: Order = .title
    var mergesDuplicates = true
    var limit: Int?
    var offset = 0
}
