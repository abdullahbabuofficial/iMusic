import Foundation
import iMusicCore

/// Keeps the songs of the Music app in our library. Favorites, play counts and edited tags stay ours.
actor MediaLibrarySync {
    private let store: LibraryStore
    private let library: any MediaLibraryProviding
    /// The Music app's own tags at the last sync, to see what changed. Losing it only makes one sync slower.
    private let memory: URL
    /// The Music app sends many notifications while it downloads.
    private let quiet: Duration
    private var last: Task<ScanSummary?, any Error>?

    init(store: LibraryStore, library: any MediaLibraryProviding, memory: URL, quiet: Duration = .seconds(2)) {
        self.store = store
        self.library = library
        self.memory = memory
        self.quiet = quiet
    }

    static func defaultMemory() -> URL { URL.applicationSupportDirectory.appending(path: "MusicApp.json") }

    /// Asks once. When the answer is yes, the Music app is one of the sources. Its songs come with `sync`.
    func ask() async throws -> MediaLibraryPermission {
        let answer = await library.askPermission()
        if answer == .allowed, try await source() == nil { _ = try await store.addSource(kind: .mediaLibrary, name: "Music") }
        return answer
    }

    /// Asks, and adds the songs.
    func connect() async throws -> MediaLibraryPermission {
        let answer = try await ask()
        if answer == .allowed { try await sync() }
        return answer
    }

    /// Nil when the user did not add the Music app, or took the permission back. Songs then stay as
    /// they are, and their source is marked as not connected.
    @discardableResult
    func sync() async throws -> ScanSummary? {
        // One after the other. A running sync may have read the list before the last change, so it is not joined.
        let previous = last
        let task = Task {
            _ = try? await previous?.value
            return try await self.work()
        }
        last = task
        return try await task.value
    }

    /// Syncs now, and again after each change in the Music app, until the task is cancelled.
    func follow() async {
        let changes = library.changes()
        _ = try? await sync()
        for await _ in changes {
            try? await Task.sleep(for: quiet)
            if Task.isCancelled { return }
            _ = try? await sync()
        }
    }

    private func source() async throws -> SourceInfo? {
        try await store.sources().first { $0.kind == .mediaLibrary }
    }

    private func work() async throws -> ScanSummary? {
        guard let source = try await source() else { return nil }
        guard library.permission == .allowed else {
            if source.isConnected { try await store.setConnected(false, for: source.id) }
            return nil
        }
        let found = try await library.songs()
        if !source.isConnected { try await store.setConnected(true, for: source.id) }

        let last = remembered()
        let now = Dictionary(found.map { ($0.persistentID, $0) }, uniquingKeysWith: { first, _ in first })
        let stored = try await store.musicAppSongs()
        let rows = Dictionary(stored.map { ($0.row.id, $0.row) }, uniquingKeysWith: { first, _ in first })
        // Without our memory the tags in the library tell which song it was: the ones it came with, not edited ones.
        var original: [UUID: MediaSong] = [:]
        for (persistentID, row) in stored where last[persistentID] == nil && now[persistentID] == nil {
            guard let tags = try await store.details(of: row.id)?.tags.file else { continue }
            original[row.id] = MediaSong(persistentID: persistentID, title: tags.title, artist: tags.artist, album: tags.album, duration: row.duration)
        }
        let diff = MediaLibraryDiff(
            known: Dictionary(stored.map { ($0.row.id, last[$0.persistentID]?.song ?? original[$0.row.id] ?? MediaSong($0.persistentID, $0.row)) },
                              uniquingKeysWith: { first, _ in first }),
            found: now.values.map(\.song)
        )

        var updates: [(trackID: UUID, song: MediaLibrarySong)] = diff.renumbered.compactMap { match in
            now[match.song.persistentID].map { (match.trackID, $0) }
        }
        var moved: [Availability: [UUID]] = [:]
        for (persistentID, row) in stored {
            guard let song = now[persistentID] else { continue }
            if let old = last[persistentID], old.tags == song.tags, old.duration == song.duration {
                if row.availability != song.availability { moved[song.availability, default: []].append(row.id) }
            } else {
                updates.append((row.id, song))
            }
        }
        let missing = diff.missing.filter { rows[$0]?.availability != .sourceMissing }
        let added = diff.added.compactMap { now[$0.persistentID] }

        try await store.add(added, present: now.keys, to: source.id)
        try await store.update(updates, in: source.id)
        for (availability, ids) in moved { try await store.setAvailability(availability, for: ids) }
        try await store.setAvailability(.sourceMissing, for: missing)

        // A song the user removed from iMusic is "added" each time, and the store keeps it away.
        let new = added.filter { last[$0.persistentID] == nil }
        var summary = ScanSummary()
        summary.added = new.count
        summary.changed = updates.count + moved.values.joined().count
        summary.missing = missing.count
        summary.problems = new.count { $0.availability == .copyProtected }
        if summary != ScanSummary() { try await store.refreshDuplicates() }

        // A missing song is remembered too, so it is recognised when it comes back with a new ID.
        let absent = Dictionary(stored.compactMap { song in
            now[song.persistentID] == nil ? last[song.persistentID].map { (song.persistentID, $0) } : nil
        }, uniquingKeysWith: { first, _ in first })
        let next = now.merging(absent) { current, _ in current }
        if next != last { remember(next) }
        return summary
    }

    private func remembered() -> [UInt64: MediaLibrarySong] {
        guard let data = try? Data(contentsOf: memory),
              let songs = try? JSONDecoder().decode([MediaLibrarySong].self, from: data) else { return [:] }
        return Dictionary(songs.map { ($0.persistentID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func remember(_ songs: [UInt64: MediaLibrarySong]) {
        try? JSONEncoder().encode(Array(songs.values)).write(to: memory, options: .atomic)
    }
}

private extension MediaSong {
    init(_ persistentID: UInt64, _ row: TrackRow) {
        self.init(persistentID: persistentID, title: row.title, artist: row.artist, album: row.album, duration: row.duration)
    }
}
