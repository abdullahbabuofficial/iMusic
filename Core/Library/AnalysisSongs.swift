import Foundation
import iMusicCore

/// A song that can be read now. Keep `lease` until reading ends, or the folder closes.
struct OpenSong: Sendable {
    var url: URL
    var lease: FolderLease
    /// Seconds, for a Music app song. It has no file date, so its length shows that the sound was replaced.
    var duration: Double?
}

struct AnalysisLibrary: Sendable {
    var all: Set<UUID>
    var playable: [UUID]
}

/// Where the queue gets its songs.
protocol AnalysisSongs: Sendable {
    /// Nil when the library cannot be read now.
    func library() async -> AnalysisLibrary?
    /// Nil when the song is not here: a folder that is not connected, or a song still in iCloud.
    func open(_ id: UUID) async -> OpenSong?
}

/// Finds the file, or the Music app address, behind a track ID.
actor LibrarySongFiles: AnalysisSongs {
    private enum Place { case file(SourceInfo, path: String), musicApp(UInt64, duration: Double) }

    private let store: LibraryStore
    private let access: FolderAccess
    private let musicApp: any MediaLibraryProviding
    private var places: [UUID: Place] = [:]

    init(store: LibraryStore, access: FolderAccess, musicApp: any MediaLibraryProviding) {
        self.store = store
        self.access = access
        self.musicApp = musicApp
    }

    func library() async -> AnalysisLibrary? {
        guard let rows = try? await store.songs(SongQuery(order: .recentlyAdded, mergesDuplicates: false)),
              let found = try? await findPlaces(rows) else { return nil }
        places = found
        return AnalysisLibrary(all: Set(rows.map(\.id)), playable: rows.map(\.id).filter { found[$0] != nil })
    }

    func open(_ id: UUID) async -> OpenSong? {
        if let song = await openKnown(id) { return song }
        // New, or renamed since the last look.
        guard await library() != nil else { return nil }
        return await openKnown(id)
    }

    private func openKnown(_ id: UUID) async -> OpenSong? {
        switch places[id] {
        case .file(let source, let path)?:
            guard let folder = try? await access.open(source) else { return nil }
            let url = folder.url.appending(path: path, directoryHint: .notDirectory)
            guard (try? url.checkResourceIsReachable()) == true else { return nil }
            return OpenSong(url: url, lease: folder.lease)
        case .musicApp(let persistentID, let duration)?:
            return await musicApp.assetURL(for: persistentID).map { OpenSong(url: $0, lease: FolderLease {}, duration: duration) }
        case nil:
            return nil
        }
    }

    private func findPlaces(_ rows: [TrackRow]) async throws -> [UUID: Place] {
        let ready = Set(rows.lazy.filter { $0.availability == .ready }.map(\.id))
        var result: [UUID: Place] = [:]
        for source in try await store.sources() where source.isConnected && source.kind != .mediaLibrary {
            for known in try await store.known(in: source.id).files where ready.contains(known.trackID) {
                result[known.trackID] = .file(source, path: known.file.path)
            }
        }
        for song in rows where ready.contains(song.id) {
            if let persistentID = song.musicAppID { result[song.id] = .musicApp(persistentID, duration: song.duration) }
        }
        return result
    }
}
