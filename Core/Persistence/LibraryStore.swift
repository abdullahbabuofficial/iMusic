import Foundation
import iMusicCore
import SwiftData

/// The one door to the library. Screens, the player and the scanner all go through it.
///
/// It and LibraryDatabase are plain actors on purpose: a model actor made on the main
/// thread does its work there, and would make scrolling stutter during a scan.
/// Use one store for each container.
actor LibraryStore {
    /// How long a removed song can be brought back with Undo.
    static let undoTime: Duration = {
        #if DEBUG
        if TestLaunch() != nil { return .seconds(40) } // a test Mac needs longer than a person
        #endif
        return .seconds(6)
    }()

    /// A play counts for On Repeat for this long. The play count of a song never expires.
    private static let playHistory: TimeInterval = 365 * 86_400

    private let container: ModelContainer
    lazy var database = LibraryDatabase(modelContainer: container)
    private let startedAt = Date.now
    private var hasCleanedUp = false
    private var listeners: [UUID: AsyncStream<LibraryChange>.Continuation] = [:]

    init(container: ModelContainer) { self.container = container }

    /// The library stays in the app's own folder. iOS ends an app that holds a database lock
    /// in a shared App Group folder while it is suspended.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: LibrarySchemaV1.self)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("Library", schema: schema, isStoredInMemoryOnly: true,
                                               groupContainer: .none, cloudKitDatabase: .none)
        } else {
            let folder = URL.applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            configuration = ModelConfiguration("Library", schema: schema, url: folder.appending(path: "iMusic.store"),
                                               cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, migrationPlan: LibraryMigrationPlan.self, configurations: configuration)
    }

    // MARK: Changes

    /// A new stream for each caller. It ends when the caller stops listening.
    ///
    /// - Parameter latestOnly: for screens, which read everything again anyway. A scan sends many changes.
    func changes(latestOnly: Bool = false) -> AsyncStream<LibraryChange> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: LibraryChange.self, bufferingPolicy: .bufferingNewest(latestOnly ? 1 : 64))
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopListening(id) }
        }
        return stream
    }

    private func stopListening(_ id: UUID) { listeners[id] = nil }
    func announce(_ change: LibraryChange) { for listener in listeners.values { listener.yield(change) } }

    // MARK: Sources

    func sources() async throws -> [SourceInfo] { try await database.sources() }

    func addSource(kind: SourceKind, name: String, bookmark: Data? = nil) async throws -> SourceInfo {
        let source = try await database.addSource(kind: kind, name: name, bookmark: bookmark, now: .now)
        announce(.sources([source.id]))
        return source
    }

    /// Finding a folder again keeps the same source, so favorites and play counts stay.
    func relink(_ sourceID: UUID, bookmark: Data) async throws {
        try await database.setBookmark(bookmark, for: sourceID)
        announce(.sources([sourceID]))
    }

    func setConnected(_ isConnected: Bool, for sourceID: UUID) async throws {
        try await database.setConnected(isConnected, for: sourceID)
        announce(.sources([sourceID]))
    }

    // MARK: Scanning

    func known(in sourceID: UUID) async throws -> KnownLibrary { try await database.known(in: sourceID) }

    func apply(_ patches: [TrackPatch], to sourceID: UUID) async throws {
        for batch in patches.batches(of: 200) {
            let written = try await database.apply(batch, to: sourceID, now: .now)
            if !written.isEmpty { announce(.tracks(updated: written, removed: [])) }
        }
    }

    func setAvailability(_ availability: Availability, for ids: [UUID]) async throws {
        // In parts, so a list can load while a whole folder is marked missing.
        for batch in ids.batches(of: 500) {
            try await database.setAvailability(availability, for: batch)
            announce(.tracks(updated: Set(batch), removed: []))
        }
    }

    func refreshDuplicates() async throws {
        if try await database.refreshDuplicates() { announce(.reloadEverything) }
    }

    // MARK: Songs

    func songs(_ query: SongQuery = SongQuery()) async throws -> [TrackRow] { try await database.songs(query) }
    func facts(_ ids: [UUID]) async throws -> [TrackFacts] { try await database.facts(ids) }

    func setFavorite(_ isFavorite: Bool, for id: UUID) async throws { try await setFavorite(isFavorite, for: [id]) }

    func setFavorite(_ isFavorite: Bool, for ids: [UUID]) async throws {
        try await database.change(ids) { $0.isFavorite = isFavorite }
        announce(.tracks(updated: Set(ids), removed: []))
    }

    func countPlay(of id: UUID) async throws {
        try await database.countPlay(of: id, at: .now)
        announce(.tracks(updated: [id], removed: []))
    }

    func setEdits(_ edits: TagEdits?, for id: UUID) async throws {
        try await database.setEdits(edits, for: id)
        announce(.tracks(updated: [id], removed: []))
        try await refreshDuplicates()
    }

    // MARK: Removing

    func requestRemoval(of id: UUID) async throws { try await requestRemoval(of: [id]) }
    func undoRemoval(of id: UUID) async throws { try await undoRemoval(of: [id]) }

    func requestRemoval(of ids: [UUID]) async throws {
        try await database.requestRemoval(of: ids, at: .now)
        announce(.tracks(updated: [], removed: Set(ids)))
    }

    func undoRemoval(of ids: [UUID]) async throws {
        try await database.undoRemoval(of: ids)
        announce(.tracks(updated: Set(ids), removed: []))
    }

    /// The first call, at launch, also finishes what an earlier launch left: deleted playlists and old plays.
    /// - Parameter age: removals at least this old are completed. Zero completes all.
    func finishRemovals(olderThan age: TimeInterval) async throws {
        let now = Date.now
        if !hasCleanedUp {
            hasCleanedUp = true
            _ = try await database.finishPlaylistRemovals(before: startedAt)
            try await database.deletePlays(before: now - Self.playHistory)
        }
        try await finishRemovals(nil, before: now - age)
    }

    /// Completes the removal of these songs only. Others may still wait for Undo.
    func finishRemovals(of ids: [UUID]) async throws { try await finishRemovals(Set(ids), before: .now) }

    private func finishRemovals(_ ids: Set<UUID>?, before date: Date) async throws {
        let removed = try await database.finishRemovals(ids, before: date, now: .now)
        guard !removed.isEmpty else { return }
        announce(.tracks(updated: [], removed: removed))
        try await refreshDuplicates() // another copy of the song may have been hidden
    }

    /// The Removed Songs list, newest first.
    func removedSongs() async throws -> [RemovedSong] { try await database.removedSongs() }

    /// Brings songs back with their ID, favorite, plays and edited tags. Playlists do not get them back.
    /// The next scan checks their files as usual.
    func restore(_ ids: [UUID]) async throws {
        let restored = try await database.restore(ids)
        announce(.tracks(updated: restored, removed: []))
        if !restored.isEmpty { try await refreshDuplicates() }
    }
}
