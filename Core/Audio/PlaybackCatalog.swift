import Foundation
import iMusicCore
import SwiftData

/// What the library knows about one song, for playing it.
struct PlaybackRecord: Sendable {
    var locationKey: String
    var source: SourceInfo?
    var availability: Availability
    var place: AlbumPlace?
    /// Match Song Volume: what to multiply the samples by. 1 until the song, or its whole album, is measured.
    var gain: Float
}

/// Reads for the player, and never writes. No model object leaves it.
///
/// Each read uses a new context, so it always sees what LibraryStore saved last.
actor PlaybackCatalog {
    private let container: ModelContainer
    private let levels: AnalysisStore
    /// The album whose songs were asked for last. Its gain stays the same until a song from elsewhere comes,
    /// because measuring can finish in the middle of it, and the level must not jump between two songs.
    private var current: AlbumGain?

    private struct AlbumGain {
        var album: UUID
        /// With another file the gain is not safe any more: it could make the new one clip.
        var files: [UUID: FileStamp?]
        var decibels: Double
    }

    init(container: ModelContainer, levels: AnalysisStore) {
        self.container = container
        self.levels = levels
    }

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

    func record(_ id: UUID) async throws -> PlaybackRecord? {
        let context = ModelContext(container)
        guard let track = try context.fetch(Self.tracks([id])).first else { return nil }
        var source: SourceInfo?
        if let sourceID = track.sourceID {
            source = try context.fetch(FetchDescriptor<MusicSource>(predicate: #Predicate { $0.id == sourceID })).first?.info
        }
        var place: AlbumPlace?
        var album: [(id: UUID, file: FileStamp?)] = []
        if let albumID = track.albumID {
            place = AlbumPlace(album: albumID, disc: track.discNumber, track: track.trackNumber)
            let ready = Availability.ready.rawValue
            var songs = FetchDescriptor<Track>(predicate: #Predicate {
                $0.albumID == albumID && $0.availabilityRaw == ready && $0.removalRequestedAt == nil
            })
            songs.propertiesToFetch = [\.id, \.fileSize, \.modifiedAt]
            album = try context.fetch(songs).map { ($0.id, Self.stamp($0)) }
        }
        let key = track.locationKey, availability = track.availability, song = (id: id, file: Self.stamp(track))
        // One gain for a whole album, so the level never jumps at a join.
        let decibels: Double
        if let place, album.count > 1 {
            let files = Dictionary(album.map { ($0.id, $0.file) }) { first, _ in first }
            if let current, current.album == place.album, current.files == files {
                decibels = current.decibels
            } else {
                decibels = VolumeMatch.albumGain(for: await levels.levels(for: album))
                current = AlbumGain(album: place.album, files: files, decibels: decibels)
            }
        } else {
            decibels = VolumeMatch.gain(for: await levels.levels(for: [song]).first ?? nil)
            current = nil
        }
        return PlaybackRecord(locationKey: key, source: source, availability: availability,
                              place: place, gain: VolumeMatch.factor(decibels: decibels))
    }

    /// Nil for a Music app song, which has no file to compare.
    private static func stamp(_ track: Track) -> FileStamp? {
        guard let size = track.fileSize, let date = track.modifiedAt else { return nil }
        return FileStamp(size: size, modifiedAt: date)
    }

    private static func tracks(_ ids: [UUID]) -> FetchDescriptor<Track> {
        FetchDescriptor<Track>(predicate: #Predicate { ids.contains($0.id) && $0.removalRequestedAt == nil })
    }
}
