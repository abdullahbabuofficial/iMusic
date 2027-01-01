import Foundation
import iMusicCore
import Observation

@MainActor @Observable
final class SongsModel {
    private(set) var state: ScreenState<[TrackRow]> = .loading
    /// The song that can be brought back with Undo.
    private(set) var removed: TrackRow?

    private let store: LibraryStore
    private var removal: Task<Void, Never>?

    init(store: LibraryStore) { self.store = store }

    /// Loads the list and keeps it current until the screen goes away.
    func follow() async {
        let changes = await store.changes()
        await load()
        for await _ in changes {
            await load()
            // A scan sends many changes. Twice a second is enough.
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
        }
    }

    private func load() async {
        do {
            let songs = try await store.songs()
            state = songs.isEmpty ? .empty : .ready(songs)
        } catch {
            state = .failed(.interrupted)
        }
    }

    /// - Parameter keepsUndo: true while an assistive technology is on. Undo then stays until it is closed.
    func remove(_ song: TrackRow, keepsUndo: Bool) async {
        await finishRemoval()
        guard (try? await store.requestRemoval(of: song.id)) != nil else { return }
        removed = song
        guard !keepsUndo else { return }
        removal = Task {
            try? await Task.sleep(for: LibraryStore.undoTime)
            guard !Task.isCancelled else { return }
            await finishRemoval()
        }
    }

    func undo() async {
        removal?.cancel()
        guard let song = removed else { return }
        removed = nil
        try? await store.undoRemoval(of: song.id)
    }

    func finishRemoval() async {
        removal?.cancel()
        guard removed != nil else { return }
        removed = nil
        try? await store.finishRemovals(olderThan: 0)
    }
}
