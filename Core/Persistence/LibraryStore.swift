import Foundation
import iMusicCore
import SwiftData

/// The one door to the library. Screens, the player and the scanner all go through it.
///
/// It is a plain actor in front of the model actor on purpose: a model actor made on the main
/// thread does its work there, and would make scrolling stutter during a scan.
actor LibraryStore {
    /// How long a removed song can be brought back with Undo.
    static let undoTime: Duration = .seconds(6)

    private let container: ModelContainer
    private lazy var database = LibraryDatabase(modelContainer: container)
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
    func changes() -> AsyncStream<LibraryChange> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: LibraryChange.self, bufferingPolicy: .bufferingNewest(64))
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopListening(id) }
        }
        return stream
    }

    private func stopListening(_ id: UUID) { listeners[id] = nil }
    private func announce(_ change: LibraryChange) { for listener in listeners.values { listener.yield(change) } }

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
        guard !ids.isEmpty else { return }
        try await database.setAvailability(availability, for: ids)
        announce(.tracks(updated: Set(ids), removed: []))
    }

    func refreshDuplicates() async throws {
        try await database.refreshDuplicates()
        announce(.reloadEverything)
    }

    // MARK: Songs

    func songs(_ query: SongQuery = SongQuery()) async throws -> [TrackRow] { try await database.songs(query) }
    func facts(_ ids: [UUID]) async throws -> [TrackFacts] { try await database.facts(ids) }

    func setFavorite(_ isFavorite: Bool, for id: UUID) async throws {
        try await database.setFavorite(isFavorite, for: id)
        announce(.tracks(updated: [id], removed: []))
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

    func requestRemoval(of id: UUID) async throws {
        try await database.requestRemoval(of: id, at: .now)
        announce(.tracks(updated: [], removed: [id]))
    }

    func undoRemoval(of id: UUID) async throws {
        try await database.undoRemoval(of: id)
        announce(.tracks(updated: [id], removed: []))
    }

    /// - Parameter age: removals at least this old are completed. Zero completes all.
    func finishRemovals(olderThan age: TimeInterval) async throws {
        let now = Date.now
        let removed = try await database.finishRemovals(before: now - age, now: now)
        guard !removed.isEmpty else { return }
        announce(.tracks(updated: [], removed: removed))
        try await refreshDuplicates() // another copy of the song may have been hidden
    }
}
