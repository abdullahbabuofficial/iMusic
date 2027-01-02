import Foundation
import iMusicCore

/// The real library behind TrackURLProviding and PlaybackLibrary.
struct LibraryPlayback: PlaybackLibrary, TrackURLProviding {
    let store: LibraryStore
    let folders: FolderAccess
    let catalog: PlaybackCatalog

    func rows(_ ids: [UUID]) async -> [UUID: TrackRow] { (try? await catalog.rows(ids)) ?? [:] }
    func existing(_ ids: Set<UUID>) async -> Set<UUID>? { try? await catalog.existing(ids) }
    func countPlay(of id: UUID) async { try? await store.countPlay(of: id) }
    func changes() async -> AsyncStream<LibraryChange> { await store.changes() }

    func song(for trackID: UUID) async throws(TrackProblem) -> PlayableSong {
        guard let record = try? await catalog.record(trackID) else { throw .sourceMissing }
        switch record.availability {
        case .unsupported: throw .unsupported
        case .copyProtected: throw .copyProtected
        // The others can be out of date: a drive may be back since the last scan.
        case .ready, .notDownloaded, .sourceMissing, .damaged: break
        }
        if let id = LocationKey.mediaID(in: record.locationKey) {
            return PlayableSong(url: try MediaSongFile.url(for: id), matchGain: record.gain, place: record.place)
        }
        guard let path = LocationKey.path(in: record.locationKey), let source = record.source,
              let folder = try? await folders.open(source) else { throw .sourceMissing }
        let url = folder.url.appending(path: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw record.availability == .notDownloaded ? .notDownloaded : .sourceMissing
        }
        let trim = MP3Trim.read(url)
        return PlayableSong(url: url, access: folder.lease, matchGain: record.gain, place: record.place,
                            trimStart: trim.start, trimEnd: trim.end)
    }
}

extension LocationKey {
    /// The Music app's ID of a song, for keys made by `media`.
    static func mediaID(in key: String) -> UInt64? {
        key.hasPrefix("m:") ? UInt64(key.dropFirst(2)) : nil
    }
}
