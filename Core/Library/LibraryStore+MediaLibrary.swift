import Foundation
import iMusicCore

// The store has no way to ask which track is which Music app song. Until it has one, a Music app song
// carries its ID in `artworkKey`, as "m:<ID>". That also tells screens where its cover is:
// `MediaLibraryProviding.artwork(for:side:)` instead of `ArtworkStore`. Only this file knows the format.

extension TrackRow {
    /// Nil for a song from a file.
    var musicAppID: UInt64? { MusicAppKey.persistentID(in: artworkKey) }
}

enum MusicAppKey {
    static func persistentID(in key: String?) -> UInt64? {
        guard let key, key.hasPrefix("m:") else { return nil }
        return UInt64(key.dropFirst(2))
    }
}

extension TrackPatch {
    /// - Parameter trackID: the song in our library, when it is already there.
    init(musicApp song: MediaLibrarySong, trackID: UUID?) {
        let key = LocationKey.media(song.persistentID)
        self.init(locationKey: key, existingID: trackID, fileSize: nil, modifiedAt: nil, fingerprint: nil,
                  tags: song.tags, format: AudioFormat(codec: .other, sampleRate: 0), duration: song.duration,
                  lyrics: nil, artworkKey: key, availability: song.availability)
    }
}

extension LibraryStore {
    /// Every Music app song in the library, except one whose removal waits for Undo.
    func musicAppSongs() async throws -> [(persistentID: UInt64, row: TrackRow)] {
        try await songs(SongQuery(mergesDuplicates: false)).compactMap { row in
            row.musicAppID.map { ($0, row) }
        }
    }

    /// Adds songs that are not in the library. Those the user removed stay away, also with a new ID.
    /// - Parameter present: every song that is in the Music app now.
    func add(_ songs: [MediaLibrarySong], present: some Sequence<UInt64>, to sourceID: UUID) async throws {
        guard !songs.isEmpty else { return }
        let patches = songs.map { TrackPatch(musicApp: $0, trackID: nil) }
        try await database.renumberRemoved(patches, present: Set(present.map(LocationKey.media)), in: sourceID)
        try await apply(patches, to: sourceID)
    }

    /// Updates songs that are already in the library. The store keeps the old tags of a song that cannot
    /// be played, so these are written as playable first, and then get their real state.
    func update(_ songs: [(trackID: UUID, song: MediaLibrarySong)], in sourceID: UUID) async throws {
        try await apply(songs.map { item in
            var patch = TrackPatch(musicApp: item.song, trackID: item.trackID)
            patch.availability = .ready
            return patch
        }, to: sourceID)
        for (availability, group) in Dictionary(grouping: songs, by: \.song.availability) where availability != .ready {
            try await setAvailability(availability, for: group.map(\.trackID))
        }
    }
}
