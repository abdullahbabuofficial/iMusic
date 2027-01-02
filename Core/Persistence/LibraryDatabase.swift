import Dispatch
import Foundation
import iMusicCore
import SwiftData

/// Every read and write of the library. Only LibraryStore uses it, and no model object leaves it.
/// Use one for each container: it remembers the catalog, and a second one would not see its changes.
///
/// Each call works in a context of its own. A context that lives on remembers every object it has seen,
/// and each later save and fetch gets slower. That also makes a failed write harmless: its context is dropped.
actor LibraryDatabase {
    private let container: ModelContainer
    /// The light facts of every song. Filled at first need, then changed together with the database.
    private var catalog: LibraryCatalog?
    private var searches: [Bool: CatalogSearch] = [:]

    init(modelContainer: ModelContainer) { container = modelContainer }

    // MARK: The three ways to the database

    func read<Value>(_ work: (ModelContext) throws -> Value) throws -> Value {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let context = ModelContext(container)
        defer { withExtendedLifetime(context) {} } // models do not keep their context alive
        return try work(context)
    }

    /// Changes the database and the catalog together, or neither.
    func write<Value>(_ work: (ModelContext, inout LibraryCatalog) throws -> Value) throws -> Value {
        var next = try loadedCatalog()
        // Taken out, so changing it does not copy it. After an error it is read again from the database.
        catalog = nil
        let value = try read { context in
            let value = try work(context, &next)
            try context.save()
            return value
        }
        catalog = next
        return value
    }

    /// Changes songs one by one. Does not load the catalog when nothing needs it yet.
    /// - Parameter together: all songs are saved in one step, or none. For what the person undoes as one thing.
    func change(_ ids: [UUID], together: Bool = false, _ work: (Track) -> Void) throws {
        if together {
            return try read { context in
                var changed: [Track] = []
                for batch in ids.batches(of: 500) { changed += try Self.tracks(batch, in: context) }
                changed.forEach(work)
                try context.save()
                for track in changed { catalog?.set(track.catalogSong) }
            }
        }
        for batch in ids.batches(of: 500) {
            try read { context in
                let tracks = try Self.tracks(batch, in: context)
                tracks.forEach(work)
                try context.save()
                for track in tracks { catalog?.set(track.catalogSong) }
            }
        }
    }

    // MARK: Catalog

    func loadedCatalog() throws -> LibraryCatalog {
        if let catalog { return catalog }
        let loaded = try read { context in
            var result = LibraryCatalog()
            for album in try context.fetch(FetchDescriptor<Album>()) {
                result.setAlbum(CatalogGroup(id: album.id, matchKey: album.matchKey, name: album.title,
                                             sortName: album.sortTitle, artistID: album.artistID))
            }
            for artist in try context.fetch(FetchDescriptor<Artist>()) {
                result.setArtist(CatalogGroup(id: artist.id, matchKey: artist.matchKey, name: artist.name, sortName: artist.sortName))
            }
            var all = FetchDescriptor<Track>()
            all.propertiesToFetch = Track.catalogProperties
            let tracks = try context.fetch(all)
            for track in tracks { result.set(track.catalogSong) }

            let playlists = try context.fetch(FetchDescriptor<Playlist>())
            var entries = FetchDescriptor<PlaylistEntry>(sortBy: [SortDescriptor(\.position)])
            entries.relationshipKeyPathsForPrefetching = [\.track, \.playlist]
            var links: [UUID: [CatalogPlaylist.Link]] = [:]
            for entry in try context.fetch(entries) {
                guard let playlist = entry.playlist?.id, let song = entry.track?.id else { continue }
                links[playlist, default: []].append(.init(id: entry.id, songID: song))
            }
            for playlist in playlists { result.setPlaylist(playlist.catalogPlaylist(links: links[playlist.id] ?? [])) }
            // The songs must stay in memory until here, or each playlist line reads its song again.
            withExtendedLifetime(tracks) {}
            return result
        }
        catalog = loaded
        searches = [:] // version numbers start again
        return loaded
    }

    func search(_ text: String, limit: Int, merging: Bool, now: Date) throws -> SearchResults {
        let catalog = try loadedCatalog()
        let index: CatalogSearch
        if let ready = searches[merging], ready.version == catalog.searchVersion {
            index = ready
        } else {
            index = CatalogSearch(catalog, merging: merging)
            searches[merging] = index
        }
        return index.results(for: text, in: catalog, now: now, limit: limit)
    }

    // MARK: Sources

    func addSource(kind: SourceKind, name: String, bookmark: Data?, now: Date) throws -> SourceInfo {
        try read { context in
            let source = MusicSource(kindRaw: kind.rawValue, name: name, bookmark: bookmark, addedAt: now)
            context.insert(source)
            try context.save()
            return source.info
        }
    }

    func sources() throws -> [SourceInfo] {
        try read { try $0.fetch(FetchDescriptor<MusicSource>(sortBy: [SortDescriptor(\.addedAt)])).map(\.info) }
    }

    func setBookmark(_ bookmark: Data, for id: UUID) throws {
        try read { context in
            guard let source = try Self.source(id, in: context) else { return }
            source.bookmark = bookmark
            source.isConnected = true
            try context.save()
        }
    }

    func setConnected(_ isConnected: Bool, for id: UUID) throws {
        try read { context in
            guard let source = try Self.source(id, in: context), source.isConnected != isConnected else { return }
            source.isConnected = isConnected
            try context.save()
        }
    }

    func storage() throws -> [SourceUsage] {
        let sources = try read { context in
            try context.fetch(FetchDescriptor<MusicSource>(sortBy: [SortDescriptor(\.addedAt)])).map {
                SourceUsage(id: $0.id, kind: $0.info.kind, name: $0.name, isConnected: $0.isConnected, lastScanAt: $0.lastScanAt)
            }
        }
        return try loadedCatalog().usage(of: sources)
    }

    // MARK: Songs

    func songs(_ query: SongQuery) throws -> [TrackRow] {
        var fetch = query.descriptor
        fetch.propertiesToFetch = Track.rowProperties
        return try read { try $0.fetch(fetch).map(\.row) }
    }

    func songIDs(_ query: SongQuery) throws -> [UUID] {
        var fetch = query.descriptor
        fetch.propertiesToFetch = [\.id]
        return try read { try $0.fetch(fetch).map(\.id) }
    }

    func songCount(_ query: SongQuery) throws -> Int {
        try read { try $0.fetchCount(FetchDescriptor<Track>(predicate: query.predicate)) }
    }

    func facts(_ ids: [UUID]) throws -> [TrackFacts] { try read { try Self.tracks(ids, in: $0).map(\.facts) } }

    func details(of id: UUID) throws -> SongDetails? {
        let playlists = try loadedCatalog().playlists.values
            .filter { !$0.isRemoved && $0.links.contains { $0.songID == id } }.map(\.name).sorted()
        return try read { context in
            guard let track = try Self.tracks([id], in: context).first else { return nil }
            let source = try track.sourceID.flatMap { try Self.source($0, in: context) }
            return SongDetails(
                song: track.row, tags: EditableTags(file: track.fileTags, edits: track.edits), format: track.format,
                albumID: track.albumID, artistID: track.artistID, sourceName: source?.name ?? "",
                sourceKind: source?.info.kind, path: LocationKey.path(in: track.locationKey), fileSize: track.fileSize,
                modifiedAt: track.modifiedAt, addedAt: track.addedAt, playCount: track.playCount,
                lastPlayedAt: track.lastPlayedAt, lyrics: track.detail?.lyrics, playlists: playlists
            )
        }
    }

    func countPlay(of id: UUID, at date: Date) throws {
        try read { context in
            guard let track = try Self.tracks([id], in: context).first else { return }
            track.playCount += 1
            track.lastPlayedAt = date
            context.insert(PlayEvent(trackID: id, playedAt: date))
            try context.save()
            catalog?.set(track.catalogSong)
        }
    }

    /// Songs by their number of plays since `start`, most first.
    func mostPlayed(since start: Date, limit: Int) throws -> [PlayedSong] {
        let plays = try read { context in
            try context.fetch(FetchDescriptor<PlayEvent>(predicate: #Predicate { $0.playedAt >= start }))
                .reduce(into: [UUID: Int]()) { $0[$1.trackID, default: 0] += 1 }
        }
        let catalog = try loadedCatalog()
        return plays.compactMap { id, count in
            guard let song = catalog.songs[id], !song.isRemoved else { return nil }
            return PlayedSong(song: song.row, plays: count)
        }
        .sorted { ($1.plays, $0.song.title, $0.id.uuidString) < ($0.plays, $1.song.title, $1.id.uuidString) }
        .prefix(limit).map { $0 }
    }

    func setEdits(_ edits: TagEdits?, for id: UUID) throws {
        try write { context, catalog in
            guard let track = try Self.tracks([id], in: context).first else { return }
            let edits = edits.flatMap { $0.isEmpty ? nil : $0 }
            track.editsData = try edits.map { try JSONEncoder().encode($0) }
            let tags = track.effectiveTags
            track.setEffective(tags)
            Self.group(track, tags, in: context, &catalog)
            catalog.set(track.catalogSong)
            try Self.removeEmptyGroups(in: context, &catalog)
        }
    }

    // MARK: Shared

    static func source(_ id: UUID, in context: ModelContext) throws -> MusicSource? {
        try context.fetch(FetchDescriptor<MusicSource>(predicate: #Predicate { $0.id == id })).first
    }

    static func tracks(_ ids: [UUID], in context: ModelContext) throws -> [Track] {
        guard !ids.isEmpty else { return [] }
        return try context.fetch(FetchDescriptor<Track>(predicate: #Predicate { ids.contains($0.id) }))
    }

    /// Gives the song its artist and album. Both are looked up before one is made.
    static func group(_ track: Track, _ tags: TrackTags, in context: ModelContext, _ catalog: inout LibraryCatalog) {
        func artist(named name: String) -> UUID? {
            let key = TextKey.match(name)
            guard !key.isEmpty else { return nil }
            if let known = catalog.artist(matching: key) { return known.id }
            let artist = Artist(matchKey: key, name: name, sortName: TextKey.sort(name))
            context.insert(artist)
            catalog.setArtist(CatalogGroup(id: artist.id, matchKey: key, name: name, sortName: artist.sortName))
            return artist.id
        }
        track.artistID = artist(named: tags.artist)
        guard let key = TextKey.album(title: tags.album, albumArtist: tags.albumArtist,
                                      artist: tags.artist, isCompilation: tags.isCompilation) else {
            track.albumID = nil
            return
        }
        if let known = catalog.album(matching: key) {
            track.albumID = known.id
            return
        }
        let owner = tags.albumArtist.isEmpty && !tags.isCompilation ? tags.artist : tags.albumArtist
        let album = Album(matchKey: key, title: tags.album, sortTitle: TextKey.sort(tags.album), artistID: artist(named: owner))
        context.insert(album)
        catalog.setAlbum(CatalogGroup(id: album.id, matchKey: key, name: album.title,
                                      sortName: album.sortTitle, artistID: album.artistID))
        track.albumID = album.id
    }

    static func removeEmptyGroups(in context: ModelContext, _ catalog: inout LibraryCatalog) throws {
        let albums = catalog.emptyAlbums
        if !albums.isEmpty {
            for album in try context.fetch(FetchDescriptor<Album>(predicate: #Predicate { albums.contains($0.id) })) {
                context.delete(album)
            }
            albums.forEach { catalog.removeAlbum($0) }
        }
        let artists = catalog.emptyArtists
        if !artists.isEmpty {
            for artist in try context.fetch(FetchDescriptor<Artist>(predicate: #Predicate { artists.contains($0.id) })) {
                context.delete(artist)
            }
            artists.forEach { catalog.removeArtist($0) }
        }
    }
}
