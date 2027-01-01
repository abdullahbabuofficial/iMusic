import Foundation
import iMusicCore
import Synchronization
@testable import iMusic

/// A Music app whose songs, permission and changes the test decides.
final class FakeMediaLibrary: MediaLibraryProviding {
    private struct State {
        var permission: MediaLibraryPermission
        var answer: MediaLibraryPermission
        var songs: [MediaLibrarySong] = []
        var problem: SourceProblem?
        var listeners: [AsyncStream<Void>.Continuation] = []
    }
    private let state: Mutex<State>

    init(permission: MediaLibraryPermission = .allowed, answer: MediaLibraryPermission = .allowed,
         songs: [MediaLibrarySong] = []) {
        state = Mutex(State(permission: permission, answer: answer, songs: songs))
    }

    func set(_ songs: [MediaLibrarySong]) { state.withLock { $0.songs = songs } }
    func set(_ permission: MediaLibraryPermission) { state.withLock { $0.permission = permission } }
    func fail(with problem: SourceProblem?) { state.withLock { $0.problem = problem } }
    func announceChange() { state.withLock { $0.listeners.forEach { $0.yield() } } }

    var permission: MediaLibraryPermission { state.withLock { $0.permission } }
    func askPermission() async -> MediaLibraryPermission {
        state.withLock {
            if $0.permission == .notAsked { $0.permission = $0.answer }
            return $0.permission
        }
    }
    func songs() async throws(SourceProblem) -> [MediaLibrarySong] {
        let (permission, songs, problem) = state.withLock { ($0.permission, $0.songs, $0.problem) }
        if let problem { throw problem }
        guard permission == .allowed else { throw .accessDenied }
        return songs
    }
    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in state.withLock { $0.listeners.append(continuation) } }
    }
    func assetURL(for persistentID: UInt64) async -> URL? {
        let song = state.withLock { $0.songs.first { $0.persistentID == persistentID } }
        return song?.availability == .ready ? URL(string: "ipod-library://item/item.m4a?id=\(persistentID)") : nil
    }
    func artwork(for persistentID: UInt64, side: Int) async -> Data? { nil }
}

extension MediaLibrarySong {
    init(_ id: UInt64, _ title: String, artist: String = "Nora Vale", album: String = "Tidal Memory",
         duration: Double = 200, availability: Availability = .ready) {
        self.init(persistentID: id, tags: TrackTags(title: title, artist: artist, album: album),
                  duration: duration, availability: availability)
    }
}
