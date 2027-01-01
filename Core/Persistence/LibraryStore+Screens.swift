import Foundation
import iMusicCore

// What the library, smart, search and settings screens read. `merging` follows the setting
// "Merge duplicate songs": true shows only the best copy of each song.

extension LibraryStore {
    // MARK: Songs

    /// The number of songs in the whole list, not only in the window of the query.
    func songCount(_ query: SongQuery = SongQuery()) async throws -> Int { try await database.songCount(query) }

    /// IDs in the order of the list, for Play and Shuffle.
    func songIDs(_ query: SongQuery = SongQuery()) async throws -> [UUID] { try await database.songIDs(query) }

    /// For Song Info, Edit Tags and the question before Remove. Nil when the song is gone.
    /// Save edits with `setEdits(TagEdits(from: file, to: wanted), for:)`.
    func details(of id: UUID) async throws -> SongDetails? { try await database.details(of: id) }

    /// On Repeat: the songs played most in the last days.
    func onRepeat(days: Int = 30, limit: Int = 50) async throws -> [PlayedSong] {
        try await database.mostPlayed(since: .now - Double(days) * 86_400, limit: limit)
    }

    // MARK: Albums, artists, genres

    func albums(sort: AlbumSort = .title, compilationsOnly: Bool = false, merging: Bool = true) async throws -> [AlbumRow] {
        try await database.loadedCatalog().albumRows(sort: sort, compilationsOnly: compilationsOnly, merging: merging)
    }

    func album(_ id: UUID, merging: Bool = true) async throws -> AlbumDetail? {
        try await database.loadedCatalog().albumDetail(id, merging: merging)
    }

    func artists(merging: Bool = true) async throws -> [ArtistRow] {
        try await database.loadedCatalog().artistRows(merging: merging)
    }

    func artist(_ id: UUID, merging: Bool = true) async throws -> ArtistDetail? {
        try await database.loadedCatalog().artistDetail(id, merging: merging)
    }

    func genres(merging: Bool = true) async throws -> [GenreRow] {
        try await database.loadedCatalog().genreRows(merging: merging)
    }

    /// - Parameter id: `GenreRow.id`.
    func genre(_ id: String, merging: Bool = true) async throws -> GenreDetail? {
        try await database.loadedCatalog().genreDetail(id, merging: merging)
    }

    // MARK: Playlists

    func playlists(sort: PlaylistSort = .name, merging: Bool = true) async throws -> [PlaylistRow] {
        try await database.loadedCatalog().playlistRows(sort: sort, now: .now, merging: merging)
    }

    func playlist(_ id: UUID, merging: Bool = true) async throws -> PlaylistDetail? {
        try await database.loadedCatalog().playlistDetail(id, now: .now, merging: merging)
    }

    @discardableResult
    func createPlaylist(_ name: String, songs: [UUID] = []) async throws -> UUID {
        let id = try await database.makePlaylist(name, rules: nil, songs: songs, now: .now)
        announce(.playlists([id]))
        return id
    }

    @discardableResult
    func createSmartPlaylist(_ name: String, rules: SmartRules) async throws -> UUID {
        let id = try await database.makePlaylist(name, rules: rules, songs: [], now: .now)
        announce(.playlists([id]))
        return id
    }

    /// - Parameter name: made by the screen, because "Copy of" must be translated.
    @discardableResult
    func duplicatePlaylist(_ id: UUID, named name: String) async throws -> UUID {
        let copy = try await database.duplicatePlaylist(id, name: name, now: .now)
        announce(.playlists([copy]))
        return copy
    }

    func renamePlaylist(_ id: UUID, to name: String) async throws {
        try await database.changePlaylist(id) { $0.name = name }
        announce(.playlists([id]))
    }

    func setPinned(_ isPinned: Bool, playlist id: UUID) async throws {
        try await database.changePlaylist(id) { $0.isPinned = isPinned }
        announce(.playlists([id]))
    }

    /// Only for a smart playlist. A normal one would lose its songs.
    func setRules(_ rules: SmartRules, playlist id: UUID) async throws {
        try await database.changePlaylist(id) { playlist in
            guard playlist.rulesData != nil else { throw PlaylistProblem.notFound }
            playlist.rulesData = try JSONEncoder().encode(rules)
        }
        announce(.playlists([id]))
    }

    /// Adds to the end.
    /// - Parameter allowingRepeats: false skips songs that are already in the playlist.
    @discardableResult
    func addSongs(_ songs: [UUID], toPlaylist id: UUID, allowingRepeats: Bool = false) async throws -> PlaylistAddition {
        let result = try await database.addSongs(songs, to: id, allowingRepeats: allowingRepeats)
        if result.added > 0 { announce(.playlists([id])) }
        return result
    }

    /// - Parameter items: `PlaylistItem.id`, not song IDs. The songs stay in the library.
    func removeItems(_ items: [UUID], fromPlaylist id: UUID) async throws {
        try await database.removeItems(items, from: id)
        announce(.playlists([id]))
    }

    /// - Parameter target: the item they go in front of. Nil moves them to the end.
    func moveItems(_ items: [UUID], before target: UUID?, inPlaylist id: UUID) async throws {
        try await database.moveItems(items, before: target, in: id)
        announce(.playlists([id]))
    }

    /// Hides the playlist. Call `finishDeletingPlaylist` when the time for Undo is over. Otherwise the next launch does it.
    func deletePlaylist(_ id: UUID) async throws {
        let now = Date.now
        try await database.changePlaylist(id) { $0.removalRequestedAt = now }
        announce(.playlists([id]))
    }

    func undoDeletingPlaylist(_ id: UUID) async throws {
        try await database.changePlaylist(id) { $0.removalRequestedAt = nil }
        announce(.playlists([id]))
    }

    func finishDeletingPlaylist(_ id: UUID) async throws {
        _ = try await database.finishPlaylistRemovals(before: .distantFuture, only: id)
        announce(.playlists([id]))
    }

    // MARK: Smart collections and stations

    /// Every ready-made collection with its count, also the empty ones.
    func smartCollections(merging: Bool = true) async throws -> [SmartCollectionRow] {
        try await database.loadedCatalog().collectionRows(now: .now, merging: merging)
    }

    func songs(in collection: SmartCollection, merging: Bool = true) async throws -> [TrackRow] {
        try await database.loadedCatalog().songs(in: collection, now: .now, merging: merging).map(\.row)
    }

    /// Also for the live count while the user builds rules.
    func songs(fitting rules: SmartRules, merging: Bool = true) async throws -> [TrackRow] {
        try await database.loadedCatalog().songs(fitting: rules, now: .now, merging: merging).map(\.row)
    }

    /// Only stations that have enough songs.
    func stations(limit: Int = 12, merging: Bool = true) async throws -> [StationRow] {
        try await database.loadedCatalog().stationRows(limit: limit, merging: merging)
    }

    /// A new mix each time.
    func station(_ seed: StationBuilder.Seed, limit: Int = 100, merging: Bool = true) async throws -> StationSongs {
        var random = SystemRandomNumberGenerator()
        return try await database.loadedCatalog().station(seed, limit: limit, merging: merging, using: &random)
    }

    // MARK: Search

    /// - Parameter limit: the most results in each group.
    func search(_ text: String, limit: Int = 50, merging: Bool = true) async throws -> SearchResults {
        try await database.search(text, limit: limit, merging: merging, now: .now)
    }

    // MARK: Folders, formats, storage

    /// - Parameter path: `FolderRow.path`, or "" for the linked folder itself.
    func folder(_ path: String = "", in sourceID: UUID) async throws -> FolderListing {
        try await database.loadedCatalog().folder(path, in: sourceID)
    }

    /// Every song in a folder and the folders inside it, for Play and Shuffle.
    func songIDs(inFolder path: String, of sourceID: UUID) async throws -> [UUID] {
        try await database.loadedCatalog().songIDs(inFolder: path, of: sourceID)
    }

    func formats() async throws -> [FormatRow] { try await database.loadedCatalog().formatRows() }
    func storage() async throws -> [SourceUsage] { try await database.storage() }
    func totals(merging: Bool = true) async throws -> LibraryTotals { try await database.loadedCatalog().totals(merging: merging) }

    // MARK: Widgets

    /// - Parameter elapsed: seconds into the song at this moment.
    func widgetSnapshot(nowPlaying: UUID?, isPlaying: Bool, elapsed: Double) async throws -> WidgetSnapshot {
        try await database.loadedCatalog().widgetSnapshot(nowPlaying: nowPlaying, isPlaying: isPlaying, elapsed: elapsed, asOf: .now)
    }
}
