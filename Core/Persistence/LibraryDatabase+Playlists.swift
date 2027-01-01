import Foundation
import iMusicCore
import SwiftData

extension LibraryDatabase {
    func makePlaylist(_ name: String, rules: SmartRules?, songs: [UUID], now: Date) throws -> UUID {
        try write { context, catalog in
            let playlist = Playlist(name: name, createdAt: now, rulesData: try rules.map { try JSONEncoder().encode($0) })
            context.insert(playlist)
            let links = rules == nil ? try Self.append(songs, to: playlist, after: [], in: context) : []
            catalog.setPlaylist(playlist.catalogPlaylist(links: links))
            return playlist.id
        }
    }

    /// The copy of a smart playlist has the same rules and stays smart.
    func duplicatePlaylist(_ id: UUID, name: String, now: Date) throws -> UUID {
        guard let original = try loadedCatalog().playlists[id], !original.isRemoved else { throw PlaylistProblem.notFound }
        return try makePlaylist(name, rules: original.rules, songs: original.links.map(\.songID), now: now)
    }

    /// Changes name, pin, rules or the removal mark, never the songs.
    func changePlaylist(_ id: UUID, _ work: (Playlist) throws -> Void) throws {
        try write { context, catalog in
            let playlist = try Self.playlist(id, in: context)
            try work(playlist)
            catalog.setPlaylist(playlist.catalogPlaylist(links: catalog.playlists[id]?.links ?? []))
        }
    }

    func addSongs(_ ids: [UUID], to id: UUID, allowingRepeats: Bool) throws -> PlaylistAddition {
        try write { context, catalog in
            let playlist = try Self.editablePlaylist(id, in: context)
            let old = catalog.playlists[id]?.links ?? []
            var seen = allowingRepeats ? [] : Set(old.map(\.songID))
            let known = ids.filter { catalog.songs[$0] != nil }
            let new = known.filter { allowingRepeats || seen.insert($0).inserted }
            let links = try Self.append(new, to: playlist, after: old, in: context)
            catalog.setPlaylist(playlist.catalogPlaylist(links: old + links))
            return PlaylistAddition(added: new.count, alreadyThere: known.count - new.count)
        }
    }

    func removeItems(_ itemIDs: [UUID], from id: UUID) throws {
        let gone = Set(itemIDs)
        try reorder(id) { links in links.filter { !gone.contains($0.id) } }
    }

    /// - Parameter target: the line they go in front of. Nil moves them to the end.
    func moveItems(_ itemIDs: [UUID], before target: UUID?, in id: UUID) throws {
        let moving = Set(itemIDs)
        try reorder(id) { links in
            let moved = links.filter { moving.contains($0.id) }
            // The target can be one of the moved lines. Then the next line that stays is meant.
            let start = target.flatMap { target in links.firstIndex { $0.id == target } } ?? links.endIndex
            let next = links[start...].first { !moving.contains($0.id) }
            var rest = links.filter { !moving.contains($0.id) }
            let place = next.flatMap { next in rest.firstIndex(of: next) } ?? rest.endIndex
            rest.insert(contentsOf: moved, at: place)
            return rest
        }
    }

    /// Completes deletions asked for before `date`. Songs are never touched.
    func finishPlaylistRemovals(before date: Date, only id: UUID? = nil) throws -> Set<UUID> {
        let asked = #Predicate<Playlist> { if let asked = $0.removalRequestedAt { asked <= date } else { false } }
        guard try read({ try $0.fetchCount(FetchDescriptor(predicate: asked)) }) > 0 else { return [] }
        return try write { context, catalog in
            var removed: Set<UUID> = []
            for playlist in try context.fetch(FetchDescriptor<Playlist>(predicate: asked)) where id == nil || playlist.id == id {
                removed.insert(playlist.id)
                context.delete(playlist)
            }
            removed.forEach { catalog.removePlaylist($0) }
            return removed
        }
    }

    // MARK: Private

    private static func playlist(_ id: UUID, in context: ModelContext) throws -> Playlist {
        guard let playlist = try context.fetch(FetchDescriptor<Playlist>(predicate: #Predicate { $0.id == id })).first
        else { throw PlaylistProblem.notFound }
        return playlist
    }

    private static func editablePlaylist(_ id: UUID, in context: ModelContext) throws -> Playlist {
        let playlist = try playlist(id, in: context)
        guard playlist.rulesData == nil else { throw PlaylistProblem.isSmart }
        return playlist
    }

    private static func append(
        _ songs: [UUID], to playlist: Playlist, after old: [CatalogPlaylist.Link], in context: ModelContext
    ) throws -> [CatalogPlaylist.Link] {
        var tracks: [UUID: Track] = [:]
        for batch in Array(Set(songs)).batches(of: 500) {
            for track in try self.tracks(batch, in: context) { tracks[track.id] = track }
        }
        // Not the number of lines: a song removed from the library leaves a gap.
        let id = playlist.id
        var last = FetchDescriptor<PlaylistEntry>(predicate: #Predicate { $0.playlist?.id == id },
                                                  sortBy: [SortDescriptor(\.position, order: .reverse)])
        last.fetchLimit = 1
        let start = old.isEmpty ? 0 : (try context.fetch(last).first?.position ?? -1) + 1
        var entries: [PlaylistEntry] = [], links: [CatalogPlaylist.Link] = []
        for song in songs {
            guard let track = tracks[song] else { continue }
            let entry = PlaylistEntry(position: start + links.count)
            context.insert(entry)
            entry.track = track
            entries.append(entry)
            links.append(.init(id: entry.id, songID: song))
        }
        // All at once: one by one, each line would touch the whole list again.
        playlist.entries.append(contentsOf: entries)
        return links
    }

    /// Writes only the lines whose place changed, and deletes the ones that `change` leaves out.
    private func reorder(_ id: UUID, _ change: ([CatalogPlaylist.Link]) -> [CatalogPlaylist.Link]) throws {
        try write { context, catalog in
            let playlist = try Self.editablePlaylist(id, in: context)
            let links = change(catalog.playlists[id]?.links ?? [])
            let places = Dictionary(links.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            for entry in try context.fetch(FetchDescriptor<PlaylistEntry>(predicate: #Predicate { $0.playlist?.id == id })) {
                guard let place = places[entry.id] else {
                    context.delete(entry)
                    continue
                }
                if entry.position != place { entry.position = place }
            }
            catalog.setPlaylist(playlist.catalogPlaylist(links: links))
        }
    }
}
