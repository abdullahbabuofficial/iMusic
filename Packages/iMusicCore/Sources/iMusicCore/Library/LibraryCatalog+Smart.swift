import Foundation

// Playlists, smart collections and stations.

extension LibraryCatalog {
    // MARK: Playlists

    /// Pinned playlists first.
    public func playlistRows(sort: PlaylistSort = .name, now: Date, merging: Bool = true) -> [PlaylistRow] {
        let shown = playlists.values.contains { $0.rules != nil && !$0.isRemoved } ? visible(merging: merging) : []
        return playlists.values.filter { !$0.isRemoved }
            .map { (key: TextKey.sort($0.name), row: playlistRow($0, songs(in: $0, from: shown, now: now).map(\.song))) }
            .sorted { a, b in
                if a.row.isPinned != b.row.isPinned { return a.row.isPinned }
                if sort == .recentlyAdded, a.row.createdAt != b.row.createdAt { return a.row.createdAt > b.row.createdAt }
                return (a.key, a.row.id.uuidString) < (b.key, b.row.id.uuidString)
            }
            .map(\.row)
    }

    public func playlistDetail(_ id: UUID, now: Date, merging: Bool = true) -> PlaylistDetail? {
        guard let playlist = playlists[id], !playlist.isRemoved else { return nil }
        let items = songs(in: playlist, from: playlist.rules == nil ? [] : visible(merging: merging), now: now)
        return PlaylistDetail(playlist: playlistRow(playlist, items.map(\.song)), rules: playlist.rules,
                              items: items.map { PlaylistItem(id: $0.id, song: $0.song.row) })
    }

    private func playlistRow(_ playlist: CatalogPlaylist, _ songs: [CatalogSong]) -> PlaylistRow {
        PlaylistRow(id: playlist.id, name: playlist.name, isSmart: playlist.rules != nil, isPinned: playlist.isPinned,
                    songCount: songs.count, duration: songs.reduce(0) { $0 + $1.facts.duration },
                    coverKeys: Self.coverKeys(songs), createdAt: playlist.createdAt)
    }

    /// A normal playlist shows exactly the copies the user chose.
    private func songs(in playlist: CatalogPlaylist, from shown: [CatalogSong], now: Date) -> [(id: UUID, song: CatalogSong)] {
        if let rules = playlist.rules { return songs(fitting: rules, from: shown, now: now).map { ($0.id, $0) } }
        return playlist.links.compactMap { link in
            guard let song = songs[link.songID], !song.isRemoved else { return nil }
            return (link.id, song)
        }
    }

    // MARK: Smart rules

    public func songs(fitting rules: SmartRules, now: Date, merging: Bool = true) -> [CatalogSong] {
        songs(fitting: rules, from: visible(merging: merging), now: now)
    }

    /// The same songs in the same order as `SmartRules.songs`, which decides what fits. Only the sorting
    /// is done here, with the stored sort names: preparing names again for each comparison took seconds.
    private func songs(fitting rules: SmartRules, from shown: [CatalogSong], now: Date) -> [CatalogSong] {
        let test = SmartRules(match: rules.match, conditions: rules.conditions)
        let chosen = shown.filter { !test.songs(from: [$0.facts], now: now).isEmpty }
            .sorted { comesFirst($0, $1, rules.order) }
        return rules.limit.map { Array(chosen.prefix(max($0, 0))) } ?? chosen
    }

    private func comesFirst(_ a: CatalogSong, _ b: CatalogSong, _ order: SmartRules.Order) -> Bool {
        switch order {
        case .recentlyAdded where a.facts.addedAt != b.facts.addedAt: return a.facts.addedAt > b.facts.addedAt
        case .mostPlayed where a.facts.playCount != b.facts.playCount: return a.facts.playCount > b.facts.playCount
        case .longest where a.facts.duration != b.facts.duration: return a.facts.duration > b.facts.duration
        case .recentlyPlayed where a.facts.lastPlayedAt != b.facts.lastPlayedAt:
            return (a.facts.lastPlayedAt ?? .distantPast) > (b.facts.lastPlayedAt ?? .distantPast)
        case .artist where a.artistID != b.artistID:
            func name(_ song: CatalogSong) -> String { song.artistID.flatMap { artists[$0]?.sortName } ?? "" }
            let left = name(a), right = name(b)
            if left != right { return left < right }
        default: break
        }
        return a.sortTitle == b.sortTitle ? a.id.uuidString < b.id.uuidString : a.sortTitle < b.sortTitle
    }

    public func songs(in collection: SmartCollection, now: Date, merging: Bool = true) -> [CatalogSong] {
        guard let rules = collection.rules else {
            return visible(merging: merging).filter { $0.artworkKey == nil }.sorted(by: Self.byTitle)
        }
        return songs(fitting: rules, now: now, merging: merging)
    }

    /// Every ready-made collection, also the empty ones.
    public func collectionRows(now: Date, merging: Bool = true) -> [SmartCollectionRow] {
        SmartCollection.allCases.map { collection in
            let songs = songs(in: collection, now: now, merging: merging)
            return SmartCollectionRow(collection: collection, songCount: songs.count, coverKeys: Self.coverKeys(songs))
        }
    }

    // MARK: Stations

    /// Stations with enough songs: the artists and genres played most, then the biggest.
    public func stationRows(limit: Int = 12, merging: Bool = true) -> [StationRow] {
        let ready = visible(merging: merging).filter { $0.facts.availability == .ready }
        let genres = byGenre(ready).filter { !$0.key.isEmpty }
        struct Candidate { var row: StationRow; var plays: Int }
        func candidate(_ id: String, _ seed: StationBuilder.Seed, _ name: String, _ own: [CatalogSong], count: Int) -> Candidate? {
            guard count >= StationBuilder.minimumSongs else { return nil }
            return Candidate(row: StationRow(id: id, seed: seed, name: name, songCount: count,
                                             coverKeys: Self.coverKeys(own.sorted(by: Self.byTitle))),
                             plays: own.reduce(0) { $0 + $1.facts.playCount })
        }
        func best(_ candidates: [Candidate]) -> [StationRow] {
            candidates.sorted { ($1.plays, $1.row.songCount, $0.row.id) < ($0.plays, $0.row.songCount, $1.row.id) }
                .prefix(limit).map(\.row)
        }

        let fromGenres = genres.compactMap { key, songs -> Candidate? in
            let name = Self.mostCommon(songs.map(\.facts.genre)) ?? key
            return candidate("genre:" + key, .genres([name]), name, songs, count: songs.count)
        }
        let keyOfSpelling = Dictionary(genres.flatMap { key, songs in Set(songs.map(\.facts.genre)).map { ($0, key) } },
                                       uniquingKeysWith: { first, _ in first })
        let fromArtists = Dictionary(grouping: ready.filter { $0.artistID != nil }) { $0.artistID }
            .compactMap { id, songs -> Candidate? in
                guard let id, let artist = artists[id] else { return nil }
                // The same choice as StationBuilder: the artist, and everyone in the same genres.
                let keys = Set(songs.compactMap { keyOfSpelling[$0.facts.genre] })
                let without = songs.count { keyOfSpelling[$0.facts.genre] == nil }
                let count = keys.reduce(without) { $0 + (genres[$1]?.count ?? 0) }
                let name = Self.mostCommon(songs.map(\.facts.artist)) ?? artist.name
                return candidate("artist:" + artist.matchKey, .artist(name), name, songs, count: count)
            }
        return best(fromArtists) + best(fromGenres)
    }

    public func station(
        _ seed: StationBuilder.Seed, limit: Int = 100, merging: Bool = true, using random: inout some RandomNumberGenerator
    ) -> StationSongs {
        switch StationBuilder.build(seed, from: visible(merging: merging).map(\.facts), limit: limit, using: &random) {
        case .ready(let ids): .ready(ids.compactMap { songs[$0]?.row })
        case .notEnough(let have, let need): .notEnough(have: have, need: need)
        }
    }
}
