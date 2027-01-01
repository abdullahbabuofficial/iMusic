import Foundation
import iMusicCore
import SwiftData

/// What the library knows about one song, for playing it.
struct PlaybackRecord: Sendable {
    var locationKey: String
    var source: SourceInfo?
    var availability: Availability
    var place: AlbumPlace?
    var level: VolumeMatch.Level?
    /// Of every song on the album. Empty until all are measured, so the album never changes level halfway.
    var albumLevels: [VolumeMatch.Level]
}

/// Reads for the player, and never writes. No model object leaves it.
///
/// Each read uses a new context, so it always sees what LibraryStore saved last.
actor PlaybackCatalog {
    private let container: ModelContainer

    init(container: ModelContainer) { self.container = container }

    func rows(_ ids: [UUID]) throws -> [UUID: TrackRow] {
        let context = ModelContext(container)
        var rows: [UUID: TrackRow] = [:]
        for batch in ids.batches(of: 200) {
            for track in try context.fetch(Self.tracks(batch)) { rows[track.id] = track.row }
        }
        return rows
    }

    func existing(_ ids: Set<UUID>) throws -> Set<UUID> {
        let context = ModelContext(container)
        var found: Set<UUID> = []
        for batch in Array(ids).batches(of: 200) {
            var fetch = Self.tracks(batch)
            fetch.propertiesToFetch = [\.id]
            found.formUnion(try context.fetch(fetch).map(\.id))
        }
        return found
    }

    func record(_ id: UUID) throws -> PlaybackRecord? {
        guard let track = try ModelContext(container).fetch(Self.tracks([id])).first else { return nil }
        let albumLevels = track.album?.tracks.map(\.level) ?? []
        return PlaybackRecord(
            locationKey: track.locationKey, source: track.source?.info, availability: track.availability,
            place: track.album.map { AlbumPlace(album: $0.id, disc: track.discNumber, track: track.trackNumber) },
            level: track.level, albumLevels: albumLevels.contains(nil) ? [] : albumLevels.compactMap(\.self)
        )
    }

    private static func tracks(_ ids: [UUID]) -> FetchDescriptor<Track> {
        FetchDescriptor<Track>(predicate: #Predicate { ids.contains($0.id) && $0.removalRequestedAt == nil })
    }
}

private extension Track {
    var level: VolumeMatch.Level? { loudness.map { VolumeMatch.Level(loudness: $0, truePeak: truePeak) } }
}
