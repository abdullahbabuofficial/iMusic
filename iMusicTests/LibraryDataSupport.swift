import Foundation
import iMusicCore
import SwiftData
import Testing
@testable import iMusic

/// A library in memory, filled with facts instead of files.
struct DataLab {
    let container: ModelContainer
    let store: LibraryStore
    let source: SourceInfo

    /// - Parameter onDisk: a real file, as in the app. Saving is then slower than in memory.
    init(kind: SourceKind = .linkedFolder, onDisk: Bool = false) async throws {
        if onDisk {
            let schema = Schema(versionedSchema: LibrarySchemaV1.self)
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".store")
            container = try ModelContainer(
                for: schema, migrationPlan: LibraryMigrationPlan.self,
                configurations: ModelConfiguration("Library", schema: schema, url: file, cloudKitDatabase: .none)
            )
        } else {
            container = try LibraryStore.makeContainer(inMemory: true)
        }
        store = LibraryStore(container: container)
        source = try await store.addSource(kind: kind, name: "Music")
    }

    func patch(
        _ path: String, _ title: String, artist: String = "", album: String = "", albumArtist: String = "", genre: String = "",
        track: Int? = nil, disc: Int? = nil, year: Int? = nil, isCompilation: Bool = false, duration: Double = 200,
        codec: TrackCodec = .flac, rate: Double = 44_100, size: Int64 = 1_000, art: String? = nil, lyrics: String? = nil,
        availability: Availability = .ready
    ) -> TrackPatch {
        TrackPatch(
            locationKey: LocationKey.file(source: source.id, path: path), existingID: nil, fileSize: size,
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_000), fingerprint: "print " + path,
            tags: TrackTags(title: title, artist: artist, album: album, albumArtist: albumArtist, genre: genre,
                            track: track, disc: disc, year: year, isCompilation: isCompilation),
            format: AudioFormat(codec: codec, sampleRate: rate), duration: duration, lyrics: lyrics, artworkKey: art,
            availability: availability
        )
    }

    /// What a scan does at its end.
    func scan(_ patches: [TrackPatch]) async throws {
        try await store.apply(patches, to: source.id)
        try await store.refreshDuplicates()
    }

    func songs(_ order: SongQuery.Order = .title, _ filter: SongFilter = SongFilter()) async throws -> [String] {
        try await store.songs(SongQuery(order: order, filter: filter)).map(\.title)
    }

    func id(_ title: String) async throws -> UUID {
        try #require(try await store.songs(SongQuery(mergesDuplicates: false)).first { $0.title == title }).id
    }
}
